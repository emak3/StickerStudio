import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum StudioAssetError: LocalizedError, Equatable {
    case unreadable, tooLarge, tooManyFrames(Int)

    var errorDescription: String? {
        switch self {
        case .unreadable: "画像として読み込めませんでした。"
        case .tooLarge: "画像が大きすぎます。1億画素以下の画像を選んでください。"
        case .tooManyFrames(let count): "\(count)コマのアニメーションです。編集できるのは\(StickerEditDocument.maxFrames)コマまでです。"
        }
    }
}

/// 元画像の情報。
struct StudioAssetInfo: Sendable, Equatable {
    var width: Int
    var height: Int
    /// 静止画は空。
    var delays: [Double]
    var loopCount: Int
    var fileExtension: String
}

/// 元画像を必要な大きさで読み込む。原寸のまま展開しないので、大きな写真でもメモリを使いすぎない。
///
/// アクターの中から使う前提で、同時アクセスには対応しない。
final class AssetLoader {
    static let maxPixels = 100_000_000
    static let maxSide = 4_096

    private struct Key: Hashable { var url: URL; var index: Int; var side: Int }
    private var images: [(key: Key, image: CGImage)] = []
    private var source: (url: URL, source: CGImageSource)?

    static func inspect(_ url: URL) throws -> StudioAssetInfo {
        if let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.starts(with: PNGChunk.signature), !PNGChunk.isComplete(data) {
            throw StudioAssetError.unreadable
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }), type.conforms(to: .image),
              CGImageSourceGetCount(source) > 0,
              // 埋め込みの深度画像などを除いた、主となる画像を使う。
              let properties = CGImageSourceCopyPropertiesAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { throw StudioAssetError.unreadable }
        guard width <= 30_000, height <= 30_000, width * height <= maxPixels else { throw StudioAssetError.tooLarge }

        let fileExtension = type.preferredFilenameExtension ?? "img"
        if [.png, .gif, .webP].contains(type), CGImageSourceGetCount(source) > 1 {
            let count = CGImageSourceGetCount(source)
            guard count <= StickerEditDocument.maxFrames else { throw StudioAssetError.tooManyFrames(count) }
            guard let info = try? ImageInspector.inspect(url) else { throw StudioAssetError.unreadable }
            return StudioAssetInfo(width: info.width, height: info.height, delays: info.frameDelays, loopCount: info.loopCount, fileExtension: fileExtension)
        }
        let orientation = properties[kCGImagePropertyOrientation] as? UInt32 ?? 1
        let isSideways = orientation >= 5
        return StudioAssetInfo(width: isSideways ? height : width, height: isSideways ? width : height, delays: [], loopCount: 0,
                               fileExtension: fileExtension)
    }

    /// 長辺が `side` 以上になる、最も小さい段階の画像を返す。
    func image(_ url: URL, frame: EditFrame, side: CGFloat) throws -> CGImage {
        let steps = [512, 1_024, 2_048, Self.maxSide]
        let step = steps.first { CGFloat($0) >= side } ?? Self.maxSide
        let key = Key(url: url, index: frame.assetIndex, side: min(step, max(frame.width, frame.height)))
        if let index = images.firstIndex(where: { $0.key == key }) {
            let hit = images.remove(at: index)
            images.append(hit)
            return hit.image
        }
        let image = try decode(key)
        images.append((key, image))
        // 大きい画像を何枚も抱えないよう、合計の画素数で上限を設ける。
        while images.count > 1, images.reduce(0, { $0 + $1.image.width * $1.image.height }) > 20_000_000 { images.removeFirst() }
        return image
    }

    private func decode(_ key: Key) throws -> CGImage {
        if source?.url != key.url {
            guard let new = CGImageSourceCreateWithURL(key.url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
            else { throw StudioAssetError.unreadable }
            source = (key.url, new)
        }
        guard let source = source?.source else { throw StudioAssetError.unreadable }
        let type = CGImageSourceGetType(source).flatMap { UTType($0 as String) }
        let isAnimated = CGImageSourceGetCount(source) > 1 && [.png, .gif, .webP].contains(type)
        let image: CGImage? = if isAnimated {
            // 差分で保存されたコマを、合成済みの状態で取り出す。
            CGImageSourceCreateImageAtIndex(source, key.index, nil)
        } else {
            CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: key.side, kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary)
        }
        guard let image else { throw StudioAssetError.unreadable }
        return image
    }
}
