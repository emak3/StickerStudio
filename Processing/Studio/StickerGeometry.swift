import CoreGraphics
import Foundation

/// 元画像の座標とキャンバスの座標を結ぶ変換。どちらも左上原点で、下に向かって増える。
///
/// 描画と、画面上の指の位置から元画像の位置を求める処理が、必ず同じ計算を使うようにする。
struct StickerGeometry: Sendable {
    let source: CGSize
    /// 反転と90度回転を済ませた画像の大きさ。
    let oriented: CGSize
    /// `oriented` の中の切り取り範囲（ピクセル）。
    let cropRect: CGRect
    let sourceToOriented: CGAffineTransform
    let orientedToCanvas: CGAffineTransform
    /// 四隅を動かしたあとの位置（キャンバスのピクセル、左上から時計回り）。変形していなければnil。
    let quad: [CGPoint]?
    private let warp: Homography?

    var sourceToCanvas: CGAffineTransform { sourceToOriented.concatenating(orientedToCanvas) }
    /// 元画像の1ピクセルが、キャンバスで何ピクセルになるか。
    var scale: CGFloat { let t = sourceToCanvas; return (t.a * t.a + t.b * t.b).squareRoot() }

    init(source: CGSize, crop: CropParameters, canvas: CanvasSettings, inset: CGFloat) {
        self.source = source
        let isSideways = !crop.quarterTurns.isMultiple(of: 2)
        let oriented = isSideways ? CGSize(width: source.height, height: source.width) : source
        self.oriented = oriented
        sourceToOriented = CGAffineTransform(translationX: -source.width / 2, y: -source.height / 2)
            .concatenating(.init(rotationAngle: CGFloat(crop.quarterTurns) * .pi / 2))
            .concatenating(.init(scaleX: crop.flipsHorizontally ? -1 : 1, y: crop.flipsVertically ? -1 : 1))
            .concatenating(.init(rotationAngle: crop.angle * .pi / 180))
            .concatenating(.init(translationX: oriented.width / 2, y: oriented.height / 2))

        let rect = CGRect(x: crop.rect.minX * oriented.width, y: crop.rect.minY * oriented.height,
                          width: max(1, crop.rect.width * oriented.width), height: max(1, crop.rect.height * oriented.height))
        cropRect = rect
        let box = CGSize(width: max(1, canvas.size.width - inset * 2), height: max(1, canvas.size.height - inset * 2))
        let fit = min(box.width / rect.width, box.height / rect.height) * canvas.scale
        orientedToCanvas = CGAffineTransform(translationX: -rect.midX, y: -rect.midY)
            .concatenating(.init(scaleX: fit, y: fit))
            .concatenating(.init(rotationAngle: canvas.rotation * .pi / 180))
            .concatenating(.init(translationX: canvas.size.width * (0.5 + canvas.offset.x), y: canvas.size.height * (0.5 + canvas.offset.y)))

        let corners = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
        if canvas.corners.count == 4, canvas.corners.contains(where: { $0 != .zero }) {
            let toCanvas = orientedToCanvas
            let moved = zip(corners, canvas.corners).map { CGPoint(x: $0.x + $1.x * rect.width, y: $0.y + $1.y * rect.height).applying(toCanvas) }
            warp = Homography(from: corners.map { $0.applying(toCanvas) }, to: moved)
            quad = warp == nil ? nil : moved
        } else { (quad, warp) = (nil, nil) }
    }

    /// 切り取った範囲の四隅の、キャンバスでの位置。
    var outlineOnCanvas: [CGPoint] {
        quad ?? [CGPoint(x: cropRect.minX, y: cropRect.minY), CGPoint(x: cropRect.maxX, y: cropRect.minY),
                 CGPoint(x: cropRect.maxX, y: cropRect.maxY), CGPoint(x: cropRect.minX, y: cropRect.maxY)].map { $0.applying(orientedToCanvas) }
    }

    /// 完成形の配置。`layer` を渡すと、画像レイヤーの配置になる。
    init(_ document: StickerEditDocument, frame: EditFrame, layer: UUID? = nil) {
        if let layer, layer != StickerLayer.subjectID {
            self.init(source: frame.size, crop: frame.crop, canvas: document.placement(layer: layer), inset: 0)
            return
        }
        let canvas = document.canvas
        // 縁取りがキャンバスの端で切れないよう、太さの分だけ内側に収める。
        let outline = document.outline.isEnabled ? document.outline.width : 0
        self.init(source: frame.size, crop: frame.crop, canvas: canvas, inset: (canvas.margin + outline) * canvas.shortSide)
    }

