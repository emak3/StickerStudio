import CoreGraphics
import Foundation

/// 図形と手描きの線を描く。
enum LayerArtist {
    /// 中心を原点にした図形の輪郭。
    static func path(_ shape: ShapeStyle, size: CGSize) -> CGPath {
        let rect = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        let radius = min(size.width, size.height) / 2 * min(1, max(0, shape.cornerRadius)), count = max(3, shape.pointCount)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height) }
        /// 中心の周りに並ぶ点。
        func ring(_ total: Int, _ reach: (Int) -> CGFloat) -> [CGPoint] {
            (0..<total).map { i in
                let angle = CGFloat(i) / CGFloat(total) * 2 * .pi - .pi / 2
                return at(0.5 + cos(angle) * reach(i) / 2, 0.5 + sin(angle) * reach(i) / 2)
            }
        }
        let path = CGMutablePath()
        switch shape.kind {
        case .circle: path.addEllipse(in: rect)
        case .rectangle: path.addRoundedRect(in: rect, cornerWidth: radius, cornerHeight: radius)
        case .heart:
            path.move(to: at(0.5, 0.98))
            path.addCurve(to: at(0, 0.32), control1: at(0.36, 0.84), control2: at(0, 0.62))
            path.addCurve(to: at(0.5, 0.22), control1: at(0, -0.06), control2: at(0.4, -0.06))
            path.addCurve(to: at(1, 0.32), control1: at(0.6, -0.06), control2: at(1, -0.06))
            path.addCurve(to: at(0.5, 0.98), control1: at(1, 0.62), control2: at(0.64, 0.84))
            path.closeSubpath()
        case .star: return rounded(ring(count * 2) { $0.isMultiple(of: 2) ? 1 : 0.5 }, radius: radius * 0.4)
        case .polygon: return rounded(ring(count) { _ in 1 }, radius: radius * 0.7)
        case .burst: return rounded(ring(max(8, count * 2)) { $0.isMultiple(of: 2) ? 1 : 0.74 }, radius: 0)
        case .badge:
            // 縁が細かく波打つ丸いメダル。
            let waves = max(8, count * 2)
            path.addLines(between: (0..<360).map { i in
                let angle = CGFloat(i) * .pi / 180, reach = 0.94 + 0.06 * cos(angle * CGFloat(waves))
                return at(0.5 + cos(angle) * reach / 2, 0.5 + sin(angle) * reach / 2)
            })
            path.closeSubpath()
        case .cloud: return cloud(in: rect.insetBy(dx: rect.width * 0.09, dy: rect.height * 0.11))
        case .blossom:
            return (0..<count).reduce(CGPath(ellipseIn: rect.insetBy(dx: rect.width * 0.25, dy: rect.height * 0.25), transform: nil)) { flower, i in
                let angle = CGFloat(i) / CGFloat(count) * 2 * .pi - .pi / 2, petal = min(0.24, 0.85 / CGFloat(count))
                let center = at(0.5 + cos(angle) * (0.5 - petal), 0.5 + sin(angle) * (0.5 - petal))
                return flower.union(CGPath(ellipseIn: CGRect(x: center.x - petal * rect.width, y: center.y - petal * rect.height, width: petal * 2 * rect.width, height: petal * 2 * rect.height), transform: nil))
            }
        case .drop:
            path.move(to: at(0.5, 0))
            path.addCurve(to: at(0.86, 0.64), control1: at(0.58, 0.22), control2: at(0.86, 0.42))
            path.addCurve(to: at(0.5, 1), control1: at(0.86, 0.86), control2: at(0.7, 1))
            path.addCurve(to: at(0.14, 0.64), control1: at(0.3, 1), control2: at(0.14, 0.86))
            path.addCurve(to: at(0.5, 0), control1: at(0.14, 0.42), control2: at(0.42, 0.22))
            path.closeSubpath()
        case .bolt: return rounded([at(0.6, 0), at(0.14, 0.58), at(0.46, 0.58), at(0.36, 1), at(0.86, 0.38), at(0.54, 0.38)], radius: radius * 0.2)
        case .moon:
            let whole = CGPath(ellipseIn: rect, transform: nil)
            return whole.subtracting(CGPath(ellipseIn: CGRect(x: rect.minX + rect.width * 0.42, y: rect.minY - rect.height * 0.24, width: rect.width * 0.88, height: rect.height * 0.88), transform: nil))
        case .crown: return rounded([at(0, 0.22), at(0.27, 0.5), at(0.5, 0.08), at(0.73, 0.5), at(1, 0.22), at(0.88, 0.92), at(0.12, 0.92)], radius: radius * 0.25)
        case .arrow: return rounded([at(0, 0.32), at(0.52, 0.32), at(0.52, 0.06), at(1, 0.5), at(0.52, 0.94), at(0.52, 0.68), at(0, 0.68)], radius: radius * 0.25)
        case .cross:
            return rounded([at(0.32, 0), at(0.68, 0), at(0.68, 0.32), at(1, 0.32), at(1, 0.68), at(0.68, 0.68), at(0.68, 1), at(0.32, 1), at(0.32, 0.68), at(0, 0.68), at(0, 0.32), at(0.32, 0.32)], radius: radius * 0.3)
        case .bubble:
            let body = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.82), corner = min(body.width, body.height) / 2 * min(1, max(0, shape.cornerRadius * 1.6))
            let tail = CGMutablePath()
            tail.move(to: at(0.22, 0.7))
            tail.addQuadCurve(to: at(0.16, 1), control: at(0.24, 0.9))
            tail.addQuadCurve(to: at(0.46, 0.74), control: at(0.38, 0.94))
            tail.closeSubpath()
            return CGPath(roundedRect: body, cornerWidth: corner, cornerHeight: corner, transform: nil).union(tail)
        case .freeform:
            guard shape.points.count > 2 else { break }
            let points = shape.points.map { at($0.x, $0.y) }
            path.move(to: middle(points[points.count - 1], points[0]))
            for (i, point) in points.enumerated() { path.addQuadCurve(to: middle(point, points[(i + 1) % points.count]), control: point) }
            path.closeSubpath()
        }
        return path
    }

    /// 雲のように縁がふくらんだ形。
    static func cloud(in rect: CGRect) -> CGPath {
        let count = max(8, Int((rect.width + rect.height) / min(rect.width, rect.height) * 4))
        var path: CGPath = CGPath(ellipseIn: rect, transform: nil)
        for i in 0..<count {
            let angle = CGFloat(i) / CGFloat(count) * 2 * .pi, radius = min(rect.width, rect.height) * 0.2
            path = path.union(CGPath(ellipseIn: CGRect(x: rect.midX + cos(angle) * rect.width * 0.46 - radius, y: rect.midY + sin(angle) * rect.height * 0.42 - radius, width: radius * 2, height: radius * 2), transform: nil))
        }
        return path
    }

    private static func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

    private static func rounded(_ points: [CGPoint], radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        guard radius > 0.5 else { path.addLines(between: points); path.closeSubpath(); return path }
        path.move(to: middle(points[points.count - 1], points[0]))
        for (i, point) in points.enumerated() { path.addArc(tangent1End: point, tangent2End: middle(point, points[(i + 1) % points.count]), radius: radius) }
        path.closeSubpath()
        return path
    }

    static func size(_ shape: ShapeStyle, canvas: CGSize) -> CGSize {
        let side = min(canvas.width, canvas.height)
        return CGSize(width: max(1, shape.width * side), height: max(1, shape.height * side))
    }

    /// 中心を原点にした座標で描く。
    static func draw(_ shape: ShapeStyle, in context: CGContext, canvas: CGSize) {
        let side = min(canvas.width, canvas.height), path = path(shape, size: size(shape, canvas: canvas))
        if let fill = shape.fill {
            context.addPath(path)
            context.fillGradient(from: fill, to: shape.endColor, over: path.boundingBox)
        }
        guard shape.strokeWidth > 0 else { return }
        context.addPath(path)
        context.setStrokeColor(shape.strokeColor.cgColor)
        context.setLineWidth(shape.strokeWidth * side)
        context.setLineJoin(.round)
        context.strokePath()
    }

    /// 左上原点の、キャンバスの座標で描く。
    static func draw(_ strokes: [DrawingStroke], in context: CGContext, canvas: CGSize) {
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for stroke in strokes {
            let width = max(1, stroke.width * min(canvas.width, canvas.height))
            context.saveGState()
            defer { context.restoreGState() }
            context.setBlendMode(stroke.isEraser ? .clear : stroke.brush == .marker ? .multiply : .normal)
            context.setStrokeColor(stroke.color.cgColor)
            context.setLineWidth(width)
            if !stroke.isEraser {
                switch stroke.brush {
                case .pen: break
                case .marker: context.setLineCap(.square); context.setAlpha(0.5)
                case .neon:
                    // 白い芯のまわりに、選んだ色の光を重ねる。
                    let points = stroke.points.map { CGPoint(x: $0.x * canvas.width, y: $0.y * canvas.height) }
                    context.setShadow(offset: .zero, blur: width * 1.5, color: stroke.color.cgColor)
                    context.addPolyline(points)
                    context.strokePath()
                    context.setShadow(offset: .zero, blur: 0, color: nil)
                    context.setStrokeColor(RGBAColor.white.withOpacity(stroke.color.alpha).cgColor)
                    context.setLineWidth(width * 0.45)
                }
            }
            context.addPolyline(stroke.points.map { CGPoint(x: $0.x * canvas.width, y: $0.y * canvas.height) })
            context.strokePath()
        }
    }
}

extension CGContext {
    /// 今のパスを塗る。`end` があれば上から下へのグラデーションにする。
    func fillGradient(from start: RGBAColor, to end: RGBAColor?, over bounds: CGRect) {
        guard let end, let gradient = CGGradient(colorsSpace: Raster.colorSpace, colors: [start.cgColor, end.cgColor] as CFArray, locations: nil) else {
            setFillColor(start.cgColor)
            fillPath()
            return
        }
        saveGState()
        clip()
        drawLinearGradient(gradient, start: CGPoint(x: bounds.midX, y: bounds.minY), end: CGPoint(x: bounds.midX, y: bounds.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        restoreGState()
    }
}
