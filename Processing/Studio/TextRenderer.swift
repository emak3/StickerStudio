import CoreText
import UIKit

/// 文字の組版と描画。日本語・英語・絵文字が混ざっていても、Core Textが適切なフォントを補う。
enum TextRenderer {
    struct FontChoice: Identifiable, Hashable, Sendable {
        var name: String
        var displayName: String
        var id: String { name }
    }

    /// アプリに同梱したフォント（SIL Open Font License）。漢字まで使えるものを先に並べ、「チェリーボム」から後ろは、ない文字をシステムのフォントで補う。
    static let bundled: [FontChoice] = [
        .init(name: "DelaGothicOne-Regular", displayName: "デラゴシック"), .init(name: "MochiyPopOne-Regular", displayName: "モッチーポップ"),
        .init(name: "PottaOne-Regular", displayName: "ポッタ"), .init(name: "HachiMaruPop-Regular", displayName: "はちまるポップ"),
        .init(name: "YuseiMagic-Regular", displayName: "油性マジック"), .init(name: "RocknRollOne-Regular", displayName: "ロックンロール"),
        .init(name: "ReggaeOne-Regular", displayName: "レゲエ"), .init(name: "RampartOne-Regular", displayName: "ランパート"),
        .init(name: "DotGothic16-Regular", displayName: "ドットゴシック"), .init(name: "TrainOne-Regular", displayName: "トレイン"),
        .init(name: "Stick-Regular", displayName: "ステッキ"), .init(name: "Yomogi-Regular", displayName: "よもぎ"),
        .init(name: "CherryBombOne-Regular", displayName: "チェリーボム"), .init(name: "DarumadropOne-Regular", displayName: "だるまドロップ"),
        .init(name: "Chokokutai-Regular", displayName: "ちょこ食体"), .init(name: "SlacksideOne-Regular", displayName: "スラックサイド"),
        .init(name: "PaletteMosaic-Regular", displayName: "パレットモザイク"), .init(name: "Bangers-Regular", displayName: "Bangers"),
    ]

    static func isBundled(_ name: String) -> Bool { bundled.contains { $0.name == name } }

    /// 一覧に出すフォント。端末にないものは除く。
    static let fonts: [FontChoice] = ([
        .init(name: "", displayName: "システム"), .init(name: roundedName, displayName: "丸ゴシック"),
    ] + bundled + [
        .init(name: "HiraMaruProN-W4", displayName: "ヒラギノ丸ゴ"), .init(name: "HiraMinProN-W6", displayName: "ヒラギノ明朝"),
        .init(name: "AvenirNext-Bold", displayName: "Avenir Next"), .init(name: "MarkerFelt-Wide", displayName: "Marker Felt"),
        .init(name: "ChalkboardSE-Bold", displayName: "Chalkboard"), .init(name: "Futura-Bold", displayName: "Futura"),
    ]).filter { $0.name.isEmpty || $0.name == roundedName || UIFont(name: $0.name, size: 12) != nil }

    static let roundedName = "system-rounded"

    static func displayName(of name: String) -> String {
        fonts.first { $0.name == name }?.displayName ?? UIFont(name: name, size: 12)?.familyName ?? "システム"
    }

