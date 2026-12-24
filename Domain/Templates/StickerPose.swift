import CoreGraphics
import Foundation

/// 写真から切り抜いた頭を乗せる、全身のポーズ。文字の色と、写真に添える飾りも、ここから決まる。
enum StickerPose: String, CaseIterable, Codable, Sendable {
    case hi, morning, sleep, sleepy, thanks, love, hearteyes, shy, please, sorry, ok, no, good, yay, clap, laugh, cry, sad, angry, sulk, shock, surprise, think, question
    case salute, point, run, work, eat, hungry, cheers, tea, phone, cheer, bath, gift, party, cold, hot, tired, peek, proud, dance, flower, cool, whisper

    var slot: PoseSlot { PoseSlot.all[self] ?? PoseSlot(x: 256, y: 192, angle: 0, scale: 1, hasFront: false, wear: nil) }
    /// 体と小物の全体。頭の後ろに敷く。
    var back: SampleArt { SampleArt(rawValue: "ps-\(rawValue)-back") }
    /// 頭の手前に来る手と小物。
    var front: SampleArt? { slot.hasFront ? SampleArt(rawValue: "ps-\(rawValue)-front") : nil }

    /// 文字の色と、見本の背景。
    var tone: (ink: UInt32, back: UInt32) {
        switch self {
        case .thanks, .love, .hearteyes, .shy, .gift, .flower: (0xE5246B, 0xFFB3CD)
        case .hi, .morning, .yay, .clap, .laugh, .good, .point, .party, .cheers, .eat, .proud, .cheer, .dance: (0xE8590C, 0xFFCB7D)
        case .sleep, .sleepy, .cry, .cold, .run, .bath, .phone, .cool: (0x1D5FD1, 0xA3CFFF)
        case .ok, .salute, .tea: (0x0B7F56, 0x9EDFBE)
        case .no, .angry, .sulk, .surprise, .hot: (0xD7263D, 0xFFB09F)
        case .sad, .shock, .sorry, .tired, .hungry, .please, .peek: (0x4B4A8F, 0xC3C7EC)
        case .think, .question, .work, .whisper: (0x6B3F24, 0xE6D0B2)
        }
    }

    /// 背の低い絵は、上に文字を置く。
    var isLow: Bool { [.sorry, .tired, .peek].contains(self) }
    var angle: Double { [.surprise, .angry, .yay, .cheer, .run].contains(self) ? -5 : [.dance, .laugh, .question].contains(self) ? 4 : 0 }
}

/// 普通の顔のほかに登録できる表情。名前は保存に使うので、変えない。
enum FaceMood: String, CaseIterable, Identifiable, Codable, Sendable {
    case smile, surprise, sad, angry, sleepy
    var id: Self { self }
    var displayName: String {
        switch self {
        case .smile: "笑顔"
        case .surprise: "驚いた顔"
        case .sad: "悲しい顔"
        case .angry: "怒った顔"
        case .sleepy: "目を閉じた顔"
        }
    }
}

extension StickerPose {
    /// 似合う表情。先に書いたものから、登録してあるものを使う。
    var moods: [FaceMood] {
        switch self {
        case .hi, .thanks, .love, .hearteyes, .ok, .good, .yay, .clap, .laugh, .cheers, .cheer, .gift, .party, .proud, .dance, .flower, .eat, .morning, .point, .run, .tea, .phone, .cool: [.smile]
        case .bath: [.sleepy, .smile]
        case .shock, .surprise, .hot: [.surprise]
        case .question, .peek, .whisper: [.surprise]
        case .cry, .sad, .sorry, .please, .cold, .hungry: [.sad]
        case .tired: [.sleepy, .sad]
        case .angry, .sulk, .no: [.angry]
        case .sleep, .sleepy: [.sleepy]
        case .shy, .think, .salute, .work: []
        }
    }
}

/// 体の絵の中で、頭が来る場所。512四方の座標で、角度は時計回りの度。
struct PoseSlot: Sendable {
    let x: Double, y: Double, angle: Double, scale: Double
    let hasFront: Bool
    /// 目に合わせて重ねる小物。
    let wear: SampleArt?

    /// 頭が収まる大きさ。あごの位置をそろえるので、髪や耳の高さが違っても首とつながる。
    static let head = CGSize(width: 268, height: 252)
    static let chin = 108.0
}

/// 体の絵の、服と手の色。
struct StickerPalette: Codable, Hashable, Sendable {
    var clothes = Clothes.blue
    /// 手の色。頭の写真から決める。
    var skin = RGBAColor.hex(0xFFE4D1)

    enum Clothes: String, Codable, CaseIterable, Identifiable, Sendable {
        case blue, red, orange, yellow, green, purple, pink, white, gray, black
        var id: Self { self }

        var displayName: String {
            switch self {
            case .blue: "青"
            case .red: "赤"
            case .orange: "オレンジ"
            case .yellow: "黄"
            case .green: "緑"
            case .purple: "紫"
            case .pink: "ピンク"
            case .white: "白"
            case .gray: "グレー"
            case .black: "黒"
            }
        }

        var hex: UInt32 {
            switch self {
            case .blue: 0x6FB4F1
            case .red: 0xEB5A55
            case .orange: 0xFF9F45
            case .yellow: 0xFFD451
            case .green: 0x6CC385
            case .purple: 0xA68BE8
            case .pink: 0xFF9DB8
            case .white: 0xFFFFFF
            case .gray: 0xB4BAC6
            case .black: 0x4A4D57
            }
        }
    }

