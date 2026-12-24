import SwiftUI

/// 最近のパック。横に並べ、全体はライブラリで見る。
struct RecentPacks<Route: Hashable>: View {
    let environment: AppEnvironment
    let zoom: Namespace.ID
    /// パックを開くときに、画面の移動に渡す値。
    let route: (UUID) -> Route
    @Environment(LibraryStore.self) private var library
    @Environment(AppRouter.self) private var router

    var body: some View {
        if !library.recent.isEmpty {
            PageSection(title: "最近のパック") {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: DS.Grid.wideGap) {
                        ForEach(library.recent) { located in
                            NavigationLink(value: route(located.id)) {
                                PackTile(located: located, isPublished: library.publishedIDs.contains(located.id), isSentToWhatsApp: library.whatsAppIDs.contains(located.id))
                            }
                            .buttonStyle(TileButtonStyle())
                            .matchedTransitionSource(id: located.id, in: zoom)
                            .packActions(located, environment: environment)
                            .frame(width: 150)
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, DS.Space.margin, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden)
            } trailing: {
                Button { router.showLibrary() } label: { ShowAllLabel() }.accessibilityLabel("パックをすべて表示")
            }
        }
    }
}
