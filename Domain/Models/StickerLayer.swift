import CoreGraphics
import Foundation

/// 重ねて表示する1枚。位置と大きさはキャンバスに対する割合で持つ。
struct StickerLayer: Codable, Hashable, Sendable, Identifiable {
    enum Content: Codable, Hashable, Sendable {
        /// 主役の画像。中身は `StickerEditDocument.frames`、配置は `canvas` にある。
        case subject
        case image(EditFrame)
        case text(TextStyle)
        case shape(ShapeStyle)
        case drawing([DrawingStroke])
        /// アプリの素材。画像のファイルを持たないので、テンプレートにも入れられる。
        case art(SampleArt)
        /// 下にあるレイヤーすべての色を変える。
        case adjustment
    }

    static let subjectID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    static let subject = StickerLayer(id: subjectID, content: .subject)

    var id = UUID()
    /// 空なら、中身から決めた名前を表示する。
    var name = ""
    var content: Content
    /// 中心の位置。
    var position = CGPoint(x: 0.5, y: 0.5)
    /// 画像は1でキャンバスに収まる大きさ。
    var scale = 1.0
    /// 度、時計回りが正。
    var rotation = 0.0
    var isFlipped = false
    var opacity = 1.0
    var blend = LayerBlend.normal
    var isVisible = true
    var isLocked = false
    /// すぐ下のレイヤーの形で切り抜く。
    var isClipped = false
    var mask: LayerMask?
    /// 同じ値のレイヤーをまとめて動かす。
    var groupID: UUID?
    /// 指定したコマだけに表示する。nilならすべてのコマ。
    var frameID: UUID?
    var outline = OutlineSettings()
    var shadow = ShadowSettings()
    var adjustments = AdjustmentSettings()
    var filter = FilterSettings()
    /// 四隅を動かした量。`CanvasSettings.corners` と同じ。
    var corners: [CGPoint] = []
    /// ポーズの体の、服と手の色。
    var palette: StickerPalette?
    /// 手描きに付ける、文字と同じ飾り。色、縁、立体、背景だけを使う。
    var lettering: TextStyle?

    var image: EditFrame? { if case .image(let value) = content { value } else { nil } }
    var text: TextStyle? { if case .text(let value) = content { value } else { nil } }
    var shape: ShapeStyle? { if case .shape(let value) = content { value } else { nil } }
    var strokes: [DrawingStroke]? { if case .drawing(let value) = content { value } else { nil } }
    var art: SampleArt? { if case .art(let value) = content { value } else { nil } }
    var isSubject: Bool { content == .subject }
    var isAdjustment: Bool { content == .adjustment }

    var title: String {
        guard name.isEmpty else { return name }
        return switch content {
        case .text(let text): text.text.isEmpty ? kindName : text.plainText.replacing("\n", with: " ")
        case .shape(let shape): shape.kind.displayName
        case .art(let art): art.displayName
        default: kindName
        }
    }

    /// 中身の種類。
    var kindName: String {
        switch content {
        case .subject: "メイン画像"
        case .image: "画像"
        case .text: "文字"
        case .shape: "図形"
        case .drawing: "手描き"
        case .art: "素材"
        case .adjustment: "色調補正"
        }
    }

    mutating func resize(by factor: Double) {
        if case .text(var text) = content {
            text.size = min(1, max(0.02, text.size * factor))
            content = .text(text)
        } else { scale = min(6, max(0.05, scale * factor)) }
    }

    static func text(_ style: TextStyle = TextStyle(), at position: CGPoint = CGPoint(x: 0.5, y: 0.82)) -> StickerLayer {
        StickerLayer(content: .text(style), position: position, outline: OutlineSettings(isEnabled: true, width: 0.015))
    }
}

enum LayerBlend: String, Codable, CaseIterable, Identifiable, Sendable {
    case normal, multiply, screen, overlay, softLight, hardLight, darken, lighten, difference, add
    var id: Self { self }

    var displayName: String {
        switch self {
        case .normal: "通常"
        case .multiply: "乗算"
        case .screen: "スクリーン"
        case .overlay: "オーバーレイ"
        case .softLight: "ソフトライト"
        case .hardLight: "ハードライト"
        case .darken: "比較（暗）"
        case .lighten: "比較（明）"
        case .difference: "差の絶対値"
        case .add: "加算"
        }
    }

    var mode: CGBlendMode {
        switch self {
        case .normal: .normal
        case .multiply: .multiply
        case .screen: .screen
        case .overlay: .overlay
        case .softLight: .softLight
        case .hardLight: .hardLight
        case .darken: .darken
        case .lighten: .lighten
        case .difference: .difference
        case .add: .plusLighter
        }
    }
}

