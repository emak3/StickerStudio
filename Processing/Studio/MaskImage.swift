import Accelerate
import CoreGraphics
import CoreImage
import Foundation
import ImageIO

/// 切り抜き用の8ビットグレースケール画像。白が残す部分、黒が透明にする部分。
struct MaskImage: Sendable, Equatable {
    let width: Int
    let height: Int
    var pixels: Data

    init(width: Int, height: Int, pixels: Data) {
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    /// 左上原点で描く。
    init(width: Int, height: Int, draw: (CGContext) throws -> Void) throws {
        self.width = width
        self.height = height
        var pixels = Data(count: width * height)
        try pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { throw ImageError.encodingFailed }
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            try draw(context)
        }
        self.pixels = pixels
    }

    /// Visionが返す、0〜1の浮動小数点のマスクから作る。
    init(_ buffer: CVPixelBuffer) throws {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent32Float,
              let base = CVPixelBufferGetBaseAddress(buffer) else { throw ImageError.unsupportedFormat }
        width = CVPixelBufferGetWidth(buffer)
        height = CVPixelBufferGetHeight(buffer)
        var source = vImage_Buffer(data: base, height: vImagePixelCount(height), width: vImagePixelCount(width),
                                   rowBytes: CVPixelBufferGetBytesPerRow(buffer))
        var pixels = Data(count: width * height)
        let (width, height) = (width, height)
        let status = pixels.withUnsafeMutableBytes { raw in
            var target = vImage_Buffer(data: raw.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width)
            return vImageConvert_PlanarFtoPlanar8(&source, &target, 1, 0, vImage_Flags(kvImageNoFlags))
        }
        guard status == kvImageNoError else { throw ImageError.encodingFailed }
        self.pixels = pixels
    }

    func cgImage() throws -> CGImage {
        guard let provider = CGDataProvider(data: pixels as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw ImageError.encodingFailed }
        return image
    }

    func png() throws -> Data { try ImageEncoder.png(cgImage()) }

    /// 残る部分の割合（0〜1）。
    var coverage: Double {
        pixels.isEmpty ? 0 : Double(pixels.reduce(0) { $0 + Int($1) }) / Double(pixels.count * 255)
    }
}

extension CGContext {
    /// 左上原点の座標系で、画像を上下正しく描く。
    func drawUpright(_ image: CGImage, in rect: CGRect) {
        saveGState()
        translateBy(x: rect.minX, y: rect.maxY)
        scaleBy(x: 1, y: -1)
        draw(image, in: CGRect(origin: .zero, size: rect.size))
        restoreGState()
    }
}

/// Visionを使わない切り抜き。
enum ManualMask {
    /// 画像の端からつながっている、似た色の部分を背景とみなす。
    static func removingBackgroundColor(_ image: CGImage, tolerance: Double) throws -> MaskImage {
        let scale = min(1, 1_024 / Double(max(image.width, image.height)))
        let width = max(1, Int(Double(image.width) * scale)), height = max(1, Int(Double(image.height) * scale))
        let raster = try Raster(size: CGSize(width: width, height: height)) { context in
            context.drawUpright(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let limit = Int(pow(max(0, min(1, tolerance)) * 255, 2) * 3)
        var mask = [UInt8](repeating: 255, count: width * height)
        raster.pixels.withUnsafeBytes { (pixels: UnsafeRawBufferPointer) in
            // 各要素は（位置, 比較の基準にする端の画素）。
            var stack: [(Int32, Int32)] = []
            func visit(_ index: Int, _ seed: Int) {
                guard mask[index] == 255 else { return }
                let (a, b) = (index * 4, seed * 4)
                let isTransparent = pixels[a + 3] < 16
                let red = Int(pixels[a]) - Int(pixels[b]), green = Int(pixels[a + 1]) - Int(pixels[b + 1]), blue = Int(pixels[a + 2]) - Int(pixels[b + 2])
                guard isTransparent || red * red + green * green + blue * blue <= limit else { return }
                mask[index] = 0
                stack.append((Int32(index), Int32(seed)))
            }
            for x in 0..<width { visit(x, x); visit((height - 1) * width + x, (height - 1) * width + x) }
            for y in 0..<height { visit(y * width, y * width); visit(y * width + width - 1, y * width + width - 1) }
            while let (index, seed) = stack.popLast() {
                let (index, seed) = (Int(index), Int(seed)), x = index % width
                if x > 0 { visit(index - 1, seed) }
                if x < width - 1 { visit(index + 1, seed) }
                if index >= width { visit(index - width, seed) }
                if index < width * (height - 1) { visit(index + width, seed) }
            }
        }
        return MaskImage(width: width, height: height, pixels: Data(mask))
    }

    /// 指で囲んだ範囲だけを残す。点は元画像の中での正規化した位置。
    static func lasso(_ points: [CGPoint], size: CGSize) throws -> MaskImage {
        let scale = min(1, 1_024 / max(size.width, size.height))
        let width = max(1, (size.width * scale).rounded()), height = max(1, (size.height * scale).rounded())
        return try MaskImage(width: Int(width), height: Int(height)) { context in
            context.setFillColor(gray: 1, alpha: 1)
            context.addLines(between: points.map { CGPoint(x: $0.x * width, y: $0.y * height) })
            context.closePath()
            context.fillPath()
        }
    }

    /// 画像全体から、指定した位置の色に近い部分を選ぶ。境目は少しずつ薄くする。
    static func colorRange(_ image: Raster, at point: CGPoint, tolerance: Double) -> MaskImage {
        let colors = image.colors, x = min(image.width - 1, max(0, Int(point.x * CGFloat(image.width)))), y = min(image.height - 1, max(0, Int(point.y * CGFloat(image.height))))
        var target = colors[y * image.width + x]
        target.w = 0
        let limit = Float(max(0.01, tolerance)) * 1.7
        return MaskImage(colors.map { color in
            guard color.w > 0.02 else { return 0 }
            var difference = color
            difference.w = 0
            difference -= target
            let distance = (difference * difference).sum().squareRoot()
            return min(1, max(0, (limit * 1.25 - distance) / (limit * 0.5)))
        }, width: image.width, height: image.height)
    }
}
