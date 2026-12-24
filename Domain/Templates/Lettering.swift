import CoreGraphics
import Foundation

/// 気持ちに合わせた文字の見た目。小さく表示しても読めるよう、色の付いた縁の外側に白い縁を重ねる。
enum Lettering: CaseIterable, Sendable {
    case joy, love, sweet, strong, angry, shock, sad, sleepy, fresh, think, gold, calm

    enum Face {
        static let dela = "DelaGothicOne-Regular", mochi = "MochiyPopOne-Regular", potta = "PottaOne-Regular", hachi = "HachiMaruPop-Regular", magic = "YuseiMagic-Regular", rock = "RocknRollOne-Regular"
        static let reggae = "ReggaeOne-Regular", cherry = "CherryBombOne-Regular", daruma = "DarumadropOne-Regular"
    }

    private var look: (font: String, color: UInt32, end: UInt32?, rim: UInt32?, outer: UInt32) {
        switch self {
        case .joy: (Face.cherry, 0xFFE652, 0xFF9A1F, 0xA63A0A, 0xFFFFFF)
        case .love: (Face.cherry, 0xFFFFFF, 0xFFD3E3, 0xF0387C, 0xFFFFFF)
        case .sweet: (Face.mochi, 0xFF7FB0, 0xE8307A, 0xFFFFFF, 0xF45C97)
        case .strong: (Face.dela, 0xFFFFFF, nil, 0xE8401F, 0xFFFFFF)
        case .angry: (Face.reggae, 0xFFE14D, 0xFF5A2A, 0x6B0D14, 0xFFFFFF)
        case .shock: (Face.dela, 0xFFFFFF, 0xCFD6FF, 0x343C8C, 0xFFFFFF)
        case .sad: (Face.potta, 0xA9D4FF, 0x4B86E8, 0x1D357F, 0xFFFFFF)
        case .sleepy: (Face.hachi, 0xFFF6CF, 0xFFE28A, 0x3C468F, 0xFFFFFF)
        case .fresh: (Face.mochi, 0xFFFFFF, 0xD6FBE6, 0x0B8A5C, 0xFFFFFF)
        case .think: (Face.magic, 0x5F3A22, nil, nil, 0xFFFFFF)
        case .gold: (Face.dela, 0xFFF6B8, 0xF0A818, 0x7A2A00, 0xFFFFFF)
        case .calm: (Face.rock, 0x27406B, nil, nil, 0xFFFFFF)
        }
    }

    /// - Parameters:
    ///   - room: 1行に使える幅。キャンバスに対する割合。
    ///   - font: 組ごとの書体。nilなら、気持ちに合った書体。
    func layer(_ words: String, limit: Double = 0.25, room: Double = 0.88, font: String? = nil, ink: UInt32? = nil, rotation: Double = 0, _ change: (inout TextStyle) -> Void = { _ in }) -> StickerLayer {
        let look = look, length = words.split(separator: "\n").map { $0.reduce(0.0) { $0 + ($1.isASCII ? 0.62 : 1) } }.max() ?? 1
        var name = font ?? look.font
        // 漢字のない書体に漢字を混ぜると、そこだけ細くなる。
        if [Face.cherry, Face.daruma].contains(name), words.unicodeScalars.contains(where: \.properties.isIdeographic) { name = Face.mochi }
        var style = TextStyle(text: words, fontName: name, size: min(limit, room / max(1, length)), color: .hex(ink ?? look.color), endColor: ink == nil ? look.end.map(RGBAColor.hex) : nil, isBold: name == Face.hachi)
        style.rim = look.rim.map(RGBAColor.hex)
        switch self {
        case .joy, .love, .strong: (style.warp, style.warpAmount) = (.bounce, 0.7)
        case .angry, .shock: (style.warp, style.warpAmount) = (.bounce, 1)
        case .sweet, .fresh, .sad, .sleepy: (style.warp, style.warpAmount) = (.bounce, 0.45)
        case .think, .gold, .calm: break
        }
        change(&style)
        // 書体ごとの字の幅の違いをそろえ、どの言葉も使える幅いっぱいにする。
        let probe = CGSize(width: 8_192, height: 512), edge = style.rim == nil ? 0 : style.rimWidth * 2 * style.size * 512
        let width = TextRenderer.size(of: style, canvas: probe).width + edge
        if width > 0 { style.size = min(limit, style.size * room * 512 / width) }
        return StickerLayer(content: .text(style), rotation: rotation, outline: OutlineSettings(isEnabled: true, color: .hex(look.outer), width: self == .calm || self == .think ? 0.028 : 0.02))
    }

    init(_ pose: StickerPose) {
        self = switch pose {
        case .hi, .morning, .yay, .clap, .laugh, .party, .cheers, .eat, .dance, .surprise: .joy
        case .love, .hearteyes: .love
        case .thanks, .shy, .gift, .flower, .please: .sweet
        case .good, .point, .cheer, .proud, .cool: .strong
        case .no, .angry, .sulk, .hot: .angry
        case .shock, .tired: .shock
        case .cry, .sad, .sorry, .cold, .run, .hungry: .sad
        case .sleep, .sleepy, .bath: .sleepy
        case .ok, .salute, .tea, .phone: .fresh
        case .think, .question, .work, .whisper, .peek: .think
        }
    }
}
