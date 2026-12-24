import CoreGraphics
import Foundation

/// 1つのスタンプの編集レシピ。元画像は変更せず、ここに書かれた手順でいつでも作り直せる。
///
/// 位置と大きさはすべて正規化した値（0〜1、左上原点）で持つ。
struct StickerEditDocument: Codable, Hashable, Sendable {
    static let maxFrames = 120

    static let currentVersion = 2

    var version = currentVersion
    var name = ""
    /// 静止画は1つ、アニメーションは2つ以上。
    var frames: [EditFrame]
    var outline = OutlineSettings()
    var shadow = ShadowSettings()
    /// 下から順に並ぶ。`.subject` は主役の画像（`frames`）が入る位置を示し、必ず1つだけある。
    var layers: [StickerLayer] = [.subject]
    var adjustments = AdjustmentSettings()
    var filter = FilterSettings()
    var canvas = CanvasSettings()
    var animation = AnimationSettings()
    /// 主役がテンプレートの見本の絵なら、写真に入れ替えるときの扱い。自分の画像ならnil。
    var sample: TemplateSample?
    var lastModified = Date()

    var isAnimated: Bool { frames.count > 1 }
    /// 再生速度を反映した各コマの表示時間（秒）。
    var frameDelays: [Double] { frames.map { max(0.01, $0.delay / animation.speed) } }
    var duration: Double { isAnimated ? frameDelays.reduce(0, +) : 0 }
    /// 参照しているファイル（素材ディレクトリからの相対パス）。
    var referencedFiles: Set<String> {
        Set((frames + layers.compactMap(\.image)).flatMap { [$0.asset] + $0.background.masks.map(\.file) } + layers.compactMap { $0.mask?.file })
    }

    /// 編集内容だけを比べる。最終更新日時は含めない。
    func hasSameContent(as other: Self) -> Bool {
        var other = other
        other.lastModified = lastModified
        return self == other
    }
}

/// 見本の絵を写真に入れ替えるときに、被写体を切り抜くか、写真のまま入れるか。
enum TemplateSample: String, Codable, Sendable { case cutout, photo }

/// 1コマ分の元画像と、画像そのものに対する編集。
struct EditFrame: Codable, Hashable, Sendable, Identifiable {
    var id = UUID()
    var asset: String
    /// GIFやAPNGの何コマ目か。
    var assetIndex = 0
    /// 向きを補正したあとの大きさ（ピクセル）。
    var width: Int
    var height: Int
    var contentHash: String
    var delay = 0.2
    var crop = CropParameters()
    var background = BackgroundRemovalSettings()
    var eraserStrokes: [EraserStroke] = []
    var retouches: [RetouchStroke] = []
    /// このコマだけのずれ。スタンプ全体を動かす。
    var motion = FrameMotion()

    var size: CGSize { CGSize(width: width, height: height) }
}

struct CropParameters: Codable, Hashable, Sendable {
    /// 反転と90度単位の回転を済ませた画像の中での範囲。
    var rect = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// 時計回りの90度回転の回数（0〜3）。
    var quarterTurns = 0
    var flipsHorizontally = false
    var flipsVertically = false
    /// 傾きの補正（度、時計回りが正）。
    var angle = 0.0
    var aspect = CropAspect.free

    var isIdentity: Bool { self == CropParameters(aspect: aspect) }

    /// 見えている向きのまま時計回りに90度回す。
    mutating func rotateClockwise() {
        quarterTurns = (quarterTurns + 1) % 4
        swap(&flipsHorizontally, &flipsVertically)
        rect = CGRect(x: 1 - rect.maxY, y: rect.minX, width: rect.height, height: rect.width)
        aspect = aspect.rotated
    }

    mutating func flipHorizontally() {
        flipsHorizontally.toggle()
        angle = -angle
        rect.origin.x = 1 - rect.maxX
    }

    mutating func flipVertically() {
        flipsVertically.toggle()
        angle = -angle
        rect.origin.y = 1 - rect.maxY
    }
}

enum CropAspect: String, Codable, CaseIterable, Identifiable, Sendable {
    case free, original, square, fourThree, threeFour, sixteenNine, nineSixteen
    var id: Self { self }

    var displayName: String {
        switch self {
        case .free: "自由"
        case .original: "元の比率"
        case .square: "正方形（1:1）"
        case .fourThree: "4:3"
        case .threeFour: "3:4"
        case .sixteenNine: "16:9"
        case .nineSixteen: "9:16"
        }
    }

    /// 横÷縦。固定しない場合はnil。
    func ratio(for size: CGSize) -> Double? {
        switch self {
        case .free: nil
        case .original: size.width / size.height
        case .square: 1
        case .fourThree: 4.0 / 3
        case .threeFour: 3.0 / 4
        case .sixteenNine: 16.0 / 9
        case .nineSixteen: 9.0 / 16
        }
    }

    var rotated: Self {
        switch self {
        case .fourThree: .threeFour
        case .threeFour: .fourThree
        case .sixteenNine: .nineSixteen
        case .nineSixteen: .sixteenNine
        case .free, .original, .square: self
        }
    }
}

