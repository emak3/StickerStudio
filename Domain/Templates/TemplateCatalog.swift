import CoreGraphics
import Foundation

// MARK: 用意してあるテンプレート

private func color(_ hex: UInt32) -> RGBAColor { .hex(hex) }

private func text(_ value: String, size: Double, y: Double, x: Double = 0.5, color: RGBAColor, edge: RGBAColor?, rotation: Double = 0, font: String = "",
                  _ change: (inout TextStyle) -> Void = { _ in }) -> StickerLayer {
    var style = TextStyle(text: value, fontName: font, size: size, color: color, isBold: !TextRenderer.isBundled(font))
    change(&style)
    return StickerLayer(content: .text(style), position: CGPoint(x: x, y: y), rotation: rotation, outline: OutlineSettings(isEnabled: edge != nil, color: edge ?? .white, width: 0.022))
}

private func shape(_ kind: ShapeStyle.Kind, _ width: Double, _ height: Double, x: Double = 0.5, y: Double = 0.5, fill: RGBAColor?, rotation: Double = 0,
                   _ change: (inout ShapeStyle) -> Void = { _ in }) -> StickerLayer {
    var style = ShapeStyle(kind: kind, width: width, height: height, fill: fill)
    change(&style)
    return StickerLayer(content: .shape(style), position: CGPoint(x: x, y: y), rotation: rotation)
}

private func line(_ hex: UInt32, _ width: Double, _ points: [(Double, Double)]) -> DrawingStroke {
    DrawingStroke(color: color(hex), width: width, points: points.map { CGPoint(x: $0.0, y: $0.1) })
}

/// 絵の上か下に、ひとことを添えたもの。
private func phrase(_ id: String, _ value: String, _ category: TemplateCategory, _ art: SampleArt, _ backdrop: UInt32, font: String, size: Double, _ ink: UInt32, edge ring: UInt32?, top: Bool = false,
                    rotation: Double = 0, scale: Double = 0.78, motion: MotionPreset? = nil, _ change: @escaping (inout TextStyle) -> Void = { _ in }) -> StickerTemplate {
    StickerTemplate(id: id, name: value.replacing("\n", with: ""), category: category, art: art, backdrop: color(backdrop), scale: scale, shift: top ? 0.09 : -0.09, motion: motion) {
        $0.outline = edge(0xFFFFFF, 0.026)
        var words = text(value, size: size, y: 0.5, color: color(ink), edge: ring == nil ? nil : .white, rotation: rotation, font: font) {
            if let ring, ring != 0xFFFFFF { $0.rim = color(ring) }
            change(&$0)
        }
        words.settle(top: top)
        $0.layers.append(words)
    }
}

private enum Face {
    static let dela = "DelaGothicOne-Regular", mochi = "MochiyPopOne-Regular", potta = "PottaOne-Regular", hachi = "HachiMaruPop-Regular", magic = "YuseiMagic-Regular", rock = "RocknRollOne-Regular"
    static let reggae = "ReggaeOne-Regular", rampart = "RampartOne-Regular", dot = "DotGothic16-Regular", train = "TrainOne-Regular", stick = "Stick-Regular", yomogi = "Yomogi-Regular"
    static let cherry = "CherryBombOne-Regular", daruma = "DarumadropOne-Regular", bangers = "Bangers-Regular"
}

private func glow(_ hex: UInt32, _ blur: Double = 0.04) -> ShadowSettings { ShadowSettings(isEnabled: true, color: color(hex), opacity: 1, blur: blur, distance: 0) }

/// 中心から広がる線。角には届かない長さにする。
private func rays(_ hex: UInt32, count: Int, from inner: Double, width: Double) -> StickerLayer {
    StickerLayer(content: .drawing((0..<count).map { i in
        let angle = Double(i) / Double(count) * 2 * .pi, start = inner + (i.isMultiple(of: 2) ? 0 : 0.05)
        return line(hex, i.isMultiple(of: 3) ? width * 1.7 : width, [(0.5 + cos(angle) * start, 0.5 + sin(angle) * start), (0.5 + cos(angle) * 0.485, 0.5 + sin(angle) * 0.485)])
    }))
}

private func scatter(_ kind: ShapeStyle.Kind, _ hexes: [UInt32], _ places: [(Double, Double, Double)], points: Int = 5) -> [StickerLayer] {
    places.enumerated().map { i, place in shape(kind, place.2, place.2, x: place.0, y: place.1, fill: color(hexes[i % hexes.count]), rotation: Double(i * 37 % 60) - 30) { $0.pointCount = points } }
}

private let around: [(Double, Double, Double)] = [(0.12, 0.15, 0.13), (0.87, 0.13, 0.16), (0.92, 0.5, 0.1), (0.07, 0.52, 0.11), (0.85, 0.87, 0.13), (0.15, 0.88, 0.1)]

private func edge(_ hex: UInt32, _ width: Double) -> OutlineSettings { OutlineSettings(isEnabled: true, color: color(hex), width: width) }

extension StickerTemplate {
    /// 分類が偏って並ばないよう、組ごとに1つずつ取り出して並べる。
    static let all: [StickerTemplate] = {
        let groups = [StickerSet.poseTemplates, photos, basics, phrases, scenes, talk, moments] + listed
        return (0..<(groups.map(\.count).max() ?? 0)).flatMap { i in groups.compactMap { i < $0.count ? $0[i] : nil } }
    }()