/// レイヤーを表示する範囲。色の補正に付けると、選択範囲だけの補正になる。位置はキャンバスに対する割合。
struct LayerMask: Codable, Hashable, Sendable {
    var isEnabled = true
    /// 自動で選んだ範囲。nilなら `isFilled` で塗りつぶす。
    var file: String?
    var isFilled = true
    /// eraseは範囲から外し、restoreは範囲に加える。
    var strokes: [EraserStroke] = []
    var expansion = 0.0
    var feather = 0.0
    var isInverted = false
}

struct TextStyle: Codable, Hashable, Sendable {
    enum Alignment: String, Codable, CaseIterable, Sendable { case leading, center, trailing }
    enum Plate: String, Codable, CaseIterable, Identifiable, Sendable {
        case rounded, bubble, cloud, burst
        var id: Self { self }
        var displayName: String { switch self { case .rounded: "角丸"; case .bubble: "ふきだし"; case .cloud: "もくもく"; case .burst: "ギザギザ" } }
    }
    enum Warp: String, Codable, CaseIterable, Identifiable, Sendable {
        case none, arch, wave, bulge, rise, bounce
        var id: Self { self }
        var displayName: String { switch self { case .none: "なし"; case .arch: "アーチ"; case .wave: "波"; case .bulge: "ふくらみ"; case .rise: "右上がり"; case .bounce: "はずむ" } }
    }

    var text = "テキスト"
    /// `text` の中に入れた絵。
    var pictures: [InlinePicture] = []
    /// PostScript名。空ならシステムフォント。
    var fontName = ""
    /// キャンバスの短辺に対する割合。
    var size = 0.14
    /// 文字だけのスタンプで、最初に置く文字の大きさ。
    static let aloneSize = 0.24
    var color = RGBAColor.black
    /// 下の端の色。指定するとグラデーションになる。
    var endColor: RGBAColor?
    var isBold = true
    var isItalic = false
    var alignment = Alignment.center
    /// 文字の大きさに対する割合。
    var letterSpacing = 0.0
    var lineSpacing = 0.0
    /// 円に沿って並べる強さ（-1〜1）。正で上に、負で下にふくらむ。
    var curve = 0.0
    var warp = Warp.none
    var warpAmount = 0.5
    var background: RGBAColor?
    var plate = Plate.rounded
    /// 立体の厚み。文字の大きさに対する割合。
    var depth = 0.0
    var depthColor = RGBAColor(red: 0.2, green: 0.2, blue: 0.25)
    /// レイヤーの縁取りの内側に、もう1本付ける縁。
    var rim: RGBAColor?
    /// 文字の大きさに対する割合。
    var rimWidth = 0.09
}

struct ShapeStyle: Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
        case circle, rectangle, heart, star, bubble, burst, badge, polygon, cloud, blossom, drop, bolt, moon, crown, arrow, cross, freeform
        var id: Self { self }

        var displayName: String {
            switch self {
            case .circle: "円"
            case .rectangle: "四角"
            case .heart: "ハート"
            case .star: "星"
            case .bubble: "ふきだし"
            case .burst: "ギザギザ"
            case .badge: "バッジ"
            case .polygon: "多角形"
            case .cloud: "雲"
            case .blossom: "花"
            case .drop: "しずく"
            case .bolt: "稲妻"
            case .moon: "月"
            case .crown: "王冠"
            case .arrow: "矢印"
            case .cross: "十字"
            case .freeform: "自由な形"
            }
        }
        var symbolName: String {
            switch self {
            case .circle: "circle.fill"
            case .rectangle: "app.fill"
            case .heart: "heart.fill"
            case .star: "star.fill"
            case .bubble: "bubble.left.fill"
            case .burst: "burst.fill"
            case .badge: "seal.fill"
            case .polygon: "hexagon.fill"
            case .cloud: "cloud.fill"
            case .blossom: "camera.macro"
            case .drop: "drop.fill"
            case .bolt: "bolt.fill"
            case .moon: "moon.fill"
            case .crown: "crown.fill"
            case .arrow: "arrowshape.right.fill"
            case .cross: "cross.fill"
            case .freeform: "scribble.variable"
            }
        }
        /// 角や山の数を変えられるか。
        var hasPoints: Bool { [.star, .burst, .badge, .polygon, .blossom].contains(self) }
        var hasCorners: Bool { [.rectangle, .bubble, .polygon, .star, .bolt, .crown, .arrow, .cross].contains(self) }
    }

    var kind = Kind.circle
    /// キャンバスの短辺に対する割合。
    var width = 0.5
    var height = 0.5
    var fill: RGBAColor? = RGBAColor(red: 1, green: 0.83, blue: 0.04)
    /// 下の端の色。指定するとグラデーションになる。
    var endColor: RGBAColor?
    var strokeColor = RGBAColor.black
    var strokeWidth = 0.0
    var cornerRadius = 0.25
    var pointCount = 5
    /// 自由な形の点。形を囲む枠の中での位置。
    var points: [CGPoint] = []
}