    static func font(_ style: TextStyle, size: CGFloat) -> UIFont {
        let system = UIFont.systemFont(ofSize: size, weight: style.isBold ? .heavy : .regular)
        var font: UIFont = switch style.fontName {
        case "": system
        case roundedName: UIFont(descriptor: system.fontDescriptor.withDesign(.rounded) ?? system.fontDescriptor, size: size)
        default: UIFont(name: style.fontName, size: size) ?? system
        }
        if style.isBold, !font.fontDescriptor.symbolicTraits.contains(.traitBold),
           let bold = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitBold)) {
            font = UIFont(descriptor: bold, size: size)
        }
        return font
    }

    private static func attributed(_ style: TextStyle, _ text: String, shortSide: Double) -> NSAttributedString {
        let size = max(4, style.size * shortSide)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = switch style.alignment { case .leading: .left; case .center: .center; case .trailing: .right }
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineSpacing = max(0, style.lineSpacing) * size
        if style.lineSpacing < 0 { paragraph.maximumLineHeight = size * (1.2 + style.lineSpacing) }
        let font = font(style, size: size)
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font, .paragraphStyle: paragraph,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): style.color.cgColor,
        ]
        if style.letterSpacing != 0 { attributes[NSAttributedString.Key(kCTKernAttributeName as String)] = style.letterSpacing * size }
        // 太字のないフォントは、輪郭を同じ色でなぞって太らせる。
        if style.isBold, !font.fontDescriptor.symbolicTraits.contains(.traitBold), !style.fontName.isEmpty, style.fontName != roundedName {
            attributes[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = -3
            attributes[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = style.color.cgColor
        }
        let result = NSMutableAttributedString(string: text.isEmpty ? " " : text, attributes: attributes)
        var place = 0
        for letter in text {
            let range = NSRange(location: place, length: String(letter).utf16.count), picture = style.picture(letter)
            place += range.length
            if let picture {
                result.addAttribute(NSAttributedString.Key(kCTAdaptiveImageProviderAttributeName as String), value: glyph(picture), range: range)
                result.replaceCharacters(in: range, with: "\u{FFFC}") // 目印と同じ長さなので、後ろの位置はずれない。
            }
            if style.color.alpha == 0, picture != nil || isEmoji(letter) { result.addAttribute(NSAttributedString.Key(kCTForegroundColorAttributeName as String), value: RGBAColor.black.cgColor, range: range) }
        }
        return result
    }

    private nonisolated(unsafe) static let glyphs: NSCache<NSData, NSAdaptiveImageGlyph> = {
        let cache = NSCache<NSData, NSAdaptiveImageGlyph>()
        cache.countLimit = 64
        return cache
    }()

    private static func glyph(_ picture: InlinePicture) -> NSAdaptiveImageGlyph {
        let key = picture.data as NSData
        if let known = glyphs.object(forKey: key) { return known }
        let glyph = NSAdaptiveImageGlyph(imageContent: picture.data)
        glyphs.setObject(glyph, forKey: key)
        return glyph
    }

    /// 文字の色に関係なく、決まった色で表示される文字か。
    private static func isEmoji(_ letter: Character) -> Bool {
        guard let first = letter.unicodeScalars.first else { return false }
        return first.properties.isEmojiPresentation || letter.unicodeScalars.contains("\u{FE0F}")
    }

    /// 回転する前の文字の大きさ（キャンバスのピクセル）。
    static func size(of style: TextStyle, canvas: CGSize) -> CGSize {
        if style.curve != 0 {
            let arc = Arc(style, canvas: canvas)
            return CGSize(width: ceil(arc.bounds.width) + 2, height: ceil(arc.bounds.height) + 2)
        }
        let size = flatSize(style, canvas)
        if style.warp == .bounce {
            let room = abs(style.warpAmount) * style.size * min(canvas.width, canvas.height) * 0.3
            return CGSize(width: size.width + room, height: size.height + room)
        }
        return style.warp == .none || style.warp == .bulge ? size : CGSize(width: size.width, height: size.height * (1 + style.warpAmount))
    }

    private static func flatSize(_ style: TextStyle, _ canvas: CGSize) -> CGSize {
        let text = attributed(style, style.text, shortSide: min(canvas.width, canvas.height))
        let size = CTFramesetterSuggestFrameSizeWithConstraints(
            CTFramesetterCreateWithAttributedString(text), CFRange(), nil, CGSize(width: canvas.width, height: .greatestFiniteMagnitude), nil)
        return CGSize(width: ceil(size.width) + 2, height: ceil(size.height) + 2)
    }

    /// 円に沿って1文字ずつ置く位置。改行は空白として扱う。
    private struct Arc {
        var glyphs: [(line: CTLine, width: CGFloat, center: CGPoint, angle: CGFloat)] = []
        var bounds = CGRect.zero

        init(_ style: TextStyle, canvas: CGSize) {
            let side = min(canvas.width, canvas.height), size = max(4, style.size * side)
            let lines = style.text.map { CTLineCreateWithAttributedString(attributed(style, $0.isNewline ? " " : String($0), shortSide: side)) }
            let widths = lines.map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil)) }, total = max(1, widths.reduce(0, +))
            // 強さ1で、文字全体が円をほぼ1周する。
            let sweep = style.curve * 1.9 * .pi, radius = total / sweep
            var place = -total / 2, box = CGRect.null
            for (line, width) in zip(lines, widths) {
                let angle = (place + width / 2) / radius
                let center = CGPoint(x: sin(angle) * radius, y: radius - cos(angle) * radius)
                glyphs.append((line, width, center, angle))
                let reach = hypot(width, size) / 2 * 1.05
                box = box.union(CGRect(x: center.x - reach, y: center.y - reach, width: reach * 2, height: reach * 2))
                place += width
            }
            bounds = box.isNull ? .zero : box
        }
    }

    /// 描く部分。1文字ずつ動かすときに、分けて描く。
    enum Part: Hashable, Sendable {
        case whole
        /// 文字の後ろの背景だけ。
        case plate
        /// 空白を除いて数えた、何文字目かの範囲。`isFace` なら、縁と影を付けずに文字の面だけを描く。
        case letters(Range<Int>, isFace: Bool)
    }

    /// 1文字ずつ動かすときに数える文字の数。
    static func letterCount(_ style: TextStyle) -> Int { style.text.count { !$0.isWhitespace } }

    /// 文字を、背景と縁と影も含めて描く。`bleed` は、枠の外に余分に描く幅。
    static func draw(_ layer: StickerLayer, _ style: TextStyle, in context: CGContext, canvas: CGSize, part: Part = .whole, bleed: Int = 0) throws {
        guard !style.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let shortSide = min(canvas.width, canvas.height), size = size(of: style, canvas: canvas), points = style.size * shortSide
        let placement = CGAffineTransform(rotationAngle: layer.rotation * .pi / 180).scaledBy(x: layer.isFlipped ? -1 : 1, y: 1)
            .concatenating(.init(translationX: layer.position.x * canvas.width, y: layer.position.y * canvas.height))
        let box = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        let sheet = Sheet(canvas: canvas, bleed: bleed)

        var only: Range<Int>?, isFace = false
        if case .letters(let range, let face) = part { (only, isFace) = (range, face) }
        if let color = style.background, only == nil {
            context.saveGState()
            context.concatenate(placement)
            context.addPath(plate(style.plate, around: box, points: points))
            context.setFillColor(color.cgColor)
            context.fillPath()
            context.restoreGState()
        }

        if part == .plate { return }

        let paint = { [only] (style: TextStyle) in try sheet.raster { context in
            context.concatenate(placement)
            // 日本語フォントには斜体がないため、すべての文字を同じ角度で傾ける。
            if style.isItalic { context.concatenate(CGAffineTransform(a: 1, b: 0, c: -0.2, d: 1, tx: 0, ty: 0)) }
            if style.curve != 0 { drawArc(style, in: context, canvas: canvas, only: only) } else if style.warp == .bounce { drawLetters(style, in: context, canvas: canvas, only: only) } else if style.warp != .none { try drawWarped(style, in: context, canvas: canvas, only: only) } else { drawFlat(style, box, in: context, canvas: canvas, only: only) }
        } }
        var glyphs = try paint(style)
        if let end = style.endColor {
            glyphs = try tinted(glyphs, from: style.color, to: end, placement: placement.concatenating(.init(translationX: Double(bleed), y: Double(bleed))), box: box)
            if style.text.contains(where: { style.picture($0) != nil || isEmoji($0) }) {
                // 絵は塗りつぶさず、元の色のまま上に重ねる。
                var pictures = style
                pictures.color = style.color.withOpacity(0)
                let (tinted, untouched) = (try glyphs.cgImage(), try paint(pictures).cgImage()), bounds = sheet.bounds
                glyphs = try sheet.raster { context in context.drawUpright(tinted, in: bounds); context.drawUpright(untouched, in: bounds) }
            }
        }
        if let rim = style.rim, style.rimWidth > 0, !isFace { glyphs = try Silhouette.outlined(glyphs, OutlineSettings(isEnabled: true, color: rim, width: style.rimWidth * style.size), shortSide: shortSide) }
        if style.depth > 0 { glyphs = try extruded(glyphs, color: style.depthColor, depth: style.depth * points) }
        if isFace { return context.drawUpright(try glyphs.cgImage(), in: sheet.bounds) }
        let image = try Silhouette.outlined(glyphs, layer.outline, shortSide: shortSide).cgImage()
        context.withShadow(layer.shadow, shortSide: shortSide) { context.drawUpright(image, in: sheet.bounds) }
    }

    private static func drawFlat(_ style: TextStyle, _ box: CGRect, in context: CGContext, canvas: CGSize, only: Range<Int>?) {
        if only != nil { return drawLetters(style, in: context, canvas: canvas, only: only) }
        context.saveGState()
        context.translateBy(x: 0, y: box.maxY)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        let setter = CTFramesetterCreateWithAttributedString(attributed(style, style.text, shortSide: min(canvas.width, canvas.height)))
        CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: CGRect(x: box.minX, y: 0, width: box.width, height: box.height), transform: nil), nil), context)
        context.restoreGState()
    }

    private static func drawArc(_ style: TextStyle, in context: CGContext, canvas: CGSize, only: Range<Int>?) {
        let arc = Arc(style, canvas: canvas), points = style.size * min(canvas.width, canvas.height)
        var index = -1
        for (letter, glyph) in zip(style.text, arc.glyphs) {
            if !letter.isWhitespace { index += 1 }
            if let only, letter.isWhitespace || !only.contains(index) { continue }
            context.saveGState()
            context.translateBy(x: glyph.center.x - arc.bounds.midX, y: glyph.center.y - arc.bounds.midY)
            context.rotate(by: glyph.angle)
            context.translateBy(x: -glyph.width / 2, y: points * 0.36)
            context.scaleBy(x: 1, y: -1)
            context.textMatrix = .identity
            context.textPosition = .zero
            CTLineDraw(glyph.line, context)
            context.restoreGState()
        }
    }

    /// 1文字ずつ並べる。「はずむ」では、傾きと高さと大きさを変える。同じ言葉なら、いつも同じ並びになる。
    private static func drawLetters(_ style: TextStyle, in context: CGContext, canvas: CGSize, only: Range<Int>?) {
        let side = min(canvas.width, canvas.height), size = flatSize(style, canvas), points = style.size * side, text = attributed(style, style.text, shortSide: side)
        let frame = CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(text), CFRange(), CGPath(rect: CGRect(origin: .zero, size: size), transform: nil), nil)
        let lines = CTFrameGetLines(frame) as? [CTLine] ?? []
        var origins = [CGPoint](repeating: .zero, count: lines.count), index = 0
        CTFrameGetLineOrigins(frame, CFRange(), &origins)
        for (line, origin) in zip(lines, origins) {
            let range = CTLineGetStringRange(line), words = (style.text as NSString).substring(with: NSRange(location: range.location, length: range.length))
            var place = range.location
            for letter in words {
                let start = CTLineGetOffsetForStringIndex(line, place, nil)
                place += String(letter).utf16.count
                let width = CTLineGetOffsetForStringIndex(line, place, nil) - start
                guard !letter.isWhitespace else { continue }
                defer { index += 1 }
                if let only, !only.contains(index) { continue }
                let amount = style.warp == .bounce ? style.warpAmount : 0
                let sway = [-1.0, 0.7, -0.4, 1, -0.75, 0.5][index % 6] * amount, lift = [0.55, -0.8, 0.9, -0.35, 0.2, -1][index % 6] * amount
                context.saveGState()
                context.translateBy(x: origin.x + start + width / 2 - size.width / 2, y: size.height / 2 - origin.y - points * 0.36 + lift * points * 0.1)
                context.rotate(by: sway * 0.16)
                context.scaleBy(x: 1 + lift * 0.09, y: -(1 + lift * 0.09))
                context.textMatrix = .identity
                context.textPosition = CGPoint(x: -width / 2, y: -points * 0.36)
                CTLineDraw(CTLineCreateWithAttributedString(attributed(style, String(letter), shortSide: side)), context)
                context.restoreGState()
            }
        }
    }

    /// 平らに描いてから、縦の細い帯ごとにずらしたり伸ばしたりする。絵文字も一緒に変形できる。
    private static func drawWarped(_ style: TextStyle, in context: CGContext, canvas: CGSize, only: Range<Int>?) throws {
        let size = flatSize(style, canvas), box = CGRect(x: 0, y: 0, width: size.width, height: size.height), detail = 2.0
        let flat = try Raster(size: CGSize(width: size.width * detail, height: size.height * detail)) { context in
            context.scaleBy(x: detail, y: detail)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            drawFlat(style, box.offsetBy(dx: -size.width / 2, dy: -size.height / 2), in: context, canvas: canvas, only: only)
        }.cgImage()
        let columns = Int(size.width), amount = style.warpAmount * size.height
        for column in 0..<columns {
            guard let strip = flat.cropping(to: CGRect(x: Double(column) * detail, y: 0, width: detail, height: size.height * detail)) else { continue }
            let t = (Double(column) + 0.5) / size.width
            var (shift, stretch) = (0.0, 1.0)
            switch style.warp {
            case .none, .bounce: break
            case .arch: shift = (0.5 - sin(t * .pi)) * amount
            case .wave: shift = sin(t * 2 * .pi) * amount * 0.5
            case .rise: shift = (0.5 - t) * amount
            case .bulge: stretch = 1 + (sin(t * .pi) - 0.5) * style.warpAmount
            }
            // 帯の間にすき間が見えないよう、少し重ねる。
            context.drawUpright(strip, in: CGRect(x: Double(column) - size.width / 2, y: shift - size.height * stretch / 2, width: 1.35, height: size.height * stretch))
        }
    }

    private static func plate(_ kind: TextStyle.Plate, around box: CGRect, points: CGFloat) -> CGPath {
        let padding = points * 0.25
        switch kind {
        case .rounded:
            let rect = box.insetBy(dx: -padding, dy: -padding * 0.5), radius = min(rect.height, rect.width) * 0.22
            return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        case .bubble:
            let rect = box.insetBy(dx: -padding * 1.6, dy: -padding)
            var move = CGAffineTransform(translationX: rect.midX, y: rect.midY + rect.height * 0.11)
            let path = LayerArtist.path(ShapeStyle(kind: .bubble, cornerRadius: 0.5), size: CGSize(width: rect.width, height: rect.height * 1.22))
            return path.copy(using: &move) ?? path
        case .cloud: return LayerArtist.cloud(in: box.insetBy(dx: -padding * 2.2, dy: -padding * 1.6))
        case .burst:
            let path = LayerArtist.path(ShapeStyle(kind: .burst, pointCount: 9), size: CGSize(width: box.width * 1.5 + padding * 2, height: box.height * 1.7 + padding * 2))
            var move = CGAffineTransform(translationX: box.midX, y: box.midY)
            return path.copy(using: &move) ?? path
        }
    }

    /// 手描きの線に、文字と同じ飾りを付ける。外側の縁と影は、ほかのレイヤーと同じ処理で付ける。
    static func decorated(_ layer: StickerLayer, _ style: TextStyle, _ ink: Raster, shortSide: Double? = nil) throws -> Raster {
        guard let shape = ink.alphaMask.box else { return ink }
        let size = CGSize(width: ink.width, height: ink.height), shortSide = shortSide ?? min(size.width, size.height)
        let box = CGRect(x: shape.minX * size.width, y: shape.minY * size.height, width: shape.width * size.width, height: shape.height * size.height)
        // 立体や背景の大きさは、書いた文字の高さに合わせる。
        let points = min(box.height, shortSide * 0.3)
        var glyphs = try tinted(ink, from: style.color, to: style.endColor ?? style.color, placement: .identity, box: box)
        if let rim = style.rim, style.rimWidth > 0 { glyphs = try Silhouette.outlined(glyphs, OutlineSettings(isEnabled: true, color: rim, width: style.rimWidth * points / shortSide), shortSide: shortSide) }
        if style.depth > 0 { glyphs = try extruded(glyphs, color: style.depthColor, depth: style.depth * points) }
        guard let color = style.background else { return glyphs }
        let image = try glyphs.cgImage()
        return try Raster(size: size) { context in
            context.addPath(plate(style.plate, around: box, points: points))
            context.setFillColor(color.cgColor)
            context.fillPath()
            context.drawUpright(image, in: CGRect(origin: .zero, size: size))
        }
    }

    /// 文字の形のまま、上から下へのグラデーションで塗り直す。
    private static func tinted(_ raster: Raster, from start: RGBAColor, to end: RGBAColor, placement: CGAffineTransform, box: CGRect) throws -> Raster {
        let mask = try raster.alphaMask.cgImage(), bounds = CGRect(x: 0, y: 0, width: raster.width, height: raster.height)
        return try Raster(size: bounds.size) { context in
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
            context.clip(to: bounds, mask: mask)
            context.scaleBy(x: 1, y: -1)
            context.translateBy(x: 0, y: -bounds.height)
            context.concatenate(placement)
            context.addRect(box.insetBy(dx: -bounds.width, dy: -bounds.height))
            context.fillGradient(from: start, to: end, over: box)
        }
    }

    /// 右下に厚みを付けて、立体に見せる。
    private static func extruded(_ raster: Raster, color: RGBAColor, depth: CGFloat) throws -> Raster {
        let bounds = CGRect(x: 0, y: 0, width: raster.width, height: raster.height), front = try raster.cgImage(), mask = try raster.alphaMask.cgImage()
        let side = try Raster(size: bounds.size) { context in
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
            context.clip(to: bounds, mask: mask)
            context.setFillColor(color.cgColor)
            context.fill(bounds)
        }.cgImage()
        return try Raster(size: bounds.size) { context in
            for step in stride(from: depth, to: 0, by: -1) { context.drawUpright(side, in: bounds.offsetBy(dx: step * 0.7, dy: step * 0.7)) }
            context.drawUpright(front, in: bounds)
        }
    }
}

extension CGContext {
    /// `draw` で描いたものの後ろに影を付ける。左上原点の座標系で使う。
    func withShadow(_ shadow: ShadowSettings, shortSide: Double, draw: () -> Void) {
        saveGState()
        if shadow.isEnabled {
            let angle = shadow.angle * .pi / 180, distance = shadow.distance * shortSide
            // 影のずれは座標系の反転の影響を受けないため、上下を逆にして渡す。
            setShadow(offset: CGSize(width: cos(angle) * distance, height: -sin(angle) * distance), blur: shadow.blur * shortSide * 2,
                      color: shadow.color.withOpacity(shadow.opacity).cgColor)
        }
        draw()
        restoreGState()
    }
}
