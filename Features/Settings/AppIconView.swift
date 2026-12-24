import SwiftUI

/// 選べるアプリアイコン。絵は `Resources/AppIcon○○.icon`（`scripts/make-app-icons.py` で作る）。
/// rawValueはシステムに渡す名前なので、変えない。
enum AppIcon: String, CaseIterable, Identifiable {
    case yellow = "AppIcon", red = "AppIconRed", pink = "AppIconPink", purple = "AppIconPurple"
    case blue = "AppIconBlue", green = "AppIconGreen", white = "AppIconWhite", black = "AppIconBlack"
    case heart = "AppIconHeart", cat = "AppIconCat", book = "AppIconBook", hologram = "AppIconHologram"

    static let colors: [AppIcon] = [.yellow, .red, .pink, .purple, .blue, .green, .white, .black]
    static let designs: [AppIcon] = [.heart, .cat, .book, .hologram]

    var id: Self { self }
    var preview: String { rawValue + "Preview" }
    /// 標準のアイコンは、システムではnilで表す。
    var alternateName: String? { self == .yellow ? nil : rawValue }

    var name: String {
        switch self {
        case .yellow: "イエロー"
        case .red: "レッド"
        case .pink: "ピンク"
        case .purple: "パープル"
        case .blue: "ブルー"
        case .green: "グリーン"
        case .white: "ホワイト"
        case .black: "ブラック"
        case .heart: "ハート"
        case .cat: "ネコ"
        case .book: "シール帳"
        case .hologram: "ホログラム"
        }
    }

    /// いまホーム画面に出ているもの。アプリ側には保存せず、いつもシステムに聞く。
    @MainActor static var current: AppIcon { UIApplication.shared.alternateIconName.flatMap(AppIcon.init) ?? .yellow }
}

struct AppIconView: View {
    @Binding var icon: AppIcon
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                section("色", AppIcon.colors)
                section("デザイン", AppIcon.designs)
            }
            .padding(DS.Space.margin)
        }
        .navigationTitle("アプリアイコン")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: icon)
        .alert("アイコンを変更できませんでした", isPresented: Binding { error != nil } set: { if !$0 { error = nil } }) {} message: { Text(error ?? "") }
    }

    private func section(_ title: String, _ icons: [AppIcon]) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: DS.Space.s, alignment: .top)], spacing: DS.Space.l) {
                ForEach(icons, content: tile)
            }
        }
    }

    private func tile(_ item: AppIcon) -> some View {
        Button { Task { await select(item) } } label: {
            VStack(spacing: DS.Space.s) {
                Image(item.preview).resizable().frame(width: 64, height: 64)
                    .padding(5)
                    .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(DS.Palette.active, lineWidth: 3).opacity(item == icon ? 1 : 0) }
                Text(item.name).font(.caption).foregroundStyle(.primary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel(item.name)
        .accessibilityAddTraits(item == icon ? .isSelected : [])
    }

    private func select(_ item: AppIcon) async {
        guard item != icon else { return }
        let previous = icon
        icon = item // 印は押した瞬間に移す。
        do { try await UIApplication.shared.setAlternateIconName(item.alternateName) } catch {
            icon = previous
            self.error = error.localizedDescription
        }
    }
}