struct DrawingStroke: Codable, Hashable, Sendable {
    enum Brush: String, Codable, CaseIterable, Identifiable, Sendable {
        case pen, marker, neon
        var id: Self { self }
        var displayName: String { switch self { case .pen: "ペン"; case .marker: "マーカー"; case .neon: "ネオン" } }
    }

    var color: RGBAColor
    /// キャンバスの短辺に対する割合。
    var width: Double
    /// レイヤーを動かす前の、キャンバスの中での位置。
    var points: [CGPoint]
    var isEraser = false
    var brush = Brush.pen
}

/// 画像の一部を直す筆の跡。元の画像は変えずに、描くたびに同じ手順で直す。
struct RetouchStroke: Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
        case heal, clone, blur, sharpen, redEye
        var id: Self { self }
        var displayName: String { switch self { case .heal: "修復"; case .clone: "コピー"; case .blur: "ぼかす"; case .sharpen: "くっきり"; case .redEye: "赤目" } }
    }

    var kind: Kind
    /// 元画像の長辺に対する線の太さ。
    var width: Double
    var points: [CGPoint]
    var hardness = 0.5
    var opacity = 1.0
    /// コピー元までのずれ。元画像の中での位置の差。
    var offset = CGPoint.zero
}

struct FrameMotion: Codable, Hashable, Sendable {
    /// キャンバスに対する割合。
    var x = 0.0
    var y = 0.0
    var scale = 1.0
    var rotation = 0.0
}

enum SubjectKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic, person, object
    var id: Self { self }
    var displayName: String { switch self { case .automatic: "自動"; case .person: "人物"; case .object: "もの" } }
}

extension StickerEditDocument {
    /// 主役の画像か、画像レイヤーのうち、切り取りや切り抜きの対象になる画像。
    func frame(_ index: Int, layer id: UUID?) -> EditFrame {
        layers.first { $0.id == id }?.image ?? frames[min(index, frames.count - 1)]
    }

    /// 画像を置く場所。主役と画像レイヤーを同じ計算で扱えるようにする。
    func placement(layer id: UUID?) -> CanvasSettings {
        guard let layer = layers.first(where: { $0.id == id }), !layer.isSubject else { return canvas }
        return layer.placement(in: canvas)
    }

    /// 選択したレイヤーと、同じグループのレイヤー。
    func group(of id: UUID) -> Set<UUID> {
        guard let group = layers.first(where: { $0.id == id })?.groupID else { return [id] }
        return Set(layers.filter { $0.groupID == group }.map(\.id))
    }

    func isVisible(_ layer: StickerLayer, in frame: EditFrame) -> Bool { layer.isVisible && (layer.frameID == nil || layer.frameID == frame.id) }

    mutating func updateLayer(_ id: UUID, _ body: (inout StickerLayer) -> Void) {
        if let index = layers.firstIndex(where: { $0.id == id }) { body(&layers[index]) }
    }

    mutating func move(_ id: UUID, by delta: CGPoint) {
        updateLayer(id) { $0.position.x += delta.x; $0.position.y += delta.y }
        if id == StickerLayer.subjectID { canvas.offset.x += delta.x; canvas.offset.y += delta.y; updateLayer(id) { $0.position = CGPoint(x: 0.5, y: 0.5) } }
    }

    mutating func resize(_ id: UUID, by factor: Double) {
        if id == StickerLayer.subjectID { canvas.scale = min(4, max(0.1, canvas.scale * factor)) } else { updateLayer(id) { $0.resize(by: factor) } }
    }

    mutating func rotate(_ id: UUID, by degrees: Double) {
        func turned(_ value: Double) -> Double { (value + degrees).remainder(dividingBy: 360) }
        if id == StickerLayer.subjectID { canvas.rotation = turned(canvas.rotation) } else { updateLayer(id) { $0.rotation = turned($0.rotation) } }
    }
}

extension StickerLayer {
    func placement(in canvas: CanvasSettings) -> CanvasSettings {
        CanvasSettings(width: canvas.width, height: canvas.height, scale: scale, rotation: rotation,
                       offset: CGPoint(x: position.x - 0.5, y: position.y - 0.5), corners: corners)
    }
}
