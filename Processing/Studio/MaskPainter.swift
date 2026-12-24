import Accelerate
import CoreGraphics
import CoreImage
import Foundation
import ImageIO

extension MaskImage {
    init(width: Int, height: Int, filledWith value: UInt8) { self.init(width: width, height: height, pixels: Data(repeating: value, count: width * height)) }

    /// 保存してあるマスクを、指定した大きさで読む。複数あれば明るい方を採る。
    init(files: [URL], width: Int, height: Int) throws {
        try self.init(width: width, height: height) { context in
            context.setBlendMode(.lighten)
            for file in files {
                guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw ImageError.corrupted }
                context.drawUpright(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
        }
    }

    init(_ values: [Float], width: Int, height: Int) {
        self.init(width: width, height: height, pixels: Data(values.map { UInt8(max(0, min(1, $0)) * 255 + 0.5) }))
    }

    var values: [Float] { pixels.map { Float($0) / 255 } }
    var inverted: MaskImage { MaskImage(width: width, height: height, pixels: Data(pixels.map { 255 - $0 })) }

    /// 境界を広げる・狭める量と、ぼかす量はピクセル。
    func adjusted(expansion: Double, feather: Double) throws -> MaskImage {
        guard abs(expansion) >= 0.5 || feather >= 0.5 else { return self }
        let input = CIImage(cgImage: try cgImage(), options: [.colorSpace: NSNull()])
        var output = input.clampedToExtent()
        if abs(expansion) >= 0.5 {
            output = output.applyingFilter(expansion > 0 ? "CIMorphologyMaximum" : "CIMorphologyMinimum", parameters: [kCIInputRadiusKey: abs(expansion)])
        }
        if feather >= 0.5 { output = output.applyingGaussianBlur(sigma: feather) }
        guard let result = StickerRenderer.maskContext.createCGImage(output, from: input.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
        else { throw ImageError.encodingFailed }
        return try MaskImage(width: width, height: height) { $0.drawUpright(result, in: CGRect(x: 0, y: 0, width: width, height: height)) }
    }

    /// 縁を整える。ならすときも、ぼけた縁を立て直して輪郭の鋭さを保つ。
    func edged(smoothing: Double, contrast: Double, long: Double) throws -> MaskImage {
        guard smoothing > 0 || contrast > 0 else { return self }
        let sigma = smoothing * long * 0.006
        let soft = try adjusted(expansion: 0, feather: sigma)
        let gain = (1 + max(0, sigma * 1.6)) * (1 + contrast * 6)
        let table = (0..<256).map { UInt8(max(0, min(255, (Double($0) - 127.5) * gain + 127.5))) }
        return MaskImage(width: width, height: height, pixels: Data(soft.pixels.map { table[Int($0)] }))
    }

    /// 大きな部分から離れた小さなごみを取り除く。
    func removingSpecks(below ratio: Double = 0.004) -> MaskImage {
        let cells = [UInt8](pixels), count = cells.count
        var labels = [Int32](repeating: 0, count: count), sizes = [0], stack: [Int] = []
        for start in 0..<count where cells[start] > 40 && labels[start] == 0 {
            let label = Int32(sizes.count)
            var size = 0
            labels[start] = label
            stack.append(start)
            while let index = stack.popLast() {
                size += 1
                let x = index % width
                for next in [x > 0 ? index - 1 : -1, x < width - 1 ? index + 1 : -1, index - width, index + width]
                where next >= 0 && next < count && labels[next] == 0 && cells[next] > 40 {
                    labels[next] = label
                    stack.append(next)
                }
            }
            sizes.append(size)
        }
        let limit = Int(Double(sizes.max() ?? 0) * ratio)
        guard sizes.dropFirst().contains(where: { $0 < limit }) else { return self }
        return MaskImage(width: width, height: height, pixels: Data(zip(cells, labels).map { $1 > 0 && sizes[Int($1)] < limit ? 0 : $0 }))
    }

    /// 筆の跡を1本描いたマスク。
    static func brush(_ stroke: EraserStroke, width: Int, height: Int, long: Double) throws -> MaskImage {
        let line = max(1, stroke.width * long)
        let mask = try MaskImage(width: width, height: height) { context in
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setStrokeColor(gray: 1, alpha: 1)
            // 柔らかい筆は、ぼかしたあとの太さがそろうように細く描く。
            context.setLineWidth(line * (1 - (1 - stroke.hardness) * 0.5) + (stroke.mode == .restore && stroke.hardness == 1 ? 3 : 0))
            context.addPolyline(stroke.points.map { CGPoint(x: $0.x * CGFloat(width), y: $0.y * CGFloat(height)) })
            context.strokePath()
        }
        return try mask.blurred(radius: line * (1 - stroke.hardness) * 0.25)
    }

    private func blurred(radius: Double) throws -> MaskImage {
        let side = UInt32(radius) * 2 + 1
        guard side > 1 else { return self }
        var result = MaskImage(width: width, height: height, filledWith: 0)
        let status = pixels.withUnsafeBytes { source in
            result.pixels.withUnsafeMutableBytes { target in
                var input = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: source.baseAddress), height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width)
                var output = vImage_Buffer(data: target.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width)
                return vImageTentConvolve_Planar8(&input, &output, nil, 0, 0, side, side, 0, vImage_Flags(kvImageEdgeExtend))
            }
        }
        guard status == kvImageNoError else { throw ImageError.encodingFailed }
        return result
    }

