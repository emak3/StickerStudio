import CoreGraphics
import CoreImage
import Foundation

/// 透明度の形から縁取りを作る。
///
/// 各画素から絵までの距離を求めて太さと比べるので、角が丸く滑らかな縁になる。
/// 文字にも同じ処理を使い、絵文字も含めて縁取りできるようにする。
enum Silhouette {
    /// 絵の外側 `radius` ピクセルまでを塗るマスク。絵の内側も塗る。
    static func dilated(_ raster: Raster, radius: Double) -> MaskImage {
        let width = raster.width, height = raster.height, count = width * height
        let far = Float(1e12)
        var grid = [Float](repeating: far, count: count)
        raster.pixels.withUnsafeBytes { (pixels: UnsafeRawBufferPointer) in
            for index in 0..<count {
                let alpha = Float(pixels[index * 4 + 3]) / 255
                // ごく薄い画素（写真のノイズや影の端）は絵とみなさない。
                if alpha >= 0.5 { grid[index] = 0 } else if alpha > 0.1 { grid[index] = (0.5 - alpha) * (0.5 - alpha) }
            }
        }
        let longest = max(width, height)
        var line = [Float](repeating: 0, count: longest), output = line
        var vertices = [Int](repeating: 0, count: longest), bounds = [Float](repeating: 0, count: longest + 1)
        grid.withUnsafeMutableBufferPointer { grid in
            line.withUnsafeMutableBufferPointer { line in
                output.withUnsafeMutableBufferPointer { output in
                    vertices.withUnsafeMutableBufferPointer { vertices in
                        bounds.withUnsafeMutableBufferPointer { bounds in
                            func pass(start: Int, step: Int, length: Int) {
                                for i in 0..<length { line[i] = grid[start + i * step] }
                                transform(line, output, vertices, bounds, length)
                                for i in 0..<length { grid[start + i * step] = output[i] }
                            }
                            for x in 0..<width { pass(start: x, step: width, length: height) }
                            for y in 0..<height { pass(start: y * width, step: 1, length: width) }
                        }
                    }
                }
            }
        }
        var pixels = Data(count: count)
        let edge = Float(radius) + 0.5
        pixels.withUnsafeMutableBytes { target in
            for index in 0..<count { target[index] = UInt8(max(0, min(1, edge - grid[index].squareRoot())) * 255) }
        }
        return MaskImage(width: width, height: height, pixels: pixels)
    }

    /// 1次元の二乗距離変換（Felzenszwalb & Huttenlocher）。
    private static func transform(_ f: UnsafeMutableBufferPointer<Float>, _ d: UnsafeMutableBufferPointer<Float>,
                                  _ v: UnsafeMutableBufferPointer<Int>, _ z: UnsafeMutableBufferPointer<Float>, _ n: Int) {
        var k = 0
        v[0] = 0
        z[0] = -.infinity
        z[1] = .infinity
        for q in 1..<max(n, 1) {
            var s: Float
            repeat {
                let r = v[k]
                s = (f[q] - f[r] + Float(q * q - r * r)) / Float(2 * (q - r))
                if s <= z[k] { k -= 1 } else { break }
            } while k >= 0
            k += 1
            v[k] = q
            z[k] = s
            z[k + 1] = .infinity
        }
        k = 0
        for q in 0..<n {
            while z[k + 1] < Float(q) { k += 1 }
            let distance = Float(q - v[k])
            d[q] = distance * distance + f[v[k]]
        }
    }

    /// 絵の後ろに縁を付ける。
    static func outlined(_ raster: Raster, _ outline: OutlineSettings, shortSide: Double) throws -> Raster {
        guard outline.isEnabled, outline.width > 0 else { return raster }
        let bounds = CGRect(x: 0, y: 0, width: raster.width, height: raster.height)
        var mask = try dilated(raster, radius: outline.width * shortSide).cgImage()
        if outline.softness > 0 {
            let input = CIImage(cgImage: mask, options: [.colorSpace: NSNull()])
            let blurred = input.applyingGaussianBlur(sigma: outline.softness * shortSide)
            guard let result = StickerRenderer.maskContext.createCGImage(blurred, from: input.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
            else { throw ImageError.encodingFailed }
            mask = result
        }
        let image = try raster.cgImage()
        return try Raster(size: bounds.size) { context in
            context.saveGState()
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
            context.clip(to: bounds, mask: mask)
            context.setFillColor(outline.color.cgColor)
            context.fill(bounds)
            context.restoreGState()
            context.drawUpright(image, in: bounds)
        }
    }
}

extension CGImage {
    /// 絵の形に沿って切ったシールのように、余白を落として白い縁を付ける。四角い写真は、角を丸める。
    func dieCut() throws -> CGImage {
        let picture = try Raster(self, width: width, height: height), long = Double(max(width, height))
        guard let box = picture.alphaMask.box else { return self }
        let rim = (long * 0.03).rounded(.up), size = CGSize(width: box.width * Double(width), height: box.height * Double(height)), isPhoto = isOpaque, whole = CGRect(x: 0, y: 0, width: width, height: height)
        let trimmed = try Raster(size: CGSize(width: (size.width + rim * 2).rounded(.up), height: (size.height + rim * 2).rounded(.up))) { context in
            context.translateBy(x: rim, y: rim)
            if isPhoto { context.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: long * 0.05, cornerHeight: long * 0.05, transform: nil)); context.clip() }
            context.translateBy(x: -box.minX * Double(width), y: -box.minY * Double(height))
            context.drawUpright(self, in: whole)
        }
        return try Silhouette.outlined(trimmed, OutlineSettings(isEnabled: true, color: .white, width: 1), shortSide: rim - 1).cgImage()
    }
}