    private static let basics: [StickerTemplate] = [
        // シンプル
        StickerTemplate(id: "classic", name: "ステッカー", category: .minimal, art: .flower, backdrop: color(0x2F6BFF)) {
            $0.outline = edge(0xFFFFFF, 0.036)
            $0.shadow = ShadowSettings(isEnabled: true, opacity: 0.3, blur: 0.018, distance: 0.012)
        },
        StickerTemplate(id: "thanks", name: "ありがとう", category: .greeting, art: .cat, backdrop: color(0xFF8FB8), scale: 0.8, shift: -0.09) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers.append(text("ありがとう", size: 0.165, y: 0.87, color: color(0xE5246B), edge: .white, rotation: -4, font: "system-rounded"))
        },
        StickerTemplate(id: "bold", name: "くっきり", category: .comic, art: .fish, backdrop: color(0xFFD40A)) {
            $0.outline = edge(0x101012, 0.03)
            $0.adjustments.contrast = 0.12
        },
        StickerTemplate(id: "ok", name: "OK!", category: .reaction, art: .mushroom, backdrop: color(0x14B87A), scale: 0.86, shift: 0.05) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers.append(text("OK!", size: 0.26, y: 0.17, x: 0.68, color: color(0x101012), edge: color(0xFFD40A), rotation: 8))
        },
        StickerTemplate(id: "bounce", name: "ぴょんぴょん", category: .animation, art: .cherry, backdrop: color(0xFFB3C7), motion: .bounce) { $0.outline = edge(0xFFFFFF, 0.03) },
        StickerTemplate(id: "bang", name: "ドーン！", category: .comic, art: .cat, backdrop: color(0x3E7BFA), scale: 0.72, shift: 0.06) {
            $0.outline = edge(0xFFFFFF, 0.02)
            $0.layers = [shape(.burst, 0.98, 0.98, fill: color(0xFFD40A)) { $0.pointCount = 10; $0.strokeColor = color(0x101012); $0.strokeWidth = 0.014 }, .subject,
                         text("ドーン！", size: 0.17, y: 0.15, color: color(0xE8262B), edge: .white, rotation: -8, font: "HiraginoSans-W7") { $0.depth = 0.12; $0.depthColor = color(0x101012) }]
        },
        StickerTemplate(id: "glow", name: "ひかり", category: .neon, art: .cherry, backdrop: color(0x14122B), scale: 0.88) {
            $0.outline = edge(0xFFFFFF, 0.01)
            $0.shadow = ShadowSettings(isEnabled: true, color: color(0xFF3DBE), opacity: 1, blur: 0.05, distance: 0)
        },
        StickerTemplate(id: "heart", name: "ハート", category: .kawaii, art: .cat, backdrop: color(0xFFF0F5), scale: 0.66, shift: -0.02) {
            $0.outline = edge(0xFFFFFF, 0.024)
            $0.layers.insert(shape(.heart, 0.96, 0.9, fill: color(0xFF8FB8)) { $0.endColor = color(0xFF5C94) }, at: 0)
        },
        StickerTemplate(id: "seal", name: "バッジ", category: .badge, art: .fish, backdrop: color(0xE9EDF2), scale: 0.58) {
            $0.layers = [shape(.badge, 0.98, 0.98, fill: color(0x1D3FBB)) { $0.pointCount = 12 }, shape(.circle, 0.8, 0.8, fill: .white), .subject]
        },
        StickerTemplate(id: "goodjob", name: "おつかれさま", category: .work, art: .cup, backdrop: color(0xF3E3CC), scale: 0.78, shift: -0.09) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers.append(text("おつかれさま", size: 0.12, y: 0.88, color: .white, edge: nil, font: "HiraMaruProN-W4") { $0.background = color(0x5B3A29) })
        },
        StickerTemplate(id: "pop", name: "ぷっくり文字", category: .pop, art: "happy", backdrop: color(0x7C5CFF), scale: 0.76, shift: -0.1) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers.append(text("やったー", size: 0.18, y: 0.82, color: color(0xFFE45C), edge: .white, rotation: -3, font: "system-rounded") {
                $0.endColor = color(0xFF8A1F); $0.depth = 0.16; $0.depthColor = color(0xB3261E); $0.warp = .arch; $0.warpAmount = 0.22
            })
        },
        StickerTemplate(id: "retro", name: "レトロ", category: .retro, art: .mushroom, backdrop: color(0xC9552C)) {
            $0.filter = FilterSettings(kind: .sepia, intensity: 0.55)
            $0.adjustments.contrast = -0.08
            $0.outline = edge(0xFBEFD5, 0.04)
        },
        StickerTemplate(id: "scribble", name: "らくがき", category: .doodle, art: .flower, backdrop: color(0xFDF7E8), scale: 0.74) {
            $0.outline = edge(0xFFFFFF, 0.018)
            $0.layers.append(StickerLayer(content: .drawing([
                line(0x2F6BFF, 0.014, [(0.08, 0.2), (0.14, 0.1), (0.2, 0.2), (0.26, 0.1), (0.32, 0.2)]),
                line(0xFF5A36, 0.014, [(0.8, 0.06), (0.84, 0.16), (0.95, 0.17), (0.86, 0.23), (0.89, 0.34), (0.8, 0.27), (0.71, 0.34), (0.74, 0.23), (0.65, 0.17), (0.76, 0.16), (0.8, 0.06)]),
                line(0x14B87A, 0.014, [(0.06, 0.92), (0.2, 0.89), (0.34, 0.94), (0.5, 0.9), (0.66, 0.95), (0.8, 0.9), (0.94, 0.93)]),
            ])))
        },
        StickerTemplate(id: "sorry", name: "ごめんね", category: .reaction, art: "tearful", backdrop: color(0x8CCBFF), scale: 0.8, shift: 0.09) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers.append(text("ごめんね", size: 0.17, y: 0.13, color: color(0x1747C9), edge: .white, font: "system-rounded"))
        },
        StickerTemplate(id: "sign", name: "ネオン看板", category: .neon, art: .cat, backdrop: color(0x0D0B1E), scale: 0.78, shift: -0.08) {
            $0.filter = FilterSettings(kind: .neon)
            $0.shadow = ShadowSettings(isEnabled: true, color: color(0x29E7FF), opacity: 0.9, blur: 0.04, distance: 0)
            var sign = text("NICE", size: 0.18, y: 0.84, color: .white, edge: color(0xFF3DBE), font: "Futura-Medium")
            sign.outline.width = 0.008
            sign.shadow = ShadowSettings(isEnabled: true, color: color(0xFF3DBE), opacity: 1, blur: 0.035, distance: 0)
            $0.layers.append(sign)
        },
        StickerTemplate(id: "photo", name: "写真のまま", category: .minimal, art: .cat, backdrop: color(0x6B5BD6), cutsOutSubject: false) {
            $0.outline = edge(0xFFFFFF, 0.04)
            $0.shadow = ShadowSettings(isEnabled: true, opacity: 0.35, blur: 0.02, distance: 0.012)
        },
        StickerTemplate(id: "beat", name: "どきどき", category: .animation, art: .flower, backdrop: color(0xFF6B6B), motion: .pulse) { $0.outline = edge(0xFFFFFF, 0.034) },
        StickerTemplate(id: "bubble", name: "ふきだし", category: .comic, art: .fish, backdrop: color(0x9BE3C5), scale: 0.72, shift: 0.14) {
            $0.outline = edge(0xFFFFFF, 0.024)
            $0.layers.append(text("えっ？", size: 0.17, y: 0.19, x: 0.6, color: color(0x101012), edge: nil, font: "system-rounded") { $0.background = .white; $0.plate = .bubble })
        },
        StickerTemplate(id: "film", name: "フィルム写真", category: .retro, art: .cup, backdrop: color(0x8C7B62), cutsOutSubject: false) {
            $0.filter = FilterSettings(kind: .vintage)
            $0.outline = edge(0xFFFDF6, 0.045)
        },
        StickerTemplate(id: "winner", name: "一等賞", category: .badge, art: .cat, backdrop: color(0x2B2D42), scale: 0.56, shift: -0.04) {
            $0.layers = [shape(.badge, 0.94, 0.94, y: 0.485, fill: color(0xFFD65C)) { $0.endColor = color(0xF2A516); $0.pointCount = 10 }, shape(.circle, 0.75, 0.75, y: 0.485, fill: color(0xFFF6DC)), .subject,
                         text("No.1", size: 0.15, y: 0.85, color: .white, edge: nil, font: "Futura-Medium") { $0.background = color(0xD7263D) }]
        },
        StickerTemplate(id: "snow", name: "冬", category: .seasonal, art: .cup, backdrop: color(0x3C6E9F), scale: 0.82) {
            $0.outline = edge(0xFFFFFF, 0.03)
            $0.adjustments.temperature = -0.15
            $0.layers += [(0.12, 0.14, 0.1), (0.86, 0.12, 0.13), (0.92, 0.55, 0.08), (0.07, 0.6, 0.09), (0.76, 0.9, 0.1), (0.2, 0.9, 0.07)].map { x, y, size in
                shape(.star, size, size, x: x, y: y, fill: .white) { $0.pointCount = 6; $0.cornerRadius = 0 }
            }
        },
        StickerTemplate(id: "sakura", name: "春", category: .seasonal, art: .flower, backdrop: color(0xFCE4EC), scale: 0.78, shift: -0.08) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers.append(text("おめでとう", size: 0.15, y: 0.84, color: color(0xE75A8D), edge: .white, font: "system-rounded") { $0.curve = -0.28 })
        },
        StickerTemplate(id: "float", name: "ふわふわ", category: .animation, art: .fish, backdrop: color(0xAEE2FF), motion: .float) { $0.outline = edge(0xFFFFFF, 0.034) },
        StickerTemplate(id: "dots", name: "ドット絵", category: .retro, art: .cherry, backdrop: color(0x1F2937)) { $0.filter = FilterSettings(kind: .pixelate); $0.outline = edge(0xFFFFFF, 0.02) },
        StickerTemplate(id: "fluffy", name: "もくもく", category: .kawaii, art: .cherry, backdrop: color(0xCDE7FF), scale: 0.74, shift: -0.12) {
            $0.outline = edge(0xFFFFFF, 0.024)
            $0.layers.append(text("だいすき", size: 0.13, y: 0.83, color: color(0xE5246B), edge: nil, font: "HiraMaruProN-W4") { $0.background = .white; $0.plate = .cloud })
        },
        StickerTemplate(id: "wow", name: "びっくり", category: .reaction, art: "shocked", backdrop: color(0xFF9F43), scale: 0.82, shift: 0.07, motion: .shake) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers.append(text("！？", size: 0.24, y: 0.15, x: 0.75, color: color(0xE8262B), edge: .white, rotation: 10))
        },
        StickerTemplate(id: "frame", name: "手描きの枠", category: .doodle, art: .cup, backdrop: color(0xFFDDA8), cutsOutSubject: false, scale: 0.86) {
            $0.layers.append(StickerLayer(content: .drawing([
                line(0x101012, 0.016, [(0.05, 0.07), (0.3, 0.04), (0.6, 0.07), (0.95, 0.05), (0.93, 0.35), (0.96, 0.65), (0.94, 0.95), (0.62, 0.93), (0.3, 0.96), (0.05, 0.94), (0.07, 0.6), (0.04, 0.3), (0.05, 0.07)]),
            ])))
        },
        StickerTemplate(id: "chrome", name: "立体ハート", category: .pop, art: .fish, backdrop: color(0x5AD1C4), scale: 0.7, shift: 0.08) {
            $0.outline = edge(0xFFFFFF, 0.024)
            $0.layers.append(text("LOVE", size: 0.24, y: 0.16, color: color(0xFF9CC2), edge: .white, font: "Futura-Bold") { $0.endColor = color(0xE5246B); $0.depth = 0.14; $0.depthColor = color(0x8A1245); $0.letterSpacing = 0.04 })
        },
    ]

    // MARK: 写真

    /// 自分の写真を主役にしたもの。見本には、言葉に合うポーズの1人を使う。
    private static func shot(_ id: String, _ name: String, _ pose: StickerPose, _ backdrop: UInt32, scale: Double = 0.8, shift: Double = 0, _ build: (inout Look) -> Void) -> StickerTemplate {
        StickerTemplate(id: "shot-\(id)", name: name, category: .photo, art: .model(pose), backdrop: color(backdrop), scale: scale, shift: shift) {
            $0.outline = edge(0xFFFFFF, 0.024)
            build(&$0)
        }
    }

    /// 位置を決めて置く、気持ちに合わせた文字。
    private static func words(_ value: String, _ mood: Lettering, limit: Double = 0.25, room: Double = 0.86, x: Double = 0.5, y: Double? = nil, top: Bool = false, rotation: Double = 0, ink: UInt32? = nil, _ change: (inout TextStyle) -> Void = { _ in }) -> StickerLayer {
        var layer = mood.layer(value, limit: limit, room: room, ink: ink, rotation: rotation, change)
        if let y { layer.position = CGPoint(x: x, y: y) } else { layer.settle(top: top) }
        return layer
    }

    private static func art(_ id: SampleArt, _ size: Double = 1, x: Double = 0.5, y: Double = 0.5, rotation: Double = 0) -> StickerLayer {
        StickerLayer(content: .art(id), position: CGPoint(x: x, y: y), scale: size, rotation: rotation, outline: edge(0xFFFFFF, 0.012))
    }

    /// 主役の頭の上に、大きな言葉を置く。言葉の下の端だけが、頭の後ろに隠れる。
    private static func headline(_ id: String, _ value: String, _ mood: Lettering, _ pose: StickerPose, _ backdrop: UInt32, _ extra: [StickerLayer] = []) -> StickerTemplate {
        shot(id, value, pose, backdrop, scale: 0.68, shift: 0.15) { $0.layers = extra + [words(value, mood, limit: 0.32, room: 0.76, y: 0.21, rotation: -4), .subject] }
    }

    private static let photos: [StickerTemplate] = [
        shot("heart", "だいすき", .love, 0xFFE0EA, scale: 0.72, shift: -0.05) {
            $0.layers = [shape(.heart, 0.96, 0.9, y: 0.46, fill: color(0xFF9DBF)) { $0.endColor = color(0xFF5C94) }, .subject, words("だいすき", .love)]
        },
        headline("saikou", "最高", .gold, .good, 0xFFD9A8, [rays(0xFF9A1F, count: 44, from: 0.3, width: 0.008)]),
        shot("news", "速報", .surprise, 0xCFE3FF, scale: 0.84, shift: -0.09) {
            $0.layers += [shape(.rectangle, 0.96, 0.2, y: 0.84, fill: color(0xD7263D)) { $0.cornerRadius = 0.12 }, shape(.rectangle, 0.25, 0.14, x: 0.17, y: 0.84, fill: color(0xFFE14D)) { $0.cornerRadius = 0.12 },
                          text("速報", size: 0.1, y: 0.84, x: 0.17, color: color(0xB3142B), edge: nil, font: Face.dela), text("推しが尊い", size: 0.118, y: 0.84, x: 0.635, color: .white, edge: nil, font: Face.dela)]
        },
        shot("cover", "表紙", .cool, 0xF6C7B0, scale: 0.8, shift: 0.1) {
            $0.layers = [shape(.rectangle, 0.86, 0.96, fill: color(0xFFF7EE)) { $0.cornerRadius = 0.03 }, shape(.rectangle, 0.8, 0.9, fill: color(0xFF7A5C)) { $0.cornerRadius = 0.02 },
                         text("STAR", size: 0.31, y: 0.175, color: .white, edge: nil, font: Face.bangers) { $0.letterSpacing = 0.04 }, .subject,
                         text("今月の顔", size: 0.13, y: 0.86, color: color(0xFFE14D), edge: color(0x7A1F0A), font: Face.dela)]
        },
        shot("board", "プラカード", .hi, 0xD7F2E3, scale: 0.76, shift: -0.12) { $0.layers += [art("bb-board", 0.68, y: 0.67), text("かまって", size: 0.125, y: 0.595, color: color(0x2B2A33), edge: nil, rotation: 0, font: Face.magic)] },
        shot("omg", "えっ！？", .shock, 0xD9DEFF, scale: 0.76, shift: 0.12) { $0.layers = [.subject, words("えっ！？", .shock, limit: 0.22, top: true, rotation: -4)] },
        headline("yusho", "優勝", .gold, .yay, 0xFFE6A8, [shape(.burst, 0.98, 0.98, fill: color(0xFFF3C4)) { $0.pointCount = 16 }]),
        shot("ssr", "SSR", .proud, 0x4A3B8F, scale: 0.72, shift: -0.02) {
            $0.layers = [shape(.rectangle, 0.76, 0.98, fill: color(0xFFF0A8)) { $0.endColor = color(0xE89A1C); $0.cornerRadius = 0.08 }, shape(.rectangle, 0.68, 0.9, fill: color(0xB9A4FF)) { $0.endColor = color(0xFF9DD0); $0.cornerRadius = 0.06 },
                         rays(0xFFFFFF, count: 36, from: 0.4, width: 0.004), .subject, words("SSR", .gold, limit: 0.2, x: 0.34, y: 0.14, rotation: -6)]
                + (0..<5).map { shape(.star, 0.12, 0.12, x: 0.26 + Double($0) * 0.12, y: 0.88, fill: color(0xFFE14D)) { $0.strokeColor = color(0x8A4B00); $0.strokeWidth = 0.008 } }
        },
        shot("thanks", "ありがとう", .thanks, 0xFFDDE8, scale: 0.78, shift: -0.05) { $0.layers = [art("fx-flowers"), .subject, words("ありがとう", .sweet)] },
        shot("okay", "OK！", .ok, 0xBFEBD3, scale: 0.78, shift: -0.06) { $0.layers = [shape(.circle, 0.88, 0.88, y: 0.45, fill: color(0x5CCB95)), .subject, words("OK！", .fresh, limit: 0.3)] },
        shot("no", "だめ！", .no, 0xFFD3CB, scale: 0.78, shift: -0.06) {
            $0.layers = [shape(.cross, 0.96, 0.96, y: 0.46, fill: color(0xF0503C), rotation: 45), .subject, words("だめ！", .angry, limit: 0.28)]
        },
        shot("seikai", "正解！", .good, 0xFFE3E0, scale: 0.76, shift: -0.06) {
            $0.layers = [shape(.circle, 0.8, 0.8, y: 0.47, fill: .white) { $0.strokeColor = color(0xE8303C); $0.strokeWidth = 0.07 }, .subject, words("正解！", .strong, limit: 0.25)]
        },
        shot("polaroid", "思い出の1枚", .hearteyes, 0xD9C8B4, scale: 0.72, shift: -0.07) {
            $0.layers = [shape(.rectangle, 0.84, 0.96, fill: color(0xFFFEFA)) { $0.cornerRadius = 0.02 }, shape(.rectangle, 0.74, 0.7, y: 0.42, fill: color(0xAEE0F5)) { $0.endColor = color(0xFFE3C4) }, .subject,
                         text("さいこうの日", size: 0.115, y: 0.88, color: color(0x3B3A44), edge: nil, rotation: -2, font: Face.magic)]
        },
        headline("tensai", "天才", .joy, .proud, 0xE3D6FF, [art("fx-sparks", 0.84, y: 0.56)]),
        shot("bubble", "おなかすいた", .hungry, 0xE8E3FF, scale: 0.74, shift: 0.14) { $0.layers += [art("bb-cloud", 0.66, x: 0.52, y: 0.27), text("おなか\nすいた", size: 0.1, y: 0.235, x: 0.51, color: color(0x3B3A6B), edge: nil, font: Face.mochi) { $0.lineSpacing = -0.1 }] },
        shot("morning", "おはよう", .morning, 0xFFF0B8, scale: 0.76, shift: -0.04) { $0.layers = [shape(.circle, 0.8, 0.8, y: 0.45, fill: color(0xFFD23C)) { $0.endColor = color(0xFFA24D) }, rays(0xFFB52E, count: 30, from: 0.43, width: 0.013), .subject, words("おはよう", .joy)] },
        shot("night", "おやすみ", .sleepy, 0x3A4384, scale: 0.72, shift: -0.05) {
            $0.layers = [shape(.circle, 0.9, 0.9, y: 0.46, fill: color(0x27306B)), shape(.moon, 0.24, 0.24, x: 0.22, y: 0.2, fill: color(0xFFE28A))] + scatter(.star, [0xFFF6CF], [(0.72, 0.12, 0.06), (0.86, 0.34, 0.05), (0.14, 0.5, 0.05)]) + [.subject, words("おやすみ", .sleepy)]
        },
        shot("go", "いま行く！", .run, 0xCFE8FF, scale: 0.8, shift: -0.06) { $0.layers = [art("fx-dash"), .subject, words("いま行く！", .sad, room: 0.82, rotation: -4) { $0.isItalic = true }] },
        shot("party", "おめでとう", .party, 0xFFE8C4, scale: 0.8, shift: -0.05) { $0.layers = [art("fx-party", 0.94), .subject, art("bb-ribbon", 0.94, y: 0.79), text("おめでとう", size: 0.118, y: 0.745, color: .white, edge: nil, font: Face.mochi)] },
        headline("kansha", "感謝", .strong, .please, 0xFFDCD2, [shape(.circle, 0.94, 0.94, fill: color(0xFFB59E))]),
        shot("angry", "おこだよ", .angry, 0xFFC8BD, scale: 0.76, shift: -0.05) { $0.layers = [shape(.burst, 0.94, 0.94, y: 0.49, fill: color(0xFF6B4A)) { $0.pointCount = 11 }, art("fx-anger", 0.9, y: 0.45), .subject, words("おこだよ", .angry)] },
        shot("pien", "ぴえん", .cry, 0xD3E6FF, scale: 0.78, shift: -0.05) { $0.layers = [art("fx-gloom"), .subject, words("ぴえん", .sad, limit: 0.28)] },
        shot("warai", "草", .laugh, 0xDFF5C8, scale: 0.8, shift: 0.04) {
            $0.layers = zip([(0.16, 0.17, -14.0), (0.84, 0.17, 12.0), (0.13, 0.5, 8.0), (0.87, 0.48, -8.0)], [0.17, 0.19, 0.14, 0.15]).map { words("草", .fresh, limit: $1, x: $0.0, y: $0.1, rotation: $0.2) } + [.subject, words("草", .fresh, limit: 0.3)]
        },
        shot("wanwan", "どゆこと？", .question, 0xF1E3CF, scale: 0.78, shift: -0.05) { $0.layers = [art("fx-ask"), .subject, words("どゆこと？", .think, ink: 0x6B3F24)] },
        shot("honki", "本気", .cheer, 0x2B3350, scale: 0.72, shift: -0.05) { $0.layers = [art("mk-fire", 0.98, y: 0.48), .subject, words("本気", .angry, limit: 0.27)] },
        shot("kanpai", "かんぱーい！", .cheers, 0xFFE9A8, scale: 0.78, shift: -0.05) { $0.layers = [shape(.badge, 0.9, 0.9, y: 0.48, fill: color(0xFFC83C)) { $0.pointCount = 18 }, .subject, words("かんぱーい！", .strong)] },
        shot("umai", "うまっ！", .eat, 0xFFDDB8, scale: 0.78, shift: -0.05) { $0.layers = [shape(.circle, 0.9, 0.9, y: 0.46, fill: color(0xFF9F45)), shape(.circle, 0.76, 0.76, y: 0.46, fill: color(0xFFF6E6)), .subject, words("うまっ！", .joy, limit: 0.28)] },
        shot("mu", "無", .sad, 0xD5D7DD, scale: 0.84, shift: -0.05) {
            $0.filter = FilterSettings(kind: .mono)
            $0.layers.append(words("無", .calm, limit: 0.34, ink: 0x2B2D36))
        },
        shot("caption", "※個人の感想です", .think, 0xDDEBE2, scale: 0.9, shift: -0.03) { $0.layers.append(text("※個人の感想です", size: 0.105, y: 0.9, color: .white, edge: color(0x101012), font: Face.rock)) },
        shot("genius", "ひらめいた！", .point, 0xFFF3C0, scale: 0.8, shift: -0.05) { $0.layers = [art("mk-notice", 0.42, x: 0.17, y: 0.2, rotation: -30), .subject, words("ひらめいた！", .strong)] },
        shot("oshi", "推し", .hearteyes, 0xFFD3E3, scale: 0.7, shift: -0.05) {
            $0.layers = [shape(.rectangle, 0.09, 0.26, y: 0.86, fill: color(0xF4F1EA)) { $0.cornerRadius = 0.6 }, shape(.circle, 0.94, 0.8, y: 0.43, fill: color(0x17171C)) { $0.strokeColor = color(0xFF6FA5); $0.strokeWidth = 0.02 }, .subject,
                         words("推", .love, limit: 0.22, x: 0.18, y: 0.64, rotation: -6), words("し", .love, limit: 0.22, x: 0.82, y: 0.64, rotation: 6)]
        },
        shot("prize", "えらいで賞", .clap, 0xF3E3CC, scale: 0.7, shift: 0.1) {
            $0.layers = [shape(.rectangle, 0.94, 0.94, fill: color(0xFFFBEA)) { $0.cornerRadius = 0.04; $0.strokeColor = color(0xD9A32B); $0.strokeWidth = 0.028 },
                         text("えらいで賞", size: 0.15, y: 0.17, color: color(0x8A5A00), edge: nil, font: Face.potta), .subject]
        },
        shot("birthday", "お誕生日おめでとう", .gift, 0xE3DAFF, scale: 0.68, shift: 0.14) {
            $0.layers = [art("fx-party", 0.94, y: 0.58), .subject, words("Happy\nBirthday", .sweet, limit: 0.17, top: true) { $0.lineSpacing = -0.15 }]
        },
        shot("samui", "さむっ", .cold, 0xD6ECFA, scale: 0.8, shift: -0.05) { $0.adjustments.temperature = -0.25; $0.layers = [art("fx-snow"), .subject, words("さむっ", .sad, limit: 0.28)] },
        shot("hot", "とける〜", .hot, 0xFFD9B8, scale: 0.8, shift: -0.05) { $0.adjustments.temperature = 0.18; $0.layers = [art("fx-sweat"), .subject, words("とける〜", .angry)] },
        shot("notes", "ルンルン", .dance, 0xFFE1D0, scale: 0.8, shift: -0.05) { $0.layers = [art("fx-notes"), .subject, words("ルンルン", .joy)] },
        shot("work", "お仕事中", .work, 0xD5E0EE, scale: 0.62, shift: 0.03) {
            $0.layers = [shape(.rectangle, 0.78, 0.96, fill: .white) { $0.cornerRadius = 0.07; $0.strokeColor = color(0x2F62C9); $0.strokeWidth = 0.016 }, shape(.rectangle, 0.78, 0.17, y: 0.105, fill: color(0x2F62C9)) { $0.cornerRadius = 0.2 },
                         text("STAFF", size: 0.12, y: 0.11, color: .white, edge: nil, font: Face.bangers) { $0.letterSpacing = 0.12 }, .subject, text("お仕事中", size: 0.13, y: 0.87, color: color(0x27406B), edge: nil, font: Face.rock)]
        },
        shot("kyun", "キュン", .hearteyes, 0xFFD9E6, scale: 0.8, shift: -0.05) { $0.layers = [art("fx-hearts"), .subject, words("キュン", .love, limit: 0.3)] },
        shot("don", "ドンッ", .point, 0xE8EAF2, scale: 0.7, shift: 0.14) { $0.layers = [rays(0x22242E, count: 60, from: 0.34, width: 0.008), words("ドンッ", .angry, limit: 0.3, room: 0.8, y: 0.19, rotation: -5), .subject] },
        shot("call", "電話して！", .phone, 0xD3F0E2, scale: 0.78, shift: 0.09) { $0.layers.append(words("電話して！", .fresh, top: true, rotation: -3)) },
        shot("chira", "ちらっ", .peek, 0xE4E0F5, scale: 0.88, shift: 0.05) { $0.layers.append(words("ちらっ", .think, limit: 0.24, top: true, ink: 0x4B4A8F)) },
        shot("neon", "いい夜", .dance, 0x14122B, scale: 0.7, shift: -0.06) {
            $0.outline = edge(0xFF4FC4, 0.012)
            $0.shadow = glow(0xFF4FC4)
            var sign = text("いい夜", size: 0.23, y: 0.8, color: .white, edge: color(0x29B7FF), font: Face.train)
            sign.outline.width = 0.008
            sign.shadow = glow(0x29B7FF, 0.035)
            $0.layers.append(sign)
        },
    ]

    private static let phrases: [StickerTemplate] = [
        phrase("roger", "りょうかい", .reaction, .bear, 0xFFC857, font: Face.mochi, size: 0.17, 0x7A3E1D, edge: 0xFFFFFF, rotation: -4, motion: .nod),
        phrase("morning", "おはよう", .greeting, .sun, 0x8FD3FF, font: Face.potta, size: 0.2, 0xFF7A1A, edge: 0xFFFFFF),
        phrase("iine", "いいね！", .reaction, "thumbsup", 0xFFE45C, font: Face.rock, size: 0.2, 0xFFFFFF, edge: 0x14A37A, top: true, rotation: -5),
        phrase("night", "おやすみ", .greeting, .ghost, 0x232B5C, font: Face.hachi, size: 0.18, 0xFFE9A8, edge: 0x3A4696, motion: .float) { $0.isBold = true },
        phrase("majide", "マジで？", .reaction, "shocked", 0x7C5CFF, font: Face.dela, size: 0.2, 0xFFD40A, edge: 0x101012, top: true, rotation: 5, motion: .jitter),
        phrase("muri", "むり", .reaction, "dizzy", 0x5B5F97, font: Face.daruma, size: 0.3, 0xFFFFFF, edge: 0x2B2440, motion: .swing),
        phrase("fight", "ファイト！", .typography, "muscle", 0xFF5A36, font: Face.reggae, size: 0.18, 0xFFE14D, edge: 0x5A0D0D, rotation: -5, motion: .hop) { $0.warp = .rise; $0.warpAmount = 0.25 },
        phrase("hungry", "おなかすいた", .food, .onigiri, 0x9BD770, font: Face.yomogi, size: 0.145, 0x23352C, edge: 0xFFFFFF) { $0.isBold = true },
        phrase("sasuga", "さすが！", .reaction, "starstruck", 0xE5246B, font: Face.potta, size: 0.21, 0xFFE45C, edge: 0x7A0E38, top: true, rotation: -6),
        phrase("naruhodo", "なるほど", .reaction, "idea", 0xD9F0E3, font: Face.magic, size: 0.2, 0x1F2A44, edge: 0xFFFFFF, motion: .nod),
        phrase("yoroshiku", "よろしく", .greeting, .rabbit, 0xFFB3C7, font: Face.cherry, size: 0.21, 0xFF5C94, edge: 0xFFFFFF, rotation: -3) { $0.warp = .arch; $0.warpAmount = 0.25 },
        phrase("kusa", "草", .reaction, "lol", 0xEAF7D3, font: Face.dela, size: 0.3, 0x2E9E44, edge: 0xFFFFFF, scale: 0.72, motion: .shake),
        phrase("tadaima", "ただいま", .greeting, .bear, 0xA8DADC, font: Face.stick, size: 0.2, 0x1D3557, edge: 0xFFFFFF) { $0.isBold = true },
        phrase("matte", "ちょっと待って", .reaction, .chick, 0x3E7BFA, font: Face.rock, size: 0.112, 0x101012, edge: nil, top: true) { $0.background = .white; $0.plate = .bubble },
        phrase("yabai", "やばい", .reaction, "scared", 0x1B1B2F, font: Face.reggae, size: 0.28, 0xFF3B3B, edge: 0xFFFFFF, rotation: -6, scale: 0.72, motion: .jitter),
        phrase("otsu", "おつ〜", .typography, .cup, 0xFFDDA8, font: Face.hachi, size: 0.24, 0xB3541E, edge: 0xFFFFFF, scale: 0.74) { $0.isBold = true; $0.warp = .wave; $0.warpAmount = 0.3 },
        phrase("wakaru", "わかる", .reaction, "owl", 0x2EC4B6, font: Face.mochi, size: 0.24, 0xFFFFFF, edge: 0x0B5F58, motion: .nod),
        phrase("ittekimasu", "いってきます", .greeting, .chick, 0xC7E8FF, font: Face.mochi, size: 0.145, 0x2F6BFF, edge: 0xFFFFFF, motion: .walk),
        phrase("love", "すき", .kawaii, .rabbit, 0xFFE3EC, font: Face.cherry, size: 0.3, 0xFF3D7F, edge: 0xFFFFFF, scale: 0.72, motion: .beat),
        phrase("nemui", "ねむい", .reaction, .bear, 0x4A5899, font: Face.daruma, size: 0.25, 0xD7E3FF, edge: 0x26305E, motion: .swing),
    ]

    private static let scenes: [StickerTemplate] = [
        StickerTemplate(id: "focus", name: "集中線", category: .comic, art: .rabbit, backdrop: color(0xFFD40A), scale: 0.68) {
            $0.outline = edge(0xFFFFFF, 0.024)
            $0.layers.insert(rays(0x101012, count: 60, from: 0.35, width: 0.01), at: 0)
        },
        StickerTemplate(id: "dreamy", name: "ゆめかわ", category: .kawaii, art: .rabbit, backdrop: color(0xE8DBFF), scale: 0.8) {
            $0.filter = FilterSettings(kind: .pastel)
            $0.outline = edge(0xFFFFFF, 0.03)
            $0.layers += scatter(.heart, [0xFF9CC2, 0xB9A2FF, 0x9BDCFF], around)
        },
        StickerTemplate(id: "arcade", name: "GAME OVER", category: .retro, art: .ghost, backdrop: color(0x101533), scale: 0.66, shift: -0.09, motion: .float) {
            $0.filter = FilterSettings(kind: .pixelate)
            $0.layers.append(text("GAME OVER", size: 0.15, y: 0.81, color: color(0x5CFF8F), edge: nil, font: Face.dot) { $0.isBold = true; $0.background = color(0x0A0D22) })
        },
        StickerTemplate(id: "cyber", name: "サイバー", category: .neon, art: .cat, backdrop: color(0x0D0B1E)) {
            $0.filter = FilterSettings(kind: .glitch)
            $0.outline = edge(0x29E7FF, 0.01)
            $0.shadow = glow(0xFF3DBE)
        },
        StickerTemplate(id: "halloween", name: "ハロウィン", category: .seasonal, art: .ghost, backdrop: color(0xF27A1B), scale: 0.72, shift: -0.08) {
            $0.outline = edge(0x2B1240, 0.026)
            $0.layers.insert(shape(.moon, 0.8, 0.8, y: 0.42, fill: color(0xFFD65C)) { $0.endColor = color(0xFFB31A) }, at: 0)
            $0.layers.append(text("Trick or Treat", size: 0.15, y: 0.88, color: color(0xFFFFFF), edge: color(0x2B1240), font: Face.bangers))
        },
        StickerTemplate(id: "pass", name: "合格", category: .badge, art: .chick, backdrop: color(0xFDF3DF), scale: 0.72, shift: -0.05) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers += [shape(.circle, 0.42, 0.42, x: 0.77, y: 0.77, fill: .white, rotation: -12) { $0.strokeColor = color(0xD7263D); $0.strokeWidth = 0.018 },
                          text("合格", size: 0.14, y: 0.77, x: 0.77, color: color(0xD7263D), edge: nil, rotation: -12, font: Face.dela)]
        },
        StickerTemplate(id: "roll", name: "ころころ", category: .animation, art: .onigiri, backdrop: color(0xBFE8B0), motion: .roll) { $0.outline = edge(0x23352C, 0.016) },
        StickerTemplate(id: "blackboard", name: "黒板", category: .doodle, art: .bear, backdrop: color(0xCDB08A), scale: 0.62, shift: -0.06) {
            $0.outline = edge(0xFFFFFF, 0.02)
            $0.layers.insert(shape(.rectangle, 0.94, 0.86, fill: color(0x2F5D50)) { $0.strokeColor = color(0x8A5A36); $0.strokeWidth = 0.03; $0.cornerRadius = 0.08 }, at: 0)
            $0.layers.append(text("本日のおすすめ", size: 0.1, y: 0.83, color: color(0xFFF6DC), edge: nil, font: Face.magic))
        },
        StickerTemplate(id: "manga", name: "ガーン", category: .comic, art: "shocked", backdrop: color(0xE8432E), scale: 0.8, shift: 0.07) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers.append(text("ガーン", size: 0.23, y: 0.14, color: .white, edge: color(0x101012), rotation: -6, font: Face.reggae))
        },
        StickerTemplate(id: "birthday", name: "誕生日", category: .seasonal, art: .cake, backdrop: color(0xFFD9E6), scale: 0.74, shift: 0.09) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers += scatter(.circle, [0xFF5C94, 0x2FB4FF, 0xFFC928, 0x14B87A], [(0.07, 0.42, 0.05), (0.93, 0.4, 0.06), (0.1, 0.62, 0.04), (0.92, 0.64, 0.045), (0.06, 0.84, 0.055), (0.94, 0.86, 0.05)])
            $0.layers.append(text("Happy Birthday", size: 0.165, y: 0.14, color: color(0xFF5C94), edge: .white, font: Face.bangers) { $0.endColor = color(0x7C6BFF); $0.warp = .arch; $0.warpAmount = 0.3 })
        },
        StickerTemplate(id: "aurora", name: "虹色", category: .pop, art: .ghost, backdrop: color(0x1F2937)) {
            $0.filter = FilterSettings(kind: .aurora)
            $0.outline = edge(0xFFFFFF, 0.036)
        },
        StickerTemplate(id: "crown", name: "王さま", category: .badge, art: .frog, backdrop: color(0x7A1F5C), scale: 0.78, shift: 0.1) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers.append(shape(.crown, 0.34, 0.24, y: 0.19, fill: color(0xFFD65C)) { $0.endColor = color(0xF2A516); $0.strokeColor = color(0x8A5A00); $0.strokeWidth = 0.01 })
        },
        StickerTemplate(id: "summer", name: "夏", category: .seasonal, art: .sun, backdrop: color(0x2FB4FF), scale: 0.78, shift: -0.09) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers.append(text("夏だ！", size: 0.2, y: 0.83, color: .white, edge: color(0x0B5FB3), rotation: -5, font: Face.rock) { $0.endColor = color(0xAEE8FF) })
        },
        StickerTemplate(id: "dance", name: "ダンス", category: .animation, art: .frog, backdrop: color(0xFF5C94), motion: .dance) {
            $0.outline = edge(0xFFFFFF, 0.03)
            $0.layers += scatter(.star, [0xFFE45C, 0xFFFFFF], [(0.12, 0.14, 0.12), (0.88, 0.16, 0.14), (0.9, 0.86, 0.1), (0.1, 0.84, 0.11)])
        },
        StickerTemplate(id: "duo", name: "2色刷り", category: .retro, art: .flower, backdrop: color(0xFFE9D6), cutsOutSubject: false) {
            $0.filter = FilterSettings(kind: .duotone)
            $0.outline = edge(0xFFFDF6, 0.03)
        },
        StickerTemplate(id: "angry", name: "ぷんぷん", category: .reaction, art: "angry", backdrop: color(0xFFB199), scale: 0.78, shift: 0.09, motion: .shake) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers.append(text("ぷんぷん", size: 0.2, y: 0.14, color: color(0xE5232E), edge: .white, rotation: -4, font: Face.potta))
        },
        StickerTemplate(id: "xmas", name: "クリスマス", category: .seasonal, art: .bear, backdrop: color(0x1F6B45), scale: 0.74, shift: -0.07) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers += scatter(.star, [0xFFFFFF, 0xFFD65C], Array(around.prefix(4)), points: 6)
            $0.layers.append(text("Merry Xmas", size: 0.18, y: 0.87, color: color(0xFFFFFF), edge: color(0xC21F32), rotation: -3, font: Face.bangers) { $0.letterSpacing = 0.03 })
        },
        StickerTemplate(id: "live", name: "LIVE", category: .neon, art: .chick, backdrop: color(0x14122B), scale: 0.72, shift: 0.09, motion: .beat) {
            $0.outline = edge(0x29E7FF, 0.01)
            $0.shadow = glow(0x29E7FF)
            var sign = text("LIVE", size: 0.24, y: 0.15, color: .white, edge: color(0xFF3DBE), font: Face.train)
            sign.outline.width = 0.007
            sign.shadow = glow(0xFF3DBE, 0.035)
            $0.layers.append(sign)
        },
        StickerTemplate(id: "newyear", name: "お正月", category: .seasonal, art: .onigiri, backdrop: color(0xD7263D), scale: 0.72, shift: -0.09) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers.insert(shape(.circle, 0.86, 0.86, y: 0.45, fill: color(0xFFD65C)), at: 0)
            $0.layers.append(text("あけおめ", size: 0.21, y: 0.87, color: color(0xD7263D), edge: .white, font: Face.dela))
        },
        StickerTemplate(id: "autumn", name: "秋", category: .seasonal, art: .mushroom, backdrop: color(0x8A3B12), scale: 0.8) {
            $0.filter = FilterSettings(kind: .sunset, intensity: 0.35)
            $0.outline = edge(0xFFF1D6, 0.03)
            $0.layers += scatter(.blossom, [0xE8622C, 0xF2A516, 0xB3261E], around)
        },
        StickerTemplate(id: "outlined", name: "線画", category: .minimal, art: .cat, backdrop: color(0xFFB3C7)) {
            $0.filter = FilterSettings(kind: .sketch)
            $0.outline = edge(0x101012, 0.012)
        },
        StickerTemplate(id: "block", name: "立体文字", category: .pop, art: "starstruck", backdrop: color(0x2F6BFF), scale: 0.74, shift: -0.1) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers.append(text("すごい", size: 0.22, y: 0.82, color: color(0xFF5C94), edge: .white, rotation: -4, font: Face.dela) { $0.endColor = color(0xFF8A1F); $0.depth = 0.16; $0.depthColor = color(0x6B0F3A) })
        },
        StickerTemplate(id: "valentine", name: "バレンタイン", category: .seasonal, art: .bear, backdrop: color(0x5B2A1E), scale: 0.66, shift: -0.05) {
            $0.outline = edge(0xFFFFFF, 0.024)
            $0.layers.insert(shape(.heart, 0.96, 0.88, y: 0.46, fill: color(0xFF5C7A)) { $0.endColor = color(0xC21F46) }, at: 0)
            $0.layers.append(text("For You", size: 0.18, y: 0.88, color: .white, edge: color(0x8A1230), font: Face.cherry))
        },
        StickerTemplate(id: "raincloud", name: "しょんぼり", category: .kawaii, art: .chick, backdrop: color(0xB8C7DB), scale: 0.7, shift: 0.14, motion: .swing) {
            $0.outline = edge(0xFFFFFF, 0.024)
            $0.layers.append(shape(.cloud, 0.62, 0.28, y: 0.16, fill: color(0x7D8CA8)))
            $0.layers += scatter(.drop, [0x4DB8FF], [(0.2, 0.36, 0.08), (0.8, 0.38, 0.09), (0.1, 0.56, 0.07), (0.9, 0.6, 0.07)])
        },
        StickerTemplate(id: "poster", name: "ポスター", category: .pop, art: .fish, backdrop: color(0x14A37A), scale: 0.78) {
            $0.filter = FilterSettings(kind: .poster)
            $0.outline = edge(0xFFFFFF, 0.02)
            $0.layers.insert(shape(.circle, 0.96, 0.96, fill: color(0xFFD40A)) { $0.endColor = color(0xFF7A1A) }, at: 0)
        },
        StickerTemplate(id: "misprint", name: "色ずれ", category: .retro, art: .rabbit, backdrop: color(0x2B2D42)) { $0.filter = FilterSettings(kind: .misprint); $0.outline = edge(0xFFFDF6, 0.03) },
        StickerTemplate(id: "crayon", name: "ぐるぐる", category: .doodle, art: .rabbit, backdrop: color(0xFFF3C4), scale: 0.72) {
            $0.outline = edge(0xFFFFFF, 0.02)
            let ring = { (radius: Double, start: Double) in (0...90).map { i -> (Double, Double) in
                let angle = Double(i) / 90 * 2.1 * .pi + start, wobble = radius + 0.012 * sin(Double(i) * 0.6)
                return (0.5 + cos(angle) * wobble, 0.5 + sin(angle) * wobble)
            } }
            $0.layers.insert(StickerLayer(content: .drawing([line(0xFF7A1A, 0.018, ring(0.46, 0.4)), line(0xFF5C94, 0.018, ring(0.43, 2.2))])), at: 0)
        },
        StickerTemplate(id: "orbit", name: "ぐるぐる回る", category: .animation, art: .fish, backdrop: color(0x7FD8E8), motion: .orbit) { $0.outline = edge(0xFFFFFF, 0.034) },
    ]

    private static let talk: [StickerTemplate] = [
        phrase("konnichiwa", "こんにちは", .greeting, .penguin, 0x9ADCF7, font: Face.mochi, size: 0.17, 0x24406E, edge: 0xFFFFFF, rotation: -3, motion: .swing),
        phrase("kakunin", "確認します", .work, .dog, 0xCFE3D4, font: Face.rock, size: 0.145, 0x1F4D3A, edge: 0xFFFFFF, motion: .hop),
        phrase("itadakimasu", "いただきます", .food, .ramen, 0xFFE3A3, font: Face.potta, size: 0.145, 0xB3261E, edge: 0xFFFFFF),
        phrase("toutoi", "尊い", .oshi, .panda, 0xFFC4DD, font: Face.reggae, size: 0.28, 0xE5246B, edge: 0xFFFFFF, motion: .beat),
        phrase("bakusho", "爆笑", .reaction, "lol", 0xFFE14D, font: Face.dela, size: 0.28, 0xE8262B, edge: 0xFFFFFF, rotation: -5, motion: .shake),
        phrase("shochi", "承知しました", .work, .penguin, 0x24406E, font: Face.dela, size: 0.13, 0xFFFFFF, edge: 0x101B33, motion: .beat),
        phrase("umai", "うまい！", .food, .onigiri, 0xFF7A1A, font: Face.dela, size: 0.21, 0xFFFFFF, edge: 0x7A2A00, rotation: -5, motion: .hop),
        phrase("kamisama", "神", .oshi, .star, 0x3B1E78, font: Face.dela, size: 0.32, 0xFFD40A, edge: 0x1D0E3F, scale: 0.7) { $0.endColor = color(0xFF8A1F) },
        phrase("hajime", "はじめまして", .greeting, .panda, 0xBFE8B0, font: Face.magic, size: 0.145, 0x1F4D3A, edge: 0xFFFFFF),
        phrase("teiji", "定時です", .work, .chick, 0x2EC4B6, font: Face.rock, size: 0.2, 0xFFFFFF, edge: 0x0B5F58, motion: .walk),
        phrase("nande", "なんで？", .reaction, "thinking", 0xBDE3FF, font: Face.daruma, size: 0.22, 0x1747C9, edge: 0xFFFFFF, top: true, rotation: 4, motion: .swing),
        phrase("cafe", "お茶しよ", .food, .cup, 0xF7D9C4, font: Face.hachi, size: 0.19, 0x5B3422, edge: 0xFFFFFF) { $0.isBold = true },
        phrase("oshi", "推ししか勝たん", .oshi, .rabbit, 0x7C5CFF, font: Face.mochi, size: 0.123, 0xFFFFFF, edge: 0xFF3D7F),
        phrase("kyukei", "休憩中", .work, .cup, 0x5B7DB1, font: Face.potta, size: 0.23, 0xFFF1D6, edge: 0x24395E, motion: .float),
        phrase("sugosugi", "すごすぎ", .reaction, "starstruck", 0xFF6B6B, font: Face.mochi, size: 0.2, 0xFFE45C, edge: 0x7A0E1E, top: true, rotation: -4, motion: .hop),
        phrase("seefu", "セーフ", .reaction, .penguin, 0xFFD40A, font: Face.dela, size: 0.25, 0x101012, edge: 0xFFFFFF, motion: .roll),
        phrase("matane", "またね", .greeting, .dog, 0xFFB38A, font: Face.cherry, size: 0.27, 0xFFFFFF, edge: 0xB3541E, motion: .swing),
        phrase("shime", "締切まぢか", .work, .octopus, 0x1B1B2F, font: Face.reggae, size: 0.17, 0xFF5A45, edge: 0xFFFFFF, rotation: -4, motion: .jitter),
        phrase("okawari", "おかわり！", .food, .pig, 0x9BD770, font: Face.cherry, size: 0.185, 0xF07C9B, edge: 0xFFFFFF, motion: .hop),
        phrase("saikou", "最高", .oshi, .sun, 0xE5246B, font: Face.dela, size: 0.28, 0xFFE14D, edge: 0x6B0F3A, scale: 0.72, motion: .dance),
        phrase("welcome", "おかえり", .greeting, .cat, 0xFFD9A0, font: Face.potta, size: 0.21, 0x7A3E1D, edge: 0xFFFFFF),
        phrase("shiranai", "知らんけど", .reaction, "rolleyes", 0xC9B8FF, font: Face.yomogi, size: 0.17, 0x3B1E78, edge: 0xFFFFFF, rotation: 3) { $0.isBold = true },
        phrase("tasukete", "たすけて", .reaction, "cry", 0x2F6BFF, font: Face.daruma, size: 0.21, 0xFFFFFF, edge: 0x123A99, motion: .jitter),
        phrase("diet", "明日から本気", .food, .strawberry, 0xFFF0C9, font: Face.magic, size: 0.145, 0xD7263D, edge: 0xFFFFFF),
        phrase("genba", "現場なう", .oshi, .panda, 0x101533, font: Face.dot, size: 0.2, 0x5CFF8F, edge: 0x0A0D22, motion: .dance) { $0.isBold = true },
        phrase("kaigi", "会議中", .work, .bear, 0xE9EDF2, font: Face.stick, size: 0.24, 0x101012, edge: 0xFFD40A) { $0.isBold = true },
        phrase("ohisashi", "ひさしぶり", .greeting, .strawberry, 0x8FDCC4, font: Face.mochi, size: 0.17, 0xE5246B, edge: 0xFFFFFF, rotation: -3, motion: .hop),
        phrase("ukeru", "うける", .reaction, "laugh", 0xFF9F43, font: Face.cherry, size: 0.26, 0xFFFFFF, edge: 0xA63C00, motion: .shake),
    ]

    private static let moments: [StickerTemplate] = [
        phrase("yoiotoshi", "よいお年を", .seasonal, .penguin, 0xB3261E, font: Face.reggae, size: 0.17, 0xFFE9A8, edge: 0x5A0D0D),
        StickerTemplate(id: "wanted", name: "WANTED", category: .comic, art: .dog, backdrop: color(0x7A4A24), cutsOutSubject: false, scale: 0.56, shift: 0.02) {
            $0.filter = FilterSettings(kind: .sepia)
            $0.layers.insert(shape(.rectangle, 0.8, 0.94, fill: color(0xF3DDB0)) { $0.cornerRadius = 0.04; $0.strokeColor = color(0x5B3A1E); $0.strokeWidth = 0.012 }, at: 0)
            $0.layers += [text("WANTED", size: 0.17, y: 0.14, color: color(0x3B2412), edge: nil, font: Face.bangers) { $0.letterSpacing = 0.06 },
                          text("$1,000,000", size: 0.12, y: 0.87, color: color(0x3B2412), edge: nil, font: Face.bangers) { $0.letterSpacing = 0.04 }]
        },
        StickerTemplate(id: "uchiwa", name: "うちわ", category: .oshi, art: .star, backdrop: color(0xFFC4DD), scale: 0.42, shift: 0.05) {
            $0.layers = [shape(.rectangle, 0.09, 0.3, y: 0.83, fill: color(0xF4F1EA)) { $0.cornerRadius = 0.6 }, shape(.circle, 0.94, 0.8, y: 0.42, fill: color(0x101012)),
                         .subject, text("こっち見て", size: 0.145, y: 0.2, color: color(0xFFE45C), edge: color(0xFF3D7F), font: Face.mochi)]
        },
        StickerTemplate(id: "menu", name: "本日の一品", category: .food, art: .ramen, backdrop: color(0x2F5D50), scale: 0.62, shift: 0.05) {
            $0.outline = edge(0xFFFFFF, 0.02)
            $0.layers.insert(shape(.circle, 0.94, 0.94, fill: color(0xFFF6DC)) { $0.strokeColor = color(0xD7263D); $0.strokeWidth = 0.02 }, at: 0)
            $0.layers.append(text("本日の一品", size: 0.12, y: 0.2, color: color(0xD7263D), edge: nil, font: Face.potta))
        },
        StickerTemplate(id: "moon", name: "お月見", category: .seasonal, art: .rabbit, backdrop: color(0x1C2A5E), scale: 0.6, shift: 0.04) {
            $0.outline = edge(0xFFFFFF, 0.02)
            $0.layers.insert(shape(.circle, 0.94, 0.94, fill: color(0xFFE9A8)) { $0.endColor = color(0xFFC857) }, at: 0)
        },
        StickerTemplate(id: "stampOK", name: "承認済み", category: .work, art: .bear, backdrop: color(0xDCE6F2), scale: 0.72, shift: 0.07) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers.append(text("承認済み", size: 0.15, y: 0.17, color: .white, edge: nil, rotation: -7, font: Face.dela) { $0.background = color(0xD7263D) })
        },
        StickerTemplate(id: "sale", name: "大特価", category: .badge, art: .octopus, backdrop: color(0x2F6BFF), scale: 0.6, shift: -0.05) {
            $0.outline = edge(0xFFFFFF, 0.024)
            $0.layers.insert(shape(.burst, 0.96, 0.96, fill: color(0xFFE14D)) { $0.pointCount = 12 }, at: 0)
            $0.layers.append(text("大特価", size: 0.2, y: 0.82, color: .white, edge: color(0xD7263D), rotation: -5, font: Face.dela))
        },
        StickerTemplate(id: "trio", name: "いちご畑", category: .kawaii, art: .strawberry, backdrop: color(0xFFD3DC), scale: 0.78) {
            $0.outline = edge(0xFFFFFF, 0.03)
            $0.layers += scatter(.blossom, [0xFFFFFF, 0xFFE45C], around)
        },
        StickerTemplate(id: "stamp", name: "切手", category: .retro, art: .penguin, backdrop: color(0xB5533C), cutsOutSubject: false, scale: 0.64, shift: -0.05) {
            $0.filter = FilterSettings(kind: .vintage, intensity: 0.5)
            $0.layers.insert(shape(.rectangle, 0.82, 0.94, fill: color(0xFFF6E2)) { $0.cornerRadius = 0.03 }, at: 0)
            $0.layers.insert(shape(.rectangle, 0.7, 0.66, y: 0.43, fill: color(0x9ADCF7)) { $0.cornerRadius = 0.02 }, at: 1)
            $0.layers.append(text("NIPPON 84", size: 0.1, y: 0.86, color: color(0x24406E), edge: nil, font: Face.bangers) { $0.letterSpacing = 0.05 })
        },
        StickerTemplate(id: "idea", name: "ひらめき", category: .reaction, art: "idea", backdrop: color(0x5AD1C4), scale: 0.72, shift: 0.11, motion: .hop) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers.append(text("ひらめいた！", size: 0.12, y: 0.16, color: color(0x101012), edge: color(0xFFE14D), rotation: -3, font: Face.rock))
        },
        StickerTemplate(id: "tanabata", name: "七夕", category: .seasonal, art: .star, backdrop: color(0x27347A), scale: 0.7, shift: -0.08) {
            $0.outline = edge(0xFFFFFF, 0.024)
            $0.layers += scatter(.star, [0xFFE9A8, 0x9BDCFF], Array(around.prefix(4)))
            $0.layers.append(text("願いごと", size: 0.17, y: 0.84, color: color(0xFFE9A8), edge: color(0x141C4A), font: Face.hachi) { $0.isBold = true })
        },
        StickerTemplate(id: "graduate", name: "卒業", category: .seasonal, art: .panda, backdrop: color(0xF7B6CF), scale: 0.74, shift: -0.08) {
            $0.outline = edge(0xFFFFFF, 0.026)
            $0.layers += scatter(.blossom, [0xFF8FB8, 0xFFFFFF], Array(around.prefix(4)))
            $0.layers.append(text("卒業おめでとう", size: 0.125, y: 0.87, color: color(0xE5246B), edge: .white, font: Face.potta))
        },
        StickerTemplate(id: "neonstar", name: "ネオンの星", category: .neon, art: .star, backdrop: color(0x0D0B1E), scale: 0.8) {
            $0.filter = FilterSettings(kind: .neon)
            $0.shadow = glow(0xFFB31A)
        },
    ]
}