    /// 筆の跡を順に反映する。
    mutating func paint(_ strokes: some Sequence<EraserStroke>, long: Double) throws {
        for stroke in strokes where stroke.mode != .refine && !stroke.points.isEmpty {
            try Task.checkCancellation()
            let brush = try MaskImage.brush(stroke, width: width, height: height, long: long)
            let target: MaskImage? = stroke.mode == .feather ? try adjusted(expansion: 0, feather: max(1, stroke.width * long * 0.12)) : nil
            let strength = Int(stroke.opacity * 256), flat = stroke.mode == .restore ? 255 : 0
            pixels.withUnsafeMutableBytes { pixels in
                brush.pixels.withUnsafeBytes { brush in
                    func blend(_ goal: (Int) -> Int) {
                        for i in 0..<pixels.count where brush[i] > 0 {
                            let old = Int(pixels[i])
                            pixels[i] = UInt8(clamping: old + (goal(i) - old) * Int(brush[i]) * strength / (255 * 256))
                        }
                    }
                    if let target { target.pixels.withUnsafeBytes { (goal: UnsafeRawBufferPointer) in blend { (i: Int) -> Int in Int(goal[i]) } } } else { blend { _ in flat } }
                }
            }
        }
    }
}

extension CGContext {
    /// 点を順に結ぶ。1点だけでも、丸い端で点になる。
    func addPolyline(_ points: [CGPoint]) {
        guard let first = points.first else { return }
        move(to: first)
        if points.count == 1 { addLine(to: CGPoint(x: first.x + 0.01, y: first.y)) }
        for point in points.dropFirst() { addLine(to: point) }
    }
}

/// 切り抜いた画像。
struct Cutout {
    /// 縁から背景の色を除いた画像。
    var image: CGImage
    /// 残す範囲。すべて残すならnil。
    var mask: CGImage?
}

/// 切り抜きのマスク、髪や毛の補正、縁の調整、ブラシを順に反映する。
///
/// アクターの中から使う前提で、同時アクセスには対応しない。
final class MaskPainter {
    private struct EdgeKey: Hashable { var asset: String; var index: Int; var retouches: [RetouchStroke]; var background: BackgroundRemovalSettings; var refining: [EraserStroke]; var side: Int }
    private struct Edge { var image: CGImage; var mask: MaskImage }
    private var edges: [(key: EdgeKey, value: Edge)] = []
    /// 描いている途中の線のたびに、最初から描き直さないための途中経過。
    private var painted: (key: EdgeKey, strokes: [EraserStroke], mask: MaskImage)?

    static let maxPixels = 3_000_000.0

    func cutout(_ frame: EditFrame, image: CGImage, assets: URL) throws -> Cutout {
        let background = frame.background, masks = background.activeMasks
        // 切り抜きを有効にして対象を1つも選んでいないときは、全体を残す。
        guard !masks.isEmpty || !frame.eraserStrokes.isEmpty else { return Cutout(image: image, mask: nil) }
        // 元の画像が小さくても、縁が階段状にならないように大きめに作る。
        let size = CGSize(width: image.width, height: image.height), pixels = size.width * size.height
        let scale = min(max(1, min(512 / max(size.width, size.height), max(CGFloat(frame.width), CGFloat(frame.height)) / max(size.width, size.height))), (Self.maxPixels / pixels).squareRoot())
        let width = max(1, Int((size.width * scale).rounded())), height = max(1, Int((size.height * scale).rounded())), long = Double(max(width, height))
        let refining = frame.eraserStrokes.filter { $0.mode == .refine }
        let key = EdgeKey(asset: frame.asset, index: frame.assetIndex, retouches: frame.retouches, background: masks.isEmpty ? .init() : background, refining: masks.isEmpty ? [] : refining, side: Int(long))
        let edge = try edges.first { $0.key == key }?.value ?? {
            let value = try makeEdge(key, masks, image, assets, width, height, long)
            edges = edges.suffix(3) + [(key, value)]
            return value
        }()

        let strokes = frame.eraserStrokes.filter { $0.mode != .refine }
        guard !strokes.isEmpty else { return Cutout(image: edge.image, mask: try edge.mask.cgImage()) }
        var mask = edge.mask, done = 0
        if let painted, painted.key == key, strokes.starts(with: painted.strokes) { (mask, done) = (painted.mask, painted.strokes.count) }
        try mask.paint(strokes[done..<max(done, strokes.count - 1)], long: long)
        painted = (key, strokes.dropLast(), mask)
        if done < strokes.count { try mask.paint(strokes.suffix(1), long: long) }
        return Cutout(image: edge.image, mask: try mask.cgImage())
    }

