import CoreGraphics
import Foundation

/// 色の補正。すべて初期値なら何も変えない。
struct AdjustmentSettings: Codable, Hashable, Sendable {
    var brightness = 0.0
    var contrast = 0.0
    var saturation = 0.0
    var temperature = 0.0
    var tint = 0.0
    var exposure = 0.0
    var sharpness = 0.0
    var blur = 0.0
    var opacity = 1.0

    var highlights = 0.0
    var shadows = 0.0
    var whites = 0.0
    var blacks = 0.0
    var vibrance = 0.0
    var clarity = 0.0
    var noiseReduction = 0.0
    var vignette = 0.0
    var grain = 0.0

    var curves = ToneCurves()
    var levels = Levels()
    /// 色相ごとの補正。`HueBand` の順。
    var hues = [HueShift](repeating: HueShift(), count: HueBand.allCases.count)
    var balance = ColorBalance()
    /// 特定の色だけの補正。`ColorRange` の順。
    var selective = [InkShift](repeating: InkShift(), count: ColorRange.allCases.count)
    var gradientMap = GradientMap()

    var isIdentity: Bool { self == Self(opacity: opacity) }
    /// 周りの画素を見ずに、色だけで決まる補正があるか。
    var needsLookup: Bool { lookup != AdjustmentSettings() }
    /// 色だけで決まる補正を抜き出したもの。
    var lookup: AdjustmentSettings {
        AdjustmentSettings(highlights: highlights, shadows: shadows, whites: whites, blacks: blacks, vibrance: vibrance,
                           curves: curves, levels: levels, hues: hues, balance: balance, selective: selective, gradientMap: gradientMap)
    }
}

struct ToneCurves: Codable, Hashable, Sendable {
    enum Channel: String, CaseIterable, Identifiable, Sendable {
        case master = "RGB", red = "赤", green = "緑", blue = "青"
        var id: Self { self }
    }

    static let straight = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1)]
    var master = straight
    var red = straight
    var green = straight
    var blue = straight

    subscript(_ channel: Channel) -> [CGPoint] {
        get { switch channel { case .master: master; case .red: red; case .green: green; case .blue: blue } }
        set { switch channel { case .master: master = newValue; case .red: red = newValue; case .green: green = newValue; case .blue: blue = newValue } }
    }
}

struct Levels: Codable, Hashable, Sendable {
    var black = 0.0
    var white = 1.0
    /// 中間の明るさ。1で変化なし、大きいほど明るい。
    var gamma = 1.0
    var outputBlack = 0.0
    var outputWhite = 1.0
}

enum HueBand: Int, CaseIterable, Identifiable, Sendable {
    case red, orange, yellow, green, aqua, blue, purple, magenta
    var id: Self { self }
    var displayName: String { ["赤", "オレンジ", "黄", "緑", "水色", "青", "紫", "ピンク"][rawValue] }
    /// 中心の色相（度）。
    var center: Float { [0, 30, 60, 120, 180, 225, 270, 315][rawValue] }
}

struct HueShift: Codable, Hashable, Sendable {
    var hue = 0.0
    var saturation = 0.0
    var lightness = 0.0
}

struct ColorBalance: Codable, Hashable, Sendable {
    /// 正で赤・緑・青、負でシアン・マゼンタ・黄に寄せる。
    struct Shift: Codable, Hashable, Sendable {
        var red = 0.0
        var green = 0.0
        var blue = 0.0
    }
    var shadows = Shift()
    var midtones = Shift()
    var highlights = Shift()
}

enum ColorRange: Int, CaseIterable, Identifiable, Sendable {
    case red, yellow, green, cyan, blue, magenta, white, neutral, black
    var id: Self { self }
    var displayName: String { ["赤系", "黄系", "緑系", "シアン系", "青系", "マゼンタ系", "白", "グレー", "黒"][rawValue] }
}

/// インクの量の増減。
struct InkShift: Codable, Hashable, Sendable {
    var cyan = 0.0
    var magenta = 0.0
    var yellow = 0.0
    var black = 0.0
}

struct GradientMap: Codable, Hashable, Sendable {
    var isEnabled = false
    var dark = RGBAColor(red: 0.15, green: 0.05, blue: 0.4)
    var light = RGBAColor(red: 1, green: 0.85, blue: 0.4)
    var amount = 1.0
}

struct FilterSettings: Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
        case none, vivid, soft, pastel, cinematic, vintage, mono, sepia, highContrast, comic, manga, sketch, poster, halftone, pixelate
        case stipple, crystal, duotone, sunset, aurora, neon, glow, misprint, glitch, scanlines, thermal, xray, negative, blur, custom
        var id: Self { self }

        var displayName: String {
            switch self {
            case .none: "なし"
            case .mono: "モノクロ"
            case .sepia: "セピア"
            case .vivid: "ビビッド"
            case .soft: "ソフト"
            case .highContrast: "高コントラスト"
            case .cinematic: "シネマ"
            case .vintage: "ビンテージ"
            case .neon: "ネオン"
            case .glow: "グロー"
            case .blur: "ぼかし"
            case .pixelate: "ドット絵"
            case .halftone: "印刷の網点"
            case .custom: "単色"
            case .pastel: "パステル"
            case .comic: "コミック"
            case .manga: "白黒マンガ"
            case .sketch: "線画"
            case .poster: "ポスター"
            case .stipple: "点描"
            case .crystal: "結晶"
            case .duotone: "2色刷り"
            case .sunset: "夕焼け"
            case .aurora: "虹色"
            case .misprint: "色ずれ"
            case .glitch: "グリッチ"
            case .scanlines: "ブラウン管"
            case .thermal: "サーモグラフィー"
            case .xray: "レントゲン"
            case .negative: "ネガ"
            }
        }
    }

    var kind = Kind.none
    var intensity = 1.0
    /// 「単色」で画像全体を染める色。
    var customColor = RGBAColor(red: 0.2, green: 0.45, blue: 0.95)
}
