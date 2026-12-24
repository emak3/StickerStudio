import CoreGraphics
import Foundation

/// 筆でなぞった部分だけを直す。元の画像は変えず、描くたびに同じ手順で作る。
///
/// アクターの中から使う前提で、同時アクセスには対応しない。
final class RetouchEngine {
    private struct Key: Hashable { var asset: String; var index: Int; var side: Int }
    /// 途中まで直した結果。線を1本足すたびに最初からやり直さないために使う。
    private var latest: (key: Key, strokes: [RetouchStroke], raster: Raster)?

    func apply(_ frame: EditFrame, to image: CGImage) throws -> CGImage {
        guard !frame.retouches.isEmpty else { return image }
        let key = Key(asset: frame.asset, index: frame.assetIndex, side: max(image.width, image.height))
        var raster: Raster, done = 0
        if let latest, latest.key == key, frame.retouches.starts(with: latest.strokes) { (raster, done) = (latest.raster, latest.strokes.count) } else {
            raster = try Raster(size: CGSize(width: image.width, height: image.height)) { $0.drawUpright(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height)) }
        }
        for (index, stroke) in frame.retouches.enumerated().dropFirst(done) {
            try Task.checkCancellation()
            // 描いている途中の最後の1本は、点が増えるので途中経過に含めない。
            if index == frame.retouches.count - 1 { latest = (key, Array(frame.retouches.dropLast()), raster) }
            try Self.apply(stroke, to: &raster)
        }
        return try raster.cgImage()
    }

    /// 線の周りだけを切り出して処理する。
    private static func apply(_ stroke: RetouchStroke, to raster: inout Raster) throws {
        guard !stroke.points.isEmpty else { return }
        let size = CGSize(width: raster.width, height: raster.height), long = Double(max(raster.width, raster.height)), line = max(2, stroke.width * long)
        let points = stroke.points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        let xs = points.map(\.x), ys = points.map(\.y), margin = line * 1.5 + 4
        let area = CGRect(x: xs.min()! - margin, y: ys.min()! - margin, width: xs.max()! - xs.min()! + margin * 2, height: ys.max()! - ys.min()! + margin * 2)
            .intersection(CGRect(origin: .zero, size: size)).integral
        guard area.width >= 1, area.height >= 1 else { return }
        let width = Int(area.width), height = Int(area.height)
        let local = EraserStroke(mode: .restore, width: line, points: points.map { CGPoint(x: ($0.x - area.minX) / area.width, y: ($0.y - area.minY) / area.height) }, hardness: min(0.99, stroke.hardness))
        let brush = try MaskImage.brush(local, width: width, height: height, long: 1).values
        let source = raster.colors(in: area), fixed: [SIMD4<Float>]
        switch stroke.kind {
        case .clone: fixed = raster.colors(in: area.offsetBy(dx: (stroke.offset.x * size.width).rounded(), dy: (stroke.offset.y * size.height).rounded()))
        case .heal: fixed = heal(source, brush, raster, area, line)
        case .blur: fixed = mean(source, width, height, radius: max(1, Int(line * 0.12)))
        case .sharpen:
            let soft = mean(source, width, height, radius: max(1, Int(long * 0.0015)))
            fixed = zip(source, soft).map { ($0 + ($0 - $1) * 0.8).clamped(lowerBound: .zero, upperBound: .one) }
        case .redEye:
            // 赤だけが強い画素を、緑と青の明るさに合わせて暗い無彩色にする。
            fixed = source.map { c in
                let other = (c.y + c.z) / 2, redness = min(1, max(0, (c.x - other * 1.35) * 5))
                return c + (SIMD4(other * 0.7, other * 0.7, other * 0.7, c.w) - c) * redness
            }
        }
        raster.write(source.indices.map { i in
            var color = source[i] + (fixed[i] - source[i]) * brush[i] * Float(stroke.opacity)
            // コピー以外は、画像の透明な部分の形を変えない。
            if stroke.kind != .clone { color.w = source[i].w }
            return color
        }, in: area)
    }

    /// 周りの色で埋め、近くのよく似た場所から細かい模様を移す。
    private static func heal(_ source: [SIMD4<Float>], _ brush: [Float], _ raster: Raster, _ area: CGRect, _ line: Double) -> [SIMD4<Float>] {
        let width = Int(area.width), height = Int(area.height)
        var known = source
        for i in known.indices { known[i] = brush[i] > 0.02 || source[i].w < 0.5 ? .zero : SIMD4(source[i].x, source[i].y, source[i].z, 1) }
        let filled = Matting.spread(known, width, height)
        let ring = known.indices.filter { known[$0].w > 0 }
        var best: (score: Float, patch: [SIMD4<Float>])?
        let bounds = CGRect(x: 0, y: 0, width: raster.width, height: raster.height)
        for distance in [1.3, 2.2] {
            for step in 0..<8 {
                let angle = Double(step) * .pi / 4, reach = max(line, min(area.width, area.height) * 0.6) * distance
                let moved = area.offsetBy(dx: (cos(angle) * reach).rounded(), dy: (sin(angle) * reach).rounded())
                guard bounds.contains(moved) else { continue }
                let patch = raster.colors(in: moved)
                var score: Float = 0
                for i in stride(from: 0, to: ring.count, by: 3) { let d = patch[ring[i]] - source[ring[i]]; score += (d * d).sum() }
                if best.map({ score < $0.score }) ?? true { best = (score, patch) }
            }
        }
        guard let patch = best?.patch else { return filled }
        let base = mean(patch, width, height, radius: max(2, Int(line * 0.3)))
        return filled.indices.map { i in
            var color = (filled[i] + patch[i] - base[i]).clamped(lowerBound: .zero, upperBound: .one)
            color.w = 1
            return color
        }
    }

    private static func mean(_ colors: [SIMD4<Float>], _ width: Int, _ height: Int, radius: Int) -> [SIMD4<Float>] {
        // 透明な画素の色が混ざらないように、透明度を掛けてから平均する。
        let channels = (0..<4).map { k in Matting.boxMean(colors.map { k == 3 ? $0.w : $0[k] * $0.w }, width, height, radius: radius) }
        return colors.indices.map { i in
            let alpha = channels[3][i]
            return alpha > 0.001 ? SIMD4(channels[0][i] / alpha, channels[1][i] / alpha, channels[2][i] / alpha, alpha) : colors[i]
        }
    }
}