    private func makeEdge(_ key: EdgeKey, _ masks: [BackgroundRemovalSettings.Mask], _ image: CGImage, _ assets: URL, _ width: Int, _ height: Int, _ long: Double) throws -> Edge {
        guard !masks.isEmpty else { return Edge(image: image, mask: MaskImage(width: width, height: height, filledWith: 255)) }
        let background = key.background
        var mask = try MaskImage(files: masks.map { assets.appending(path: $0.file) }, width: width, height: height), result = image
        if background.isInverted { mask = mask.inverted }
        if background.hair > 0 || !key.refining.isEmpty {
            try Task.checkCancellation()
            let colors = try Raster(size: CGSize(width: width, height: height)) { $0.drawUpright(image, in: CGRect(x: 0, y: 0, width: width, height: height)) }.colors
            var extra: [Float]?
            for stroke in key.refining {
                let brush = try MaskImage.brush(stroke, width: width, height: height, long: long).values
                extra = extra.map { zip($0, brush).map { max($0, $1) } } ?? brush
            }
            let refined = Matting.refine(colors, mask: mask.values, width: width, height: height, reach: Int((background.hair * long).rounded()), extra: extra)
            try Task.checkCancellation()
            mask = MaskImage(refined.alpha, width: width, height: height)
            let amount = Float(background.decontamination)
            if amount > 0 { result = try Raster(colors: zip(colors, refined.foreground).map { $0 + ($1 - $0) * amount }, width: width, height: height).cgImage() }
        }
        mask = try mask.edged(smoothing: background.smoothing, contrast: background.contrast, long: long)
            .adjusted(expansion: background.expansion * long, feather: background.feather * long)
        return Edge(image: result, mask: mask)
    }

    /// レイヤーを表示する範囲。座標はキャンバス。
    static func layerMask(_ settings: LayerMask, canvas: CGSize, assets: URL) throws -> MaskImage {
        let width = Int(canvas.width), height = Int(canvas.height), long = Double(max(width, height))
        var mask = if let file = settings.file { try MaskImage(files: [assets.appending(path: file)], width: width, height: height) } else {
            MaskImage(width: width, height: height, filledWith: settings.isFilled ? 255 : 0)
        }
        try mask.paint(settings.strokes, long: long)
        mask = try mask.adjusted(expansion: settings.expansion * long, feather: settings.feather * long)
        return settings.isInverted ? mask.inverted : mask
    }
}

extension Raster {
    /// 乗算前の色（0〜1）。w成分が透明度。
    var colors: [SIMD4<Float>] {
        pixels.withUnsafeBytes { raw in
            (0..<width * height).map { i in
                var color = SIMD4(Float(raw[i * 4]), Float(raw[i * 4 + 1]), Float(raw[i * 4 + 2]), Float(raw[i * 4 + 3])) / 255
                let alpha = color.w
                if alpha > 0, alpha < 1 { color /= alpha; color.w = alpha }
                return color
            }
        }
    }

    init(colors: [SIMD4<Float>], width: Int, height: Int) {
        var pixels = Data(count: width * height * 4)
        pixels.withUnsafeMutableBytes { raw in
            for (i, color) in colors.enumerated() {
                var value = color * color.w
                value.w = color.w
                let bytes = SIMD4<UInt8>(clamping: SIMD4<Int32>((value * 255).rounded(.toNearestOrAwayFromZero)))
                for k in 0..<4 { raw[i * 4 + k] = bytes[k] }
            }
        }
        self.init(width: width, height: height, pixels: pixels)
    }

    /// 透明度にマスクを掛ける。
    func masked(by mask: MaskImage) -> Raster {
        var result = self
        result.pixels.withUnsafeMutableBytes { raw in
            mask.pixels.withUnsafeBytes { mask in
                for i in 0..<width * height where mask[i] < 255 {
                    for k in 0..<4 { raw[i * 4 + k] = UInt8((Int(raw[i * 4 + k]) * Int(mask[i]) + 127) / 255) }
                }
            }
        }
        return result
    }

    var alphaMask: MaskImage {
        MaskImage(width: width, height: height, pixels: pixels.withUnsafeBytes { raw in Data((0..<width * height).map { raw[$0 * 4 + 3] }) })
    }

    /// 2枚の間を、マスクの割合で取る。重ねるのではないので、半透明の部分が濃くならない。
    func mixed(with other: Raster, mask: MaskImage?, amount: Double) -> Raster {
        var result = self
        let amount = Int(amount * 256)
        result.pixels.withUnsafeMutableBytes { raw in
            other.pixels.withUnsafeBytes { other in
                for i in 0..<width * height {
                    let weight = (mask.map { Int($0.pixels[i]) } ?? 255) * amount
                    guard weight > 0 else { continue }
                    for k in 0..<4 { let a = Int(raw[i * 4 + k]); raw[i * 4 + k] = UInt8(clamping: a + (Int(other[i * 4 + k]) - a) * weight / (255 * 256)) }
                }
            }
        }
        return result
    }
}