// MARK: 言葉の差し替え

extension StickerLayer {
    /// 傾きや変形も含めて、文字が端から切れない位置に置く。
    mutating func settle(top: Bool) {
        guard let style = text else { return }
        var box = TextRenderer.size(of: style, canvas: CGSize(width: 512, height: 512)), plate = 0.0
        let turn = abs(rotation) * .pi / 180
        if style.background != nil {
            switch style.plate {
            case .rounded: plate = 0.02
            case .bubble: plate = 0.07
            case .cloud: plate = max(0.07, style.size * 0.5)
            case .burst: box = CGSize(width: box.width * 1.5 + style.size * 256, height: box.height * 1.7 + style.size * 256)
            }
        }
        let reach = (box.height * cos(turn) + box.width * sin(turn)) / 1_024 + 0.03 + plate + (style.depth + (style.rim == nil ? 0 : style.rimWidth)) * style.size
        position.y = top ? max(0.14, reach) : min(0.86, 1 - reach)
    }
}

extension StickerTemplate {
    /// 中央にひとことを置いた形なので、言葉だけを差し替えられる。
    var takesWords: Bool { wordsIndex != nil }
    /// 縦書きの言葉は、横に置いてある。
    private var wordsIndex: Int? { look.layers.firstIndex { $0.text != nil && ($0.position.x == 0.5 || slide != nil) } }

