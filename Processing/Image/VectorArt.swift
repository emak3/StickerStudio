import CoreGraphics
import Foundation

/// アプリに入れたSVGの絵。`scripts/make-art.py` が書き出す範囲だけを読む。
///
/// 使えるのは `path`（M L H V C Q Zの絶対座標）、`circle`、`ellipse`、`rect`、`g`、`clipPath` と、`fill`、`stroke`、`transform`。線の端と角は、いつも丸い。
struct VectorArt {
    enum Failure: Error { case unreadable }

    struct Shape { let path: CGPath; let color: CGColor; let clips: [CGPath] }
    let shapes: [Shape]

    init(svg: Data) throws {
        let reader = Reader(), parser = XMLParser(data: svg)
        parser.delegate = reader
        guard parser.parse(), !reader.isBroken, !reader.shapes.isEmpty else { throw Failure.unreadable }
        shapes = reader.shapes
    }

    func draw(in context: CGContext) {
        for shape in shapes {
            context.saveGState()
            for clip in shape.clips { context.addPath(clip); context.clip() }
            context.setFillColor(shape.color)
            context.addPath(shape.path)
            context.fillPath()
            context.restoreGState()
        }
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var shapes: [Shape] = []
        var isBroken = false
        private var groups: [(transform: CGAffineTransform, clips: [CGPath])] = [(.identity, [])]
        private var clips: [String: CGPath] = [:]
        private var clipID: String?

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            let number = { (key: String) in attributes[key].flatMap(Double.init).map { CGFloat($0) } ?? 0 }
            let transform = attributes["transform"].map(Self.transform) ?? .identity
            let shape: CGPath
            switch name {
            case "g":
                let outer = groups[groups.count - 1]
                var all = transform.concatenating(outer.transform), inner = outer.clips
                if let value = attributes["clip-path"] {
                    guard let clip = clips[String(value.dropFirst(5).dropLast())]?.copy(using: &all) else { isBroken = true; return }
                    inner.append(clip)
                }
                groups.append((all, inner))
                return
            case "clipPath": clipID = attributes["id"]; return
            case "circle": shape = CGPath(ellipseIn: CGRect(x: number("cx") - number("r"), y: number("cy") - number("r"), width: number("r") * 2, height: number("r") * 2), transform: nil)
            case "ellipse": shape = CGPath(ellipseIn: CGRect(x: number("cx") - number("rx"), y: number("cy") - number("ry"), width: number("rx") * 2, height: number("ry") * 2), transform: nil)
            case "rect":
                let radius = min(number("rx"), number("width") / 2, number("height") / 2)
                shape = CGPath(roundedRect: CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height")), cornerWidth: radius, cornerHeight: radius, transform: nil)
            case "path":
                guard let path = Self.path(attributes["d"] ?? "") else { isBroken = true; return }
                shape = path
            case "svg", "title": return
            default: isBroken = true; return
            }
            if let clipID {
                var turn = transform
                clips[clipID] = shape.copy(using: &turn)
                return
            }
            let group = groups[groups.count - 1]
            var turn = transform.concatenating(group.transform)
            for (key, path) in [("fill", shape), ("stroke", shape.copy(strokingWithWidth: max(0.1, number("stroke-width")), lineCap: .round, lineJoin: .round, miterLimit: 1))] {
                guard let value = attributes[key], value != "none" else { continue }
                guard let color = Self.color(value), let placed = path.copy(using: &turn) else { isBroken = true; return }
                shapes.append(Shape(path: placed, color: color, clips: group.clips))
            }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "g" { groups.removeLast() } else if name == "clipPath" { clipID = nil }
        }

        private static func color(_ value: String) -> CGColor? {
            guard value.hasPrefix("#"), value.count == 7, let hex = UInt32(value.dropFirst(), radix: 16) else { return nil }
            return CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }

        private static func numbers(_ text: some StringProtocol) -> [CGFloat] { text.split { $0 == " " || $0 == "," }.compactMap { Double($0).map { CGFloat($0) } } }

        /// 左に書いたものほど、あとから効く。
        private static func transform(_ text: String) -> CGAffineTransform {
            text.split(separator: ")").reduce(.identity) { result, part in
                let pieces = part.split(separator: "("), n = pieces.count == 2 ? numbers(pieces[1]) : []
                let next: CGAffineTransform = switch (pieces.first?.trimmingCharacters(in: .whitespaces), n.count) {
                case ("translate", 2): .init(translationX: n[0], y: n[1])
                case ("scale", 2): .init(scaleX: n[0], y: n[1])
                case ("rotate", 3): CGAffineTransform(translationX: n[1], y: n[2]).rotated(by: n[0] * .pi / 180).translatedBy(x: -n[1], y: -n[2])
                default: .identity
                }
                return next.concatenating(result)
            }
        }

        private static func path(_ text: String) -> CGPath? {
            let path = CGMutablePath()
            var rest = text[...]
            while let command = rest.first {
                rest = rest.dropFirst()
                let end = rest.firstIndex { $0.isLetter } ?? rest.endIndex, n = numbers(rest[..<end])
                rest = rest[end...]
                let step = switch command { case "M", "L": 2; case "H", "V": 1; case "Q": 4; case "C": 6; case "Z": 0; case " ": 0; default: -1 }
                if command == " " { continue }
                if step == 0 { path.closeSubpath(); continue }
                guard step > 0, !n.isEmpty, n.count.isMultiple(of: step), command == "M" || !path.isEmpty else { return nil }
                for i in stride(from: 0, to: n.count, by: step) {
                    let point = { (offset: Int) in CGPoint(x: n[i + offset], y: n[i + offset + 1]) }
                    switch command {
                    case "M" where i == 0: path.move(to: point(0))
                    case "M", "L": path.addLine(to: point(0))
                    case "H": path.addLine(to: CGPoint(x: n[i], y: path.currentPoint.y))
                    case "V": path.addLine(to: CGPoint(x: path.currentPoint.x, y: n[i]))
                    case "Q": path.addQuadCurve(to: point(2), control: point(0))
                    default: path.addCurve(to: point(4), control1: point(0), control2: point(2))
                    }
                }
            }
            return path.isEmpty ? nil : path
        }
    }
}
