import Observation
import SwiftUI

/// 手帳の見た目と、操作の好み。変えるとすぐに、開いている画面すべてに反映する。
/// rawValueは保存に使うので、変えない。
@MainActor @Observable
final class Preferences {
    static let shared = Preferences()

    // 手帳
    var paper: PaperColor { didSet { save(paper.rawValue, "notebookPaper") } }
    var ruling: PageRuling { didSet { save(ruling.rawValue, "notebookRuling") } }
    var ring: RingMetal { didSet { save(ring.rawValue, "notebookRing") } }
    var lettering: NotebookFont { didSet { save(lettering.rawValue, "notebookFont") } }
    var opensCover: Bool { didSet { save(opensCover, "notebookOpensCover") } }
    // 表示
    var appearance: AppAppearance { didSet { save(appearance.rawValue, "appearance"); applyAppearance() } }
    var startTab: AppRouter.Tab { didSet { save(startTab.rawValue, "startTab") } }
    var bookSize: BookSize { didSet { save(bookSize.rawValue, "libraryBookSize") } }
    // 操作
    var playsStickers: Bool { didSet { save(playsStickers, "playsStickers") } }
    var vibrates: Bool { didSet { save(vibrates, "vibrates") } }
    // 作成
    var desk: EditorDesk { didSet { save(desk.rawValue, "editorDesk") } }
    var snaps: Bool { didSet { save(snaps, "editorSnaps") } }
    var peelsAfterSaving: Bool { didSet { save(peelsAfterSaving, "peelsAfterSaving") } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func pick<Value: RawRepresentable>(_ key: String, _ fallback: Value) -> Value where Value.RawValue == String { defaults.string(forKey: key).flatMap { Value(rawValue: $0) } ?? fallback }
        func flag(_ key: String) -> Bool { defaults.object(forKey: key) as? Bool ?? true }
        paper = pick("notebookPaper", .white)
        ruling = pick("notebookRuling", .dots)
        ring = pick("notebookRing", .silver)
        lettering = pick("notebookFont", .marker)
        opensCover = flag("notebookOpensCover")
        appearance = pick("appearance", .system)
        startTab = pick("startTab", .home)
        bookSize = pick("libraryBookSize", .large)
        playsStickers = flag("playsStickers")
        vibrates = flag("vibrates")
        desk = pick("editorDesk", .mat)
        snaps = flag("editorSnaps")
        peelsAfterSaving = flag("peelsAfterSaving")
    }

    func reset() {
        (paper, ruling, ring, lettering, opensCover) = (.white, .dots, .silver, .marker, true)
        (appearance, startTab, bookSize, playsStickers, vibrates) = (.system, .home, .large, true, true)
        (desk, snaps, peelsAfterSaving) = (.mat, true, true)
    }

    /// 開いているシートも含めて、画面全体の明るさを切り替える。
    func applyAppearance() {
        let style: UIUserInterfaceStyle = switch appearance { case .system: .unspecified; case .light: .light; case .dark: .dark }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { for window in scene.windows { window.overrideUserInterfaceStyle = style } }
    }

    private func save(_ value: Any, _ key: String) { defaults.set(value, forKey: key) }
}

/// 紙の色。どれも、黒い文字が読める濃さにする。暗い画面では、同じ色みの黒い紙になる。
enum PaperColor: String, CaseIterable, Identifiable {
    case white, cream, pink, blue, green, craft
    var id: Self { self }

    var name: String {
        switch self {
        case .cream: "クリーム"
        case .white: "ホワイト"
        case .pink: "ピンク"
        case .blue: "ブルー"
        case .green: "グリーン"
        case .craft: "クラフト"
        }
    }

    typealias Shade = (Double, Double, Double)
    var light: Shade {
        switch self {
        case .cream: (0.985, 0.975, 0.95)
        case .white: (0.995, 0.995, 0.995)
        case .pink: (0.995, 0.94, 0.95)
        case .blue: (0.93, 0.965, 0.99)
        case .green: (0.94, 0.975, 0.93)
        case .craft: (0.89, 0.81, 0.69)
        }
    }

