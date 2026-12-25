import SwiftUI

/// タブの最初の画面の見出し。操作のボタンを、見出しと同じ行の右端に置く。
/// スクロールすると中身と一緒に上がりながらぼけて消え、引っ張ったときはその場に残る。
struct ScreenHeader<Title: View, Actions: View>: View {
    @Binding var height: CGFloat
    @ViewBuilder var title: Title
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: DS.Space.m) {
            title.frame(maxWidth: .infinity, alignment: .leading)
            HeaderActions { actions }
        }
        .padding(.horizontal, DS.Space.margin).padding(.top, DS.Space.s)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .visualEffect { content, proxy in
            let y = proxy.frame(in: .scrollView(axis: .vertical)).minY
            let hidden = min(max(-y / max(proxy.size.height, 1), 0), 1)
            return content.blur(radius: hidden * 8).opacity(1 - hidden).offset(y: -max(y, 0))
        }
    }
}

/// 見出しの右に置く、ボタンの組。
struct HeaderActions<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 0) { content }
            .labelStyle(.iconOnly).font(.title3).foregroundStyle(.primary)
            .menuStyle(.button).buttonStyle(HeaderButtonStyle())
            .glassEffect(.regular.interactive(), in: .capsule)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

private struct HeaderButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(width: DS.Size.touch, height: DS.Size.touch).contentShape(.rect).opacity(configuration.isPressed ? 0.5 : 1)
    }
}

/// 指を離したとき、見出しが途中で止まらないように、出ているか消えているかのどちらかに寄せる。
struct HeaderSnap: ScrollTargetBehavior {
    let distance: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let y = target.rect.minY
        if y > 0, y < distance { target.rect.origin.y = y < distance / 2 ? 0 : distance }
    }
}