    /// 切り取る前の全体。切り取り画面で使う。
    init(uncropped frame: EditFrame, longSide: Int) {
        let canvas = Self.uncroppedCanvas(frame, longSide: longSide)
        var crop = frame.crop
        crop.rect = CGRect(x: 0, y: 0, width: 1, height: 1)
        self.init(source: frame.size, crop: crop, canvas: canvas, inset: 0)
    }

    static func uncroppedCanvas(_ frame: EditFrame, longSide: Int) -> CanvasSettings {
        let (width, height) = frame.crop.quarterTurns.isMultiple(of: 2) ? (frame.width, frame.height) : (frame.height, frame.width)
        let scale = Double(longSide) / Double(max(width, height))
        var canvas = CanvasSettings()
        canvas.width = max(1, Int((Double(width) * scale).rounded()))
        canvas.height = max(1, Int((Double(height) * scale).rounded()))
        return canvas
    }

    /// キャンバス上の点を、元画像の中での正規化した位置に直す。
    func sourcePoint(fromCanvas point: CGPoint) -> CGPoint {
        let point = (warp?.inverse?.map(point) ?? point).applying(sourceToCanvas.inverted())
        return CGPoint(x: point.x / source.width, y: point.y / source.height)
    }

    /// 元画像の中での位置を、キャンバス上の点に直す。
    func canvasPoint(fromSource point: CGPoint) -> CGPoint {
        let point = CGPoint(x: point.x * source.width, y: point.y * source.height).applying(sourceToCanvas)
        return warp?.map(point) ?? point
    }

    /// 元画像の長辺に対する割合を、キャンバス上の長さに直す。
    func canvasLength(_ value: Double) -> CGFloat { value * max(source.width, source.height) * scale }
}

/// 四角形を別の四角形へ写す変換。
struct Homography: Sendable, Equatable {
    /// 行ごとに並べた3×3の行列。
    let m: [Double]

    init?(from a: [CGPoint], to b: [CGPoint]) {
        guard Self.isConvex(b), let first = Self.fromUnitSquare(a), let second = Self.fromUnitSquare(b), let back = Self(first).inverse else { return nil }
        m = Self.multiply(second, back.m)
    }

    private init(_ m: [Double]) { self.m = m }

    func map(_ p: CGPoint) -> CGPoint {
        let w = m[6] * p.x + m[7] * p.y + m[8]
        return CGPoint(x: (m[0] * p.x + m[1] * p.y + m[2]) / w, y: (m[3] * p.x + m[4] * p.y + m[5]) / w)
    }

    var inverse: Homography? {
        let c = [m[4] * m[8] - m[5] * m[7], m[2] * m[7] - m[1] * m[8], m[1] * m[5] - m[2] * m[4],
                 m[5] * m[6] - m[3] * m[8], m[0] * m[8] - m[2] * m[6], m[2] * m[3] - m[0] * m[5],
                 m[3] * m[7] - m[4] * m[6], m[1] * m[6] - m[0] * m[7], m[0] * m[4] - m[1] * m[3]]
        let determinant = m[0] * c[0] + m[1] * c[3] + m[2] * c[6]
        return abs(determinant) < 1e-12 ? nil : Homography(c.map { $0 / determinant })
    }

    /// 四隅が交差したり、へこんだりしていないか。
    static func isConvex(_ p: [CGPoint]) -> Bool {
        let turns = p.indices.map { i -> CGFloat in
            let a = p[i], b = p[(i + 1) % 4], c = p[(i + 2) % 4]
            return (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
        }
        return turns.allSatisfy { $0 > 1 } || turns.allSatisfy { $0 < -1 }
    }

    private static func fromUnitSquare(_ p: [CGPoint]) -> [Double]? {
        let sx = p[0].x - p[1].x + p[2].x - p[3].x, sy = p[0].y - p[1].y + p[2].y - p[3].y
        let dx1 = p[1].x - p[2].x, dx2 = p[3].x - p[2].x, dy1 = p[1].y - p[2].y, dy2 = p[3].y - p[2].y
        let base = dx1 * dy2 - dx2 * dy1
        guard abs(base) > 1e-9 else { return nil }
        let g = (sx * dy2 - dx2 * sy) / base, h = (dx1 * sy - sx * dy1) / base
        return [p[1].x - p[0].x + g * p[1].x, p[3].x - p[0].x + h * p[3].x, p[0].x,
                p[1].y - p[0].y + g * p[1].y, p[3].y - p[0].y + h * p[3].y, p[0].y, g, h, 1]
    }

    private static func multiply(_ a: [Double], _ b: [Double]) -> [Double] {
        (0..<9).map { i in (0..<3).reduce(0) { $0 + a[i / 3 * 3 + $1] * b[$1 * 3 + i % 3] } }
    }
}