    var dark: Shade {
        switch self {
        case .cream: (0.17, 0.165, 0.16)
        case .white: (0.15, 0.15, 0.155)
        case .pink: (0.20, 0.15, 0.16)
        case .blue: (0.13, 0.16, 0.20)
        case .green: (0.14, 0.175, 0.145)
        case .craft: (0.22, 0.18, 0.13)
        }
    }
}

/// 紙に印刷した罫線。
enum PageRuling: String, CaseIterable, Identifiable {
    case dots, grid, lines, plain
    var id: Self { self }
    var name: String { switch self { case .dots: "ドット"; case .grid: "方眼"; case .lines: "横罫"; case .plain: "無地" } }
}

/// リングの金属。
enum RingMetal: String, CaseIterable, Identifiable {
    case silver, gold, rose, black
    var id: Self { self }
    var name: String { switch self { case .silver: "シルバー"; case .gold: "ゴールド"; case .rose: "ピンクゴールド"; case .black: "ブラック" } }

    /// 上から下への、光の当たり方。
    var colors: [Color] {
        let light = [0.97, 0.78, 0.5, 0.82, 0.62]
        return switch self {
        case .silver: light.map { Color(white: $0) }
        case .gold: light.map { Color(red: min(1, $0 * 1.05), green: $0 * 0.84, blue: $0 * 0.46) }
        case .rose: light.map { Color(red: min(1, $0 * 1.03), green: $0 * 0.76, blue: $0 * 0.70) }
        case .black: [0.55, 0.3, 0.13, 0.32, 0.18].map { Color(white: $0) }
        }
    }
}

/// 紙やラベルに書く文字。
enum NotebookFont: String, CaseIterable, Identifiable {
    case marker, pencil, round, system
    var id: Self { self }
    var name: String { switch self { case .marker: "油性マジック"; case .pencil: "よもぎ"; case .round: "はちまるポップ"; case .system: "システム" } }
    fileprivate var file: String? { switch self { case .marker: "YuseiMagic-Regular"; case .pencil: "Yomogi-Regular"; case .round: "HachiMaruPop-Regular"; case .system: nil } }

    func font(_ size: CGFloat, _ style: Font.TextStyle) -> Font { file.map { .custom($0, size: size, relativeTo: style) } ?? .system(style).bold() }
}

extension Font {
    /// 手帳に書いた文字。紙やラベルの上だけに使い、長い文には使わない。
    @MainActor static func notebook(_ style: Font.TextStyle) -> Font {
        let size: CGFloat = switch style { case .largeTitle: 34; case .title: 28; case .title2: 22; case .title3: 20; case .subheadline: 15; case .footnote: 13; case .caption: 12; default: 17 }
        return Preferences.shared.lettering.font(size, style)
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: Self { self }
    var name: String { switch self { case .system: "自動"; case .light: "ライト"; case .dark: "ダーク" } }
}

/// ライブラリの棚に並べる、手帳の大きさ。
enum BookSize: String, CaseIterable, Identifiable {
    case large, small
    var id: Self { self }
    var name: String { switch self { case .large: "大"; case .small: "小" } }
    var width: CGFloat { switch self { case .large: 150; case .small: 96 } }
}

/// 編集画面で、画像の下に敷くもの。
enum EditorDesk: String, CaseIterable, Identifiable {
    case mat, image, plain
    var id: Self { self }
    var name: String { switch self { case .mat: "カッティングマット"; case .image: "画像の色"; case .plain: "無地" } }
}

// MARK: 振動

extension View {
    /// 触った手応え。設定の「振動」がオフなら鳴らさない。画面では、システムの `sensoryFeedback` ではなくこれを使う。
    func feedback<Trigger: Equatable>(_ kind: SensoryFeedback, trigger: Trigger, when condition: @escaping (Trigger, Trigger) -> Bool = { _, _ in true }) -> some View {
        sensoryFeedback(trigger: trigger) { old, new in Preferences.shared.vibrates && condition(old, new) ? kind : nil }
    }
}

extension UIImpactFeedbackGenerator {
    /// 設定の「振動」がオンのときだけ鳴らす。
    func tap(_ intensity: CGFloat = 1) { if Preferences.shared.vibrates { impactOccurred(intensity: intensity) } }
}