/// 切り抜くものを選ぶために、画像に触れた跡。
struct CutoutTouch: Codable, Hashable, Sendable {
    /// 元画像の中での位置（0〜1）。押しただけなら1つ。
    var points: [CGPoint]
    /// falseなら、残す範囲から外す。
    var keeps = true
}

struct BackgroundRemovalSettings: Codable, Hashable, Sendable {
    enum Method: String, Codable, Sendable { case subject, color, lasso, touch }

    struct Mask: Codable, Hashable, Sendable, Identifiable {
        var file: String
        var isSelected = true
        var kind: SubjectKind?
        var id: String { file }
    }

    var isEnabled = false
    var method = Method.subject
    /// 被写体ごとのマスク。選択したものを重ねて使う。
    var masks: [Mask] = []
    /// `touch` で選んだときに触れた跡。あとから足したり消したりできるように残す。
    var touches: [CutoutTouch] = []
    /// 境界を広げる（正）・狭める（負）量。元画像の長辺に対する割合。
    var expansion = 0.0
    /// 境界のぼかし。元画像の長辺に対する割合。
    var feather = 0.0
    /// 髪や毛を画像の色から求め直す範囲。元画像の長辺に対する割合で、0なら何もしない。
    var hair = 0.0
    /// 縁に残った背景の色を取り除く強さ（0〜1）。
    var decontamination = 0.0
    /// 縁のがたつきをならす強さ（0〜1）。
    var smoothing = 0.0
    /// 縁の半透明を減らす強さ（0〜1）。
    var contrast = 0.0
    var isInverted = false

    /// 新しく切り抜いたときの設定。
    mutating func useRecommendedEdges() { (hair, decontamination) = (0.02, 1) }

    var activeMasks: [Mask] { isEnabled ? masks.filter(\.isSelected) : [] }
}

struct EraserStroke: Codable, Hashable, Sendable {
    enum Mode: String, Codable, CaseIterable, Sendable {
        case erase, restore
        /// なぞった部分の髪や毛を探し直す。
        case refine
        /// なぞった部分の縁だけをぼかす。
        case feather
    }
    var mode: Mode
    /// 元画像の長辺に対する線の太さ。
    var width: Double
    /// 元画像の中での位置。
    var points: [CGPoint]
    /// 1で縁のくっきりした線、0で中心から外へ薄くなる線。
    var hardness = 1.0
    var opacity = 1.0
}

struct OutlineSettings: Codable, Hashable, Sendable {
    var isEnabled = false
    var color = RGBAColor.white
    /// キャンバスの短辺に対する割合。
    var width = 0.025
    var softness = 0.0
}

struct ShadowSettings: Codable, Hashable, Sendable {
    var isEnabled = false
    var color = RGBAColor(red: 0, green: 0, blue: 0)
    var opacity = 0.35
    var blur = 0.02
    /// 0なら周囲に均等に広がる影、0より大きければずらしたドロップシャドウになる。
    var distance = 0.015
    /// 影を落とす向き（度、右が0で時計回り）。
    var angle = 90.0
}

struct CanvasSettings: Codable, Hashable, Sendable {
    static let sideRange = 128...1_024
    var width = 512
    var height = 512
    /// 被写体の拡大率。1でキャンバスに収まる大きさ。
    var scale = 1.0
    /// 度、時計回りが正。
    var rotation = 0.0
    /// 中央からのずれ。キャンバスの幅と高さに対する割合。
    var offset = CGPoint.zero
    /// 上下左右の余白。キャンバスの短辺に対する割合。
    var margin = 0.0
    /// 四隅を動かした量。画像の幅と高さに対する割合で、左上から時計回り。空なら変形しない。
    var corners: [CGPoint] = []

    var size: CGSize { CGSize(width: width, height: height) }
    var shortSide: Double { Double(min(width, height)) }
}

struct AnimationSettings: Codable, Hashable, Sendable {
    static let speedRange = 0.25...4.0
    var speed = 1.0
    /// 0は無限ループ。
    var loopCount = 0
    /// 文字以外の動き。
    var picture = PartMotion()
    /// 文字の動き。
    var text = PartMotion()

    var movesParts: Bool { !picture.isStill || !text.isStill }
}

/// スタンプの一部に付ける動き。いつ、どのくらい動くかは、全体の長さから自動で決める。
struct PartMotion: Codable, Hashable, Sendable {
    var enters = false
    var sways = false
    var leaves = false
    /// 文字を1文字ずつ動かすか。
    var isByLetter = true
    /// 指で付けた動き。元の位置からのずれを、一定の間隔（`traceInterval`）で並べる。空なら使わない。
    var traced: [FrameMotion] = []

    var isStill: Bool { !usesPreset && traced.isEmpty }
    var usesPreset: Bool { enters || sways || leaves }
}

struct RGBAColor: Codable, Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha = 1.0

    static let white = RGBAColor(red: 1, green: 1, blue: 1)
    static let black = RGBAColor(red: 0, green: 0, blue: 0)
    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
    func withOpacity(_ value: Double) -> RGBAColor { RGBAColor(red: red, green: green, blue: blue, alpha: alpha * value) }
}