extension Raster {
    /// 一部の色を取り出す。画像の外は、いちばん近い端の色になる。
    func colors(in area: CGRect) -> [SIMD4<Float>] {
        let left = Int(area.minX), top = Int(area.minY), columns = Int(area.width), rows = Int(area.height)
        return pixels.withUnsafeBytes { raw in
            (0..<columns * rows).map { index in
                let x = min(width - 1, max(0, left + index % columns)), y = min(height - 1, max(0, top + index / columns)), i = (y * width + x) * 4
                var color = SIMD4(Float(raw[i]), Float(raw[i + 1]), Float(raw[i + 2]), Float(raw[i + 3])) / 255
                let alpha = color.w
                if alpha > 0, alpha < 1 { color /= alpha; color.w = alpha }
                return color
            }
        }
    }

    mutating func write(_ colors: [SIMD4<Float>], in area: CGRect) {
        let left = Int(area.minX), top = Int(area.minY), columns = Int(area.width), stride = width
        pixels.withUnsafeMutableBytes { raw in
            for (index, color) in colors.enumerated() {
                var value = color * color.w
                value.w = color.w
                let i = ((top + index / columns) * stride + left + index % columns) * 4
                for k in 0..<4 { raw[i + k] = UInt8(max(0, min(255, value[k] * 255 + 0.5))) }
            }
        }
    }
}