    /// 見た目はそのままに、言葉を差し替える。長い言葉は、1行に収まる大きさまで縮める。
    func saying(_ words: String) -> StickerTemplate {
        guard !words.isEmpty, let index = wordsIndex, var style = look.layers[index].text else { return self }
        let isTop = look.layers[index].position.y < 0.5, original = style
        if slide != nil {
            var next = self
            if words.count <= 5, !words.contains(where: { $0.isASCII || "ー〜".contains($0) }) {
                style.text = words.map(String.init).joined(separator: "\n")
                style.size = min(0.165, 0.8 / Double(words.count))
                next.look.layers[index].content = .text(style)
                return next
            }
            // 長い言葉は、縦に並べずに下へ置く。
            style.text = "\n"
            (style.size, style.lineSpacing) = (0.17, 0)
            next.look.layers[index].content = .text(style)
            next.look.layers[index].position.x = 0.5
            next.look.layers[index].settle(top: false)
            next.slide = nil
            return next.saying(words)
        }
        style.text = words
        style.size *= 1.2
        // 紙や板に書く言葉は、その幅からはみ出さないようにする。
        let paper = look.layers.first.flatMap(\.shape).map { $0.kind == .rectangle && $0.width > 0.5 ? $0.width - 0.04 : 1 } ?? 1, rim = style.rim == nil ? 0 : style.rimWidth * 1_024
        let limit = 512 * min(paper, style.background == nil ? 0.88 : style.plate == .rounded ? 0.8 : style.plate == .bubble ? 0.7 : 0.58) * (motion == nil ? 1 : 0.86) // 傾いて動いても切れないように、余裕を持たせる。
        // 横に長い紙で測ると、折り返さないときの幅が分かる。
        while style.size > 0.04, TextRenderer.size(of: style, canvas: CGSize(width: 8_192, height: 512)).width + rim * style.size > limit { style.size *= 0.94 }
        var next = self
        next.look.layers[index].content = .text(style)
        // 図形の中など、端から離して置いた文字の場所は変えない。
        if style.size > original.size || isTop && look.layers[index].position.y <= 0.16 || !isTop && look.layers[index].position.y >= 0.8 { next.look.layers[index].settle(top: isTop) }
        return next
    }
}

