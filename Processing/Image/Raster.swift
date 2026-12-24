import Accelerate
import CoreGraphics
import Foundation
import ImageIO

/// RGBA8（アルファ乗算済み、sRGB）の画素バッファ。
struct Raster: Sendable, Equatable {
    let width: Int
    let height: Int
    var pixels: Data

    /// `image` を縦横比を保って収め、中央に描く。余白は透明。
    init(_ image: CGImage, width: Int, height: Int, inset: Int = 0) throws {
        self.width = width
        self.height = height
        var pixels = Data(count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: Self.colorSpace, bitmapInfo: Self.bitmapInfo)
            else { return false }
            context.interpolationQuality = .high
            let box = CGSize(width: width - inset * 2, height: height - inset * 2)
            let scale = min(box.width / CGFloat(image.width), box.height / CGFloat(image.height))
            let size = CGSize(width: (CGFloat(image.width) * scale).rounded(), height: (CGFloat(image.height) * scale).rounded())
            context.draw(image, in: CGRect(x: ((CGFloat(width) - size.width) / 2).rounded(),
                                           y: ((CGFloat(height) - size.height) / 2).rounded(),
                                           width: size.width, height: size.height))
            return true
        }
        guard drawn else { throw ImageError.encodingFailed }
        self.pixels = pixels
    }

    init(width: Int, height: Int, pixels: Data) {
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    /// 透明なキャンバスに描く。座標は左上原点で、下に向かって増える。
    init(size: CGSize, draw: (CGContext) throws -> Void) throws {
        width = Int(size.width)
        height = Int(size.height)
        var pixels = Data(count: width * height * 4)
        let (width, height) = (width, height)
        try pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: Self.colorSpace, bitmapInfo: Self.bitmapInfo)
            else { throw ImageError.encodingFailed }
            context.interpolationQuality = .high
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            try draw(context)
        }
        self.pixels = pixels
    }

    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    static let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

    func cgImage() throws -> CGImage {
        guard let provider = CGDataProvider(data: pixels as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                  space: Self.colorSpace, bitmapInfo: CGBitmapInfo(rawValue: Self.bitmapInfo),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw ImageError.encodingFailed }
        return image
    }

    /// WebPエンコーダーは乗算前のRGBAを要求する。
    func unpremultiplied() throws -> Data {
        var result = pixels
        let status = result.withUnsafeMutableBytes { raw -> vImage_Error in
            var buffer = vImage_Buffer(data: raw.baseAddress, height: vImagePixelCount(height),
                                       width: vImagePixelCount(width), rowBytes: width * 4)
            return withUnsafePointer(to: &buffer) { vImageUnpremultiplyData_RGBA8888($0, $0, vImage_Flags(kvImageNoFlags)) }
        }
        guard status == kvImageNoError else { throw ImageError.encodingFailed }
        return result
    }

    /// 透明でない画素を囲む、最も小さい範囲。
    var visibleBounds: CGRect? {
        var (minX, minY, maxX, maxY) = (width, height, -1, -1)
        pixels.withUnsafeBytes { raw in
            for y in 0..<height {
                for x in 0..<width where raw[(y * width + x) * 4 + 3] > 8 {
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        return maxX < 0 ? nil : CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    var hasVisiblePixels: Bool {
        pixels.withUnsafeBytes { raw in stride(from: 3, to: raw.count, by: 4).contains { raw[$0] > 8 } }
    }
}

struct RasterFrame: Sendable {
    var raster: Raster
    var delay: Double
}

enum FrameDecoder {
    /// 全フレームを合成済みの状態で取り出す。静止画は1フレームになる。
    static func frames(of url: URL, info: ImageInfo, width: Int, height: Int, inset: Int = 0) throws -> [RasterFrame] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { throw ImageError.corrupted }
        var frames: [RasterFrame] = []
        frames.reserveCapacity(info.frameCount)
        for index in 0..<info.frameCount {
            try Task.checkCancellation()
            try autoreleasepool {
                guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { throw ImageError.corrupted }
                let raster = try Raster(image, width: width, height: height, inset: inset)
                let delay = info.frameDelays.indices.contains(index) ? info.frameDelays[index] : 0
                // 見た目が同じ連続フレームは、時間を足して1枚にまとめる。
                if let last = frames.last, last.raster == raster {
                    frames[frames.count - 1].delay += delay
                } else {
                    frames.append(RasterFrame(raster: raster, delay: delay))
                }
            }
        }
        return frames
    }

    /// 再生時間を変えずにフレームを間引く。最後のフレームは必ず残す。
    static func decimate(_ frames: [RasterFrame], keepingEvery step: Int) -> [RasterFrame] {
        guard step > 1, frames.count > 2 else { return frames }
        var result: [RasterFrame] = []
        for (index, frame) in frames.enumerated() {
            if index.isMultiple(of: step) || index == frames.count - 1 {
                result.append(frame)
            } else {
                result[result.count - 1].delay += frame.delay
            }
        }
        return result
    }
}

extension CGImage {
    /// 透けている部分がないか。縮小した画像で調べるので、ごく小さな透明部分は見逃すことがある。
    var isOpaque: Bool {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: Raster.colorSpace, bitmapInfo: Raster.bitmapInfo) else { return false }
        context.draw(self, in: CGRect(x: 0, y: 0, width: side, height: side)) // 縦横比は保たない。余白ができると、透明と区別できない。
        return stride(from: 3, to: pixels.count, by: 4).allSatisfy { pixels[$0] > 250 }
    }
}
