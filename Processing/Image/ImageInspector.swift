import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ImageError: LocalizedError, Equatable {
    case unsupportedFormat, corrupted, tooLarge, encodingFailed

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat: "対応していない画像形式です。"
        case .corrupted: "画像が壊れています。"
        case .tooLarge: "画像のサイズまたはフレーム数が大きすぎます。"
        case .encodingFailed: "画像を変換できませんでした。"
        }
    }
}

struct ImageInfo: Sendable, Equatable {
    var format: StickerImageFormat
    var width: Int
    var height: Int
    var fileSize: Int
    /// 各フレームの表示時間（秒）。静止画は空。
    var frameDelays: [Double]
    /// 0は無限ループ。
    var loopCount: Int

    var isAnimated: Bool { frameDelays.count > 1 }
    var frameCount: Int { max(1, frameDelays.count) }
    var duration: Double { frameDelays.reduce(0, +) }
}

/// 拡張子ではなく中身で形式を判定し、展開爆弾になりうる画像を拒否する。
enum ImageInspector {
    static let maxDimension = 4_096
    static let maxFrames = 1_000

    static func inspect(_ url: URL) throws -> ImageInfo {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { throw ImageError.corrupted }
        return try inspect(data)
    }

    static func inspect(_ data: Data) throws -> ImageInfo {
        // ImageIOは途中で切れたPNGも「完全」と報告するため、終端まで揃っているかを自分で確かめる。
        if data.starts(with: PNGChunk.signature), !PNGChunk.isComplete(data) { throw ImageError.corrupted }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { throw ImageError.corrupted }
        return try inspect(source, fileSize: data.count)
    }

    private static func inspect(_ source: CGImageSource, fileSize: Int) throws -> ImageInfo {
        guard let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }) else { throw ImageError.unsupportedFormat }
        let count = CGImageSourceGetCount(source)
        guard count > 0, CGImageSourceGetStatus(source) == .statusComplete,
              let first = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = first[kCGImagePropertyPixelWidth] as? Int,
              let height = first[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { throw ImageError.corrupted }
        guard width <= maxDimension, height <= maxDimension, count <= maxFrames else { throw ImageError.tooLarge }

        let format: StickerImageFormat = switch type {
        case .png: count > 1 ? .apng : .png
        case .gif: .gif
        case .jpeg: .jpeg
        case .webP: .webp
        default: throw ImageError.unsupportedFormat
        }

        let keys = Keys(format)
        var delays: [Double] = []
        if count > 1, let keys {
            for index in 0..<count {
                let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
                let frame = properties?[keys.dictionary] as? [CFString: Any]
                // clamp済みの値は短いフレームを引き延ばすため、元の値を優先する。
                let delay = (frame?[keys.unclampedDelay] as? Double) ?? (frame?[keys.delay] as? Double) ?? 0.1
                delays.append(delay > 0 ? delay : 0.1)
            }
        }
        let container = CGImageSourceCopyProperties(source, nil) as? [CFString: Any]
        let loop = keys.flatMap { (container?[$0.dictionary] as? [CFString: Any])?[$0.loop] as? Int } ?? 0
        return ImageInfo(format: format, width: width, height: height, fileSize: fileSize, frameDelays: delays, loopCount: loop)
    }

    /// 1コマ目が透明や1色だけのとき、絵のあるコマを返す。1コマ目に絵があるか、どのコマにもなければnil。
    static func firstPicture(in url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), isBlank(source, 0) else { return nil }
        let count = CGImageSourceGetCount(source)
        let index = [count / 2, count / 4, count * 3 / 4, count - 1].first { $0 > 0 && !isBlank(source, $0) }
        return index.flatMap { CGImageSourceCreateImageAtIndex(source, $0, nil) }
    }

    private static func isBlank(_ source: CGImageSource, _ index: Int) -> Bool {
        let side = 32
        guard let image = CGImageSourceCreateImageAtIndex(source, index, nil),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: Raster.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        return (0..<side * side * 4).allSatisfy { abs(Int(pixels[$0]) - Int(pixels[$0 % 4])) < 12 }
    }

    private struct Keys {
        let dictionary, delay, unclampedDelay, loop: CFString
        init?(_ format: StickerImageFormat) {
            switch format {
            case .png, .apng:
                (dictionary, delay, unclampedDelay, loop) = (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGDelayTime,
                                                             kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGLoopCount)
            case .gif:
                (dictionary, delay, unclampedDelay, loop) = (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFDelayTime,
                                                             kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFLoopCount)
            case .webp:
                (dictionary, delay, unclampedDelay, loop) = (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPDelayTime,
                                                             kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPLoopCount)
            case .jpeg: return nil
            }
        }
    }
}