// MARK: ひとことの一覧から作るテンプレート

/// 文字と背景の組み合わせ。ひとことと絵を差し替えて、いくつものテンプレートに使う。
enum TemplateRecipe: String, CaseIterable, Sendable {
    case round, tilt, top, bubble, cloud, bang, plate, arch, wave, rise, curve, block, sun, focus, disc, love, seal, card, stars, hearts, petals, confetti
    case neon, pixel, pencil, brush, manga, stamp, moon, retro, beat, hop, shake, swing, dance, nod
}

private struct Palette {
    let back: UInt32, ink: UInt32, edge: UInt32, accent: UInt32
    init(_ back: UInt32, _ ink: UInt32, _ edge: UInt32, _ accent: UInt32) { (self.back, self.ink, self.edge, self.accent) = (back, ink, edge, accent) }

    static let all = [
        Palette(0xFFC857, 0x7A3E1D, 0xFFFFFF, 0xFF8A1F), Palette(0x8FD3FF, 0x1747C9, 0xFFFFFF, 0xFFE14D), Palette(0xFF8FB8, 0xE5246B, 0xFFFFFF, 0xFFE3EC), Palette(0x2EC4B6, 0xFFFFFF, 0x0B5F58, 0xFFE45C),
        Palette(0x7C5CFF, 0xFFE45C, 0x2B1466, 0xD9CCFF), Palette(0xFF6B6B, 0xFFFFFF, 0x8A1226, 0xFFE14D), Palette(0xBFE8B0, 0x1F6B3A, 0xFFFFFF, 0xFFE14D), Palette(0x2F6BFF, 0xFFFFFF, 0x12308F, 0xFFD40A),
        Palette(0xFFE14D, 0xE8262B, 0xFFFFFF, 0xFF9F43), Palette(0xFFD9E6, 0x7C3AED, 0xFFFFFF, 0xFFB3D1), Palette(0xF3E3CC, 0x5B3A29, 0xFFFFFF, 0xFFB35C), Palette(0x24406E, 0xFFE9A8, 0x101B33, 0x6FB7FF),
        Palette(0xE5246B, 0xFFFFFF, 0x7A0E38, 0xFFC4DD), Palette(0x14A37A, 0xFFF6DC, 0x07513B, 0xFFD65C), Palette(0xFF9F43, 0xFFFFFF, 0x9A3B00, 0xFFF1D6), Palette(0xC9B8FF, 0x3B1E78, 0xFFFFFF, 0xFFF3A8),
    ]

