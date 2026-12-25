import SwiftUI

/// 最近のパック。全体はライブラリで見る。
struct RecentPacks<Route: Hashable>: View {
    let environment: AppEnvironment
    let zoom: Namespace.ID
    /// パックを開くときに、画面の移動に渡す値。
    let route: (UUID) -> Route
    @Environment(LibraryStore.self) private var library
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { router.showLibrary() } label: { ShowAllHeading(title: "最近のパック") }.buttonStyle(.plain).accessibilityLabel("最近のパック、すべて表示")
            .padding(.horizontal, DS.Space.margin)
            SideRow(spacing: DS.Space.l) {
                ForEach(library.recent.prefix(10)) { located in
                NavigationLink(value: route(located.id)) {
                    PackTile(located: located, isPublished: library.publishedIDs.contains(located.id), isSentToWhatsApp: library.whatsAppIDs.contains(located.id))
                }
                .buttonStyle(TileButtonStyle()).dynamicTypeSize(...DynamicTypeSize.xLarge)
                .matchedTransitionSource(id: route(located.id), in: zoom)
                .packActions(located, environment: environment)
                .frame(width: 150)
                }
            }
        }
    }
}
