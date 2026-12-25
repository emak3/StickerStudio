import SwiftUI

/// 見た目に関する値をまとめる。画面ごとに数値を直接書かない。
enum DS {
    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 20
        static let xl: CGFloat = 32
        /// 大きな区切り。
        static let section: CGFloat = 48
        /// 画面の左右の余白。
        static let margin: CGFloat = 20
    }

    enum Radius {
        /// 絵の見本。Appleミュージックのジャケットのように、小さく丸める。
        static let art: CGFloat = 9
        static let small: CGFloat = 10
        /// ホームのカード。
        static let card: CGFloat = 14
        static let medium: CGFloat = 18
        static let large: CGFloat = 28
    }

    enum Size {
        /// 指で押せる最小の大きさ。
        static let touch: CGFloat = 44
        static let button: CGFloat = 50
    }

    enum Grid {
        static let gap: CGFloat = 12
        static let wideGap: CGFloat = 16
    }

    enum Palette {
        /// 作る操作と編集画面だけに使う「シールの黄」。上に載せる文字は必ず `ink` にする。
        static let signal = Color(red: 1, green: 0.83, blue: 0.04)
        static let ink = Color(red: 0.06, green: 0.06, blue: 0.07)
        /// パックの色の面に載せる、補足の文字。secondaryでは薄くて読みにくい。
        static let captionOnTone = Color.primary.opacity(0.75)
        static let background = Color(uiColor: .systemBackground)
        /// 白い一覧のカード。
        static let card = Color(uiColor: .secondarySystemGroupedBackground)
        static let quiet = Color(uiColor: .secondarySystemBackground)
        /// 編集画面の地。画像の色に影響しない、無彩色にする。
        static let studio = Color(uiColor: UIColor { UIColor(white: $0.userInterfaceStyle == .dark ? 0.09 : 0.92, alpha: 1) })
        /// 選択中を示す色。システムの標準に合わせる。
        static let active = Color(uiColor: .systemBlue)
        static let checkerLight = Color(white: 1)
        static let checkerDark = Color(white: 0.89)
    }

    /// 「視差効果を減らす」がオンのときは、弾まない短い動きにする。
    @MainActor enum Motion {
        static var panel: Animation { isReduced ? calm : .spring(duration: 0.38, bounce: 0.16) }
        /// 1枚のガラスが形を変えるとき。弾まず、なめらかに伸び縮みする。
        static var morph: Animation { isReduced ? calm : .smooth(duration: 0.42) }
        static var quick: Animation { isReduced ? calm : .spring(duration: 0.25, bounce: 0.1) }
        private static let calm = Animation.easeOut(duration: 0.2)
        private static var isReduced: Bool { UIAccessibility.isReduceMotionEnabled }
    }

    /// 画像そのものと、ホームのカードが浮いて見えるときだけ使う影。
    struct Shadow {
        let color: Color, radius: CGFloat, y: CGFloat
        static let sticker = Shadow(color: .black.opacity(0.22), radius: 12, y: 6)
        /// 並べたシール。白い縁が、白い地の上でも見えるようにする。
        static let cut = Shadow(color: .black.opacity(0.2), radius: 5, y: 2)
        /// 棚に置いた手帳。
        static let book = Shadow(color: .black.opacity(0.24), radius: 9, y: 6)
        /// ホームのカード。
        static let card = Shadow(color: .black.opacity(0.16), radius: 16, y: 10)
    }
}

/// 見出しの段階。システムの書体を使い、文字サイズの設定に合わせる。手で書いた文字は、紙やラベルの上だけに使う。
struct HeadlineStyle: ViewModifier {
    enum Level {
        case title, section
        var font: Font { switch self { case .title: .largeTitle.bold(); case .section: .title3.bold() } }
    }

    let level: Level

    func body(content: Content) -> some View {
        // もともと大きい見出しは、特大の文字サイズでも1行に数文字は入る大きさに抑える。
        content.font(level.font).dynamicTypeSize(...DynamicTypeSize.accessibility2).accessibilityAddTraits(.isHeader)
    }
}

extension View {
    func headline(_ level: HeadlineStyle.Level) -> some View { modifier(HeadlineStyle(level: level)) }
    func shadow(_ value: DS.Shadow) -> some View { shadow(color: value.color, radius: value.radius, y: value.y) }
}

extension View {
    /// 画面でいちばん大事な「作成」のボタン。
    func createButton() -> some View { buttonStyle(.glassProminent).tint(DS.Palette.signal).foregroundStyle(DS.Palette.ink) }
}

/// 画像のタイル。押したことが分かるよう、少しだけ縮む。
struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1).animation(DS.Motion.quick, value: configuration.isPressed)
    }
}

extension ExportPlatform {
    /// 書き出し先を見分けるための色。
    var color: Color { switch self { case .iMessage: Color(uiColor: .systemBlue); case .whatsApp: Color(uiColor: .systemGreen) } }
    /// 白い文字を載せても読める濃さの色。
    var fill: Color { switch self { case .iMessage: Color(red: 0, green: 0.4, blue: 0.9); case .whatsApp: Color(red: 0.03, green: 0.47, blue: 0.24) } }
}