    /// 並べ替えても色が変わらないよう、idから決める。
    static func pick(_ id: String) -> Palette { all[Int(id.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 } >> 8) % all.count] }
}

private extension UInt32 {
    /// 背景に使う、白を混ぜた色。並べたときに、主役と文字が目立つ。
    var softened: UInt32 { [16, 8, 0].reduce(0) { value, shift in value | UInt32(Double(self >> shift & 0xFF) * 0.5 + 255 * 0.5) << shift } }
}

extension StickerTemplate {
    /// `words` を1行に収める。長いほど小さくする。
    private static func size(_ words: String, _ limit: Double, room: Double) -> Double {
        min(limit, room / max(1, words.reduce(0) { $0 + ($1.isASCII ? 0.62 : 1) }))
    }

    init(_ words: String, _ art: SampleArt, _ recipe: TemplateRecipe, _ category: TemplateCategory) {
        let id = "\(art.rawValue)-\(words)", c = Palette.pick(id), quiet = c.back.softened
        func say(_ font: String, _ limit: Double = 0.2, room: Double = 0.8, top: Bool = false, rotation: Double = 0, scale: Double = 0.76, motion: MotionPreset? = nil,
                 back: UInt32? = nil, ink: UInt32? = nil, edge ring: UInt32?? = .none, _ change: @escaping (inout TextStyle) -> Void = { _ in }) -> StickerTemplate {
            // 漢字のない書体に漢字を混ぜると、そこだけ細くなる。
            let font = [Face.cherry, Face.daruma].contains(font) && words.unicodeScalars.contains(where: \.properties.isIdeographic) ? Face.mochi : font
            return phrase(id, words, category, art, back ?? quiet, font: font, size: Self.size(words, limit * 1.12, room: (motion == nil ? room : room * 0.9) * 1.06), ink ?? c.ink, edge: ring ?? c.edge, top: top,
                   rotation: rotation, scale: scale, motion: motion, change)
        }
        /// 主役の後ろに置く形。
        func behind(_ template: StickerTemplate, _ layer: StickerLayer, scale: Double = 0.62) -> StickerTemplate {
            var template = template
            template.look.layers.insert(layer, at: 0)
            template.scale = scale
            return template
        }
        func over(_ template: StickerTemplate, _ layers: [StickerLayer]) -> StickerTemplate {
            var template = template
            template.look.layers.insert(contentsOf: layers, at: 1)
            return template
        }
        /// 大きな吹き出しが顔に重ならないよう、主役を下げる。
        func lowered(_ template: StickerTemplate) -> StickerTemplate {
            var template = template
            template.shift = 0.13
            return template
        }
        let sides = Array(around.prefix(4))
        /// 言葉の下に引く、色えんぴつの線。
        func underline(_ hex: UInt32) -> StickerLayer {
            let half = min(0.42, Self.size(words, 0.21, room: 0.85) * Double(words.count) / 2 + 0.03)
            return StickerLayer(content: .drawing([line(hex, 0.05, (0...16).map { (0.5 - half + half * Double($0) / 8, 0.9 + ($0.isMultiple(of: 2) ? 0.006 : -0.006)) })]))
        }
        self = switch recipe {
        case .round: say(Face.mochi) { $0.warp = .bounce; $0.warpAmount = 0.4 }
        case .tilt: say(Face.potta, 0.21, rotation: -5) { $0.warp = .bounce; $0.warpAmount = 0.5 }
        case .top: say(Face.rock, top: true, rotation: 4)
        case .bubble: say(Face.rock, 0.15, room: 0.66, top: true, scale: 0.7, ink: 0x101012, edge: .some(nil)) { $0.background = .white; $0.plate = .bubble }
        case .cloud: say(Face.mochi, 0.125, room: 0.57, scale: 0.7, ink: 0xE5246B, edge: .some(nil)) { $0.background = .white; $0.plate = .cloud }
        case .bang: lowered(say(Face.reggae, 0.156, room: 0.5, top: true, rotation: -5, scale: 0.62, ink: 0xE8262B, edge: .some(nil)) { $0.background = color(0xFFE14D); $0.plate = .burst })
        case .plate: say(Face.dela, 0.17, room: 0.72, rotation: -3, ink: 0xFFFFFF, edge: .some(nil)) { $0.background = color(0x101012) }
        case .arch: say(Face.cherry, 0.22, room: 0.78) { $0.warp = .arch; $0.warpAmount = 0.28 }
        case .wave: say(Face.cherry, 0.22, room: 0.76) { $0.warp = .wave; $0.warpAmount = 0.3 }
        case .rise: say(Face.reggae, 0.19, room: 0.74) { $0.warp = .rise; $0.warpAmount = 0.25 }
        case .curve: say(Face.mochi, 0.16, room: 0.72, scale: 0.72) { $0.curve = -0.26 }
        case .block: say(Face.dela, 0.2, room: 0.74, rotation: -4, scale: 0.72, ink: 0xFFE45C, edge: 0x8A1F0A) { $0.endColor = color(0xFF7A1F); $0.depth = 0.1; $0.depthColor = color(0x6B0F3A) }
        case .sun: behind(say(Face.reggae, 0.2, rotation: -4), shape(.burst, 0.94, 0.94, y: 0.48, fill: color(c.accent)) { $0.pointCount = 14 })
        case .focus: behind(say(Face.dela, 0.2, ink: 0xFFFFFF, edge: 0x101012), rays(0x101012, count: 54, from: 0.36, width: 0.01), scale: 0.64)
        case .disc: behind(say(Face.potta), shape(.circle, 0.86, 0.86, y: 0.45, fill: color(c.accent)), scale: 0.66)
        case .love: behind(say(Face.hachi, 0.19, ink: 0xFFFFFF, edge: 0xC21F56) { $0.isBold = true }, shape(.heart, 0.94, 0.86, y: 0.45, fill: color(0xFF8FB8)), scale: 0.6)
        case .seal: behind(behind(say(Face.dela, 0.15, room: 0.66, ink: 0xFFFFFF, edge: .some(nil)) { $0.background = color(0xD7263D) }, shape(.circle, 0.74, 0.74, y: 0.47, fill: .white)),
                           shape(.badge, 0.92, 0.92, y: 0.47, fill: color(c.accent)) { $0.pointCount = 14 }, scale: 0.56)
        case .card: behind(say(Face.magic, 0.17, room: 0.74, ink: 0x3B2A1E, edge: .some(nil)), shape(.rectangle, 0.88, 0.95, fill: color(0xFFFBF0)) { $0.cornerRadius = 0.1; $0.strokeColor = color(c.accent); $0.strokeWidth = 0.016 }, scale: 0.68)
        case .stars: over(say(Face.mochi, 0.2, scale: 0.72) { $0.warp = .bounce; $0.warpAmount = 0.5 }, scatter(.star, [c.accent, 0xFFFFFF], sides))
        case .hearts: over(say(Face.cherry, 0.22, scale: 0.72, ink: 0xFFFFFF, edge: 0xF0387C) { $0.warp = .bounce; $0.warpAmount = 0.6 }, scatter(.heart, [0xFF5C94, 0xFFB3CF], sides))
        case .petals: over(say(Face.hachi, 0.17, scale: 0.72, ink: 0xD93A78, edge: 0xFFFFFF) { $0.isBold = true }, scatter(.blossom, [0xFFB3CF, 0xFFFFFF], sides))
        case .confetti: over(say(Face.rock, 0.18, rotation: -3, scale: 0.72), scatter(.circle, [0xFF5C94, 0x2FB4FF, 0xFFC928, 0x14B87A], [(0.08, 0.16, 0.06), (0.92, 0.14, 0.07), (0.06, 0.46, 0.05), (0.94, 0.44, 0.055), (0.22, 0.06, 0.045), (0.78, 0.06, 0.05)]))
        case .neon: Self.neon(say(Face.train, 0.19, room: 0.66, scale: 0.7, back: 0x0D0B1E, ink: 0xFFFFFF, edge: [0xFF3DBE, 0x29B7FF, 0x8A5CFF, 0xFF7A1F][words.count % 4]))
        case .pixel: Self.pixel(say(Face.dot, 0.16, room: 0.72, scale: 0.68, back: 0x101533, ink: 0x5CFF8F, edge: .some(nil)) { $0.isBold = true; $0.background = color(0x0A0D22) })
        case .pencil: over(say(Face.yomogi, 0.19, scale: 0.72, back: 0xFDF7E8, ink: 0x2B2A33, edge: 0xFFFFFF) { $0.isBold = true }, [underline(c.back)])
        case .brush: say(Face.reggae, 0.24, rotation: -3, scale: 0.72, ink: 0x101012, edge: 0xFFFFFF)
        case .manga: behind(say(Face.reggae, 0.25, room: 0.84, rotation: -6, ink: 0xFFFFFF, edge: 0x101012) { $0.warp = .bounce; $0.warpAmount = 0.8 }, rays(0x3A3F55, count: 40, from: 0.38, width: 0.007), scale: 0.66)
        case .stamp: Self.stamp(StickerTemplate(id: id, name: words, category: category, art: art, backdrop: color(quiet), scale: 0.74, shift: -0.05) { $0.outline = edge(0xFFFFFF, 0.026) }, words, size: Self.size(words, 0.16, room: 0.32))
        case .moon: behind(say(Face.hachi, 0.18, back: 0x1C2A5E, ink: 0xFFE9A8, edge: 0x141C4A) { $0.isBold = true }, shape(.circle, 0.84, 0.84, y: 0.44, fill: color(0xFFE08A)), scale: 0.62)
        case .retro: Self.vintage(say(Face.magic, 0.18, back: 0xB5533C, ink: 0x7A2A12, edge: 0xFBEFD5))
        case .beat: say(Face.potta, 0.22, scale: 0.72, motion: .beat)
        case .hop: say(Face.mochi, motion: .hop)
        case .shake: say(Face.dela, 0.22, rotation: -4, scale: 0.72, motion: .shake)
        case .swing: say(Face.daruma, 0.22, motion: .swing)
        case .dance: say(Face.rock, scale: 0.72, motion: .dance)
        case .nod: say(Face.mochi, 0.19, top: true, motion: .nod)
        }
    }

