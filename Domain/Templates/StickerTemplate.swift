import CoreGraphics
import Foundation

enum TemplateCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case character, photo, greeting, reaction, work, kawaii, food, oshi, comic, minimal, retro, neon, pop, doodle, typography, badge, seasonal, animation, mine
    var id: Self { self }

    var displayName: String {
        switch self {
        case .character: "ポーズ"
        case .photo: "写真"
        case .greeting: "あいさつ"
        case .work: "仕事"
        case .food: "ごはん"
        case .oshi: "推し活"
        case .kawaii: "かわいい"
        case .comic: "コミック"
        case .minimal: "シンプル"
        case .retro: "レトロ"
        case .neon: "ネオン"
        case .pop: "立体ポップ"
        case .doodle: "落書き"
        case .reaction: "リアクション"
        case .typography: "文字"
        case .badge: "バッジ"
        case .seasonal: "季節"
        case .animation: "動く"
        case .mine: "自作"
        }
    }
}

/// 読み込んだ画像にまとめて適用する見た目。編集レシピの一部をそのまま持つので、適用したあともふつうに変えられる。
struct StickerTemplate: Identifiable, Hashable, Codable, Sendable {
    var id: String
    var name: String
    var category: TemplateCategory
    /// 見本に使う絵。
    var art: SampleArt
    /// 見本の背景。スタンプには含まれない。
    var backdrop: RGBAColor
    /// 最初に被写体を切り抜くか。
    var cutsOutSubject = true
    /// 絵を縮めて、文字の場所を空ける。
    var scale = 1.0
    var shift = 0.0
    var look = Look()
    var motion: MotionPreset?
    /// 写真の頭を乗せるポーズ。nilなら、写真をそのまま使う。
    var pose: StickerPose?
    /// 横に縦書きの言葉を置くときの、絵の横のずれ。
    var slide: Double?
    /// 絵と文字の動き。
    var parts: PartMotions?

    struct PartMotions: Hashable, Codable, Sendable { var picture = PartMotion(); var text = PartMotion() }

    struct Look: Hashable, Codable, Sendable {
        var outline = OutlineSettings()
        var shadow = ShadowSettings()
        var adjustments = AdjustmentSettings()
        var filter = FilterSettings()
        /// `.subject` の前後で、主役の下と上のどちらに置くかを表す。画像のレイヤーは含めない。
        var layers: [StickerLayer] = [.subject]
    }

    var isCustom: Bool { category == .mine }
    var texts: [String] { look.layers.compactMap(\.text?.text) }

    /// 縁取りや文字などを設定する。画像ごとの切り抜きと、足した画像は変えない。
    func style(_ document: inout StickerEditDocument) {
        (document.outline, document.shadow, document.adjustments, document.filter) = (look.outline, look.shadow, look.adjustments, look.filter)
        let kept = document.layers.filter { $0.isSubject || $0.image != nil }
        // 何度適用しても、別のレイヤーとして扱えるようにする。
        var groups: [UUID: UUID] = [:]
        document.layers = look.layers.flatMap { layer -> [StickerLayer] in
            guard !layer.isSubject else { return kept }
            var layer = layer
            layer.id = UUID()
            layer.groupID = layer.groupID.map { old in groups[old] ?? { let new = UUID(); groups[old] = new; return new }() }
            return [layer]
        }
        if let motion { motion.apply(to: &document) }
        // 動きのないテンプレートに変えるときは、前の動きを残さない。
        document.setMotion(\.picture, parts?.picture ?? PartMotion())
        document.setMotion(\.text, parts?.text ?? PartMotion())
    }

    /// - Parameters:
    ///   - head: ポーズに乗せる頭。nilなら見本の絵とみなす。
    func apply(to document: inout StickerEditDocument, head: PoseHead? = nil, clothes: StickerPalette.Clothes = .blue) {
        style(&document)
        if let pose {
            document.pose(pose, head: head ?? .sample(asset: document.frames[0].asset), clothes: clothes, figure: scale, shift: shift, slide: slide ?? 0)
            return
        }
        arrange(&document.canvas)
    }

    /// 今の配置を基準に、文字の場所を空ける。
    func arrange(_ canvas: inout CanvasSettings) {
        canvas.scale *= scale
        canvas.offset.x *= scale
        canvas.offset.y = canvas.offset.y * scale + shift
    }

    /// 頭を乗せるポーズ。体、頭、目の小物、手の順に重ねる。
    static func posed(_ pose: StickerPose, id: String, name: String, scale: Double, shift: Double, _ build: (inout Look) -> Void = { _ in }) -> StickerTemplate {
        var template = StickerTemplate(id: id, name: name, category: .character, art: .sampleHead(pose), backdrop: .hex(pose.tone.back), scale: scale, shift: shift) {
            let edge = OutlineSettings(isEnabled: true, color: .white, width: 0.02), group = UUID()
            $0.outline = edge
            $0.layers.insert(StickerLayer(name: "体", content: .art(pose.back), groupID: group, outline: edge), at: 0)
            if let wear = pose.slot.wear { $0.layers.append(StickerLayer(name: "目の小物", content: .art(wear))) }
            if let front = pose.front { $0.layers.append(StickerLayer(name: "手と小物", content: .art(front), groupID: group)) }
            build(&$0)
        }
        template.pose = pose
        return template
    }

    /// 編集中のスタンプの見た目から作る。画像と、画像に合わせた範囲は含めない。
    init(name: String, from document: StickerEditDocument) {
        self.init(id: "mine-\(UUID().uuidString)", name: name, category: .mine, art: .flower, backdrop: RGBAColor(red: 0.86, green: 0.88, blue: 0.92))
        let layers = document.layers.filter { $0.image == nil }.map { layer in
            var layer = layer
            layer.frameID = nil
            if layer.mask?.file != nil { layer.mask = nil }
            return layer
        }
        look = Look(outline: document.outline, shadow: document.shadow, adjustments: document.adjustments, filter: document.filter, layers: layers)
        cutsOutSubject = document.frames[0].background.isEnabled
        if document.animation.movesParts { parts = PartMotions(picture: document.animation.picture, text: document.animation.text) }
    }

    init(id: String, name: String, category: TemplateCategory, art: SampleArt, backdrop: RGBAColor, cutsOutSubject: Bool = true, scale: Double = 1, shift: Double = 0,
         motion: MotionPreset? = nil, _ build: (inout Look) -> Void = { _ in }) {
        (self.id, self.name, self.category, self.art, self.backdrop, self.cutsOutSubject) = (id, name, category, art, backdrop, cutsOutSubject)
        (self.scale, self.shift, self.motion) = (scale, shift, motion)
        build(&look)
    }

    private static let byID = Dictionary(all.map { ($0.id, $0) }) { first, _ in first }
    static func find(_ id: String) -> StickerTemplate? { byID[id] }
}