    /// 絵に使っている色と、置き換える色。`scripts/poses.py` の SHIRT と SKIN に合わせる。
    var replacements: [(from: String, to: String)] { [("#6FB4F1", Self.code(clothes.hex)), ("#FFE4D1", Self.code(skin.hexValue))] }
    private static func code(_ value: UInt32) -> String { "#" + String(format: "%06X", value) }
}

extension RGBAColor {
    var hexValue: UInt32 { [red, green, blue].reduce(0) { $0 << 8 | UInt32((min(1, max(0, $1)) * 255).rounded()) } }
}

/// ポーズに乗せる頭。元の写真と、頭だけを残すマスクと切り取り方を持つ。
struct PoseHead: Codable, Hashable, Sendable {
    /// 元の写真、マスク、切り取り方。
    var frame: EditFrame
    /// 両目の、元の写真の中での位置（0〜1）。左から順に並べる。分からなければ空。
    var eyes: [CGPoint] = []
    var tone = RGBAColor.hex(0xFFE4D1)

    /// 写真を選ぶ前の見本。`ps-sample` の絵に合わせる。
    static func sample(asset: String) -> PoseHead {
        var frame = EditFrame(asset: asset, width: SampleArt.side, height: SampleArt.side, contentHash: "")
        frame.crop.rect = CGRect(x: 0.054, y: 0.105, width: 0.892, height: 0.768)
        return PoseHead(frame: frame, eyes: [CGPoint(x: 0.359, y: 0.558), CGPoint(x: 0.641, y: 0.558)])
    }
}

extension StickerEditDocument {
    /// 写真の頭をポーズに乗せたスタンプか。
    var poseLayers: [StickerLayer] { layers.filter { $0.art?.isPosePart == true } }

    /// 頭を首の上に置き、体の大きさと位置、手の色、目の小物をそろえる。
    /// - Parameters:
    ///   - figure: 全体の大きさ。
    ///   - shift: 全体の縦のずれ。キャンバスの高さに対する割合。
    ///   - slide: 全体の横のずれ。キャンバスの幅に対する割合。
    mutating func pose(_ pose: StickerPose, head: PoseHead, clothes: StickerPalette.Clothes, figure: Double, shift: Double, slide: Double = 0) {
        let slot = pose.slot, side = canvas.shortSide, turn = slot.angle * .pi / 180
        let rect = StickerGeometry(source: head.frame.size, crop: head.frame.crop, canvas: canvas, inset: 0).cropRect
        // 頭の1ピクセルが、体の絵の座標でいくつになるか。
        let size = min(PoseSlot.head.width / rect.width, PoseSlot.head.height / rect.height) * slot.scale
        let up = PoseSlot.chin * slot.scale - rect.height * size / 2
        let center = CGPoint(x: slot.x - up * sin(turn), y: slot.y + up * cos(turn))

        canvas.corners = []
        canvas.rotation = slot.angle
        canvas.offset = CGPoint(x: (center.x - 256) / 512 * figure * side / Double(canvas.width) + slide, y: (center.y - 256) / 512 * figure * side / Double(canvas.height) + shift)
        let inset = (canvas.margin + (outline.isEnabled ? outline.width : 0)) * side
        let fit = min((Double(canvas.width) - inset * 2) / rect.width, (Double(canvas.height) - inset * 2) / rect.height)
        canvas.scale = size * figure * side / 512 / fit

        for index in layers.indices where layers[index].art?.isPosePart == true {
            layers[index].position = CGPoint(x: 0.5 + slide, y: 0.5 + shift)
            layers[index].scale = figure
        }
        dress(head, clothes: clothes)
    }

    /// 手と服の色、目の小物を、今の頭に合わせる。
    mutating func dress(_ head: PoseHead, clothes: StickerPalette.Clothes? = nil) {
        let geometry = StickerGeometry(self, frame: head.frame), eyes = head.eyes.map(geometry.canvasPoint)
        for index in layers.indices {
            guard let art = layers[index].art, art.isPosePart else { continue }
            layers[index].palette = StickerPalette(clothes: clothes ?? layers[index].palette?.clothes ?? .blue, skin: head.tone)
            guard art.isWear else { continue }
            // 目の場所が分からない写真では、ずれて重なるより、ないほうがよい。
            guard eyes.count == 2, hypot(eyes[1].x - eyes[0].x, eyes[1].y - eyes[0].y) > 1 else { layers[index].isVisible = false; continue }
            let gap = CGPoint(x: eyes[1].x - eyes[0].x, y: eyes[1].y - eyes[0].y)
            layers[index].isVisible = true
            layers[index].position = CGPoint(x: (eyes[0].x + eyes[1].x) / 2 / Double(canvas.width), y: (eyes[0].y + eyes[1].y) / 2 / Double(canvas.height))
            layers[index].rotation = atan2(gap.y, gap.x) * 180 / .pi
            // 横を向いた顔では両目が近く写るので、頭の幅からも大きさを決める。
            let width = geometry.cropRect.width * geometry.scale
            layers[index].scale = max(hypot(gap.x, gap.y), width * 0.28) / 128 * 512 / canvas.shortSide
        }
    }
}

extension SampleArt {
    /// 頭を乗せるポーズの一部か。
    var isPosePart: Bool { rawValue.hasPrefix("ps-") || isWear }
    /// 目に合わせて重ねるものか。
    var isWear: Bool { rawValue.hasPrefix("fc-") }
}