    private static func neon(_ template: StickerTemplate) -> StickerTemplate {
        var template = template
        let hue = template.look.layers.last?.outline.color ?? .white
        let light = { (blur: Double) in ShadowSettings(isEnabled: true, color: hue, opacity: 1, blur: blur, distance: 0) }
        template.look.outline = OutlineSettings(isEnabled: true, color: hue, width: 0.01)
        template.look.shadow = light(0.04)
        template.look.layers[template.look.layers.count - 1].outline.width = 0.007
        template.look.layers[template.look.layers.count - 1].shadow = light(0.03)
        return template
    }

    private static func pixel(_ template: StickerTemplate) -> StickerTemplate {
        var template = template
        template.look.filter = FilterSettings(kind: .pixelate)
        template.look.outline = edge(0xFFFFFF, 0.014)
        return template
    }

    private static func vintage(_ template: StickerTemplate) -> StickerTemplate {
        var template = template
        template.look.filter = FilterSettings(kind: .vintage, intensity: 0.25)
        template.look.outline = edge(0xFBEFD5, 0.036)
        return template
    }

    /// 右下に、丸いはんこを押したように重ねる。
    private static func stamp(_ template: StickerTemplate, _ words: String, size: Double) -> StickerTemplate {
        var template = template
        template.look.layers += [shape(.circle, 0.36, 0.36, x: 0.79, y: 0.78, fill: .white, rotation: -12) { $0.strokeColor = color(0xD7263D); $0.strokeWidth = 0.018 },
                                 text(words, size: size, y: 0.78, x: 0.79, color: color(0xD7263D), edge: nil, rotation: -12, font: Face.dela)]
        return template
    }

    /// 分類ごとに分けたもの。1行が1つで、言葉、絵、見た目の順に書く。言葉の中の空白は「_」で表す。
    static let listed: [[StickerTemplate]] = PhraseList.all.map { category, rows in
        rows.split(separator: "\n").compactMap { row in
            let parts = row.split(separator: " ").map(String.init)
            guard parts.count == 3, let recipe = TemplateRecipe(rawValue: parts[2]) else { return nil }
            return StickerTemplate(parts[0].replacing("_", with: " "), SampleArt(rawValue: parts[1]), recipe, category)
        }
    }
}
