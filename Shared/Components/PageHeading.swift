import SwiftUI

/// 区切りの見出し。右側に操作を置ける。
struct PageHeading<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).headline(.section).lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: DS.Space.s)
            trailing
        }
        .frame(minHeight: DS.Size.touch)
    }
}

extension PageHeading where Trailing == EmptyView {
    init(_ title: String) { self.init(title: title) { EmptyView() } }
}

/// 押すと全体の一覧へ移る見出し。純正アプリと同じく、題名の横に矢印を付ける。
struct ShowAllHeading: View {
    let title: String

    var body: some View {
        HStack(spacing: DS.Space.xs + 2) {
            Text(title).headline(.section).lineLimit(1).minimumScaleFactor(0.6)
            Image(systemName: "chevron.right").font(.headline).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: DS.Size.touch, alignment: .leading).foregroundStyle(Color.primary).contentShape(.rect)
    }
}
