import SwiftUI

enum HomeRoute: Hashable { case pack(UUID), collection(String) }

/// 開いた瞬間に、今日のおすすめと自分の続きが見える場所。どれも1回押せば開く。
struct HomeView: View {
    let environment: AppEnvironment
    @Environment(LibraryStore.self) private var library
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var today = StickerCollection.today()
    @State private var projects: [StudioProject]?
    @State private var showsSettings = false
    @State private var headerHeight = DS.Size.touch
    @Namespace private var zoom

    var body: some View {
        @Bindable var router = router
        let collections = today.compactMap { StickerCollection.find($0) }
        NavigationStack(path: $router.homePath) {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.xl) {
                    ScreenHeader(height: $headerHeight) { Text("ホーム").headline(.title) } actions: {
                        Button { router.importRequest = ImportRequest() } label: { OpticalLabel("スタンプを読み込む", symbol: "square.and.arrow.down") }
                        Button { showsSettings = true } label: { OpticalLabel("設定", symbol: "gearshape") }
                    }
                    CollectionShelf(collections: collections, zoom: zoom).padding(.top, -DS.Space.l)
                    if let projects, !projects.isEmpty {
                        RecentWorks(projects: projects, onOpenPack: { router.homePath = [.pack($0)] }) { router.studioPath = [.projects]; router.tab = .studio }
                    }
                    if library.isLoaded { packs }
                }
                .padding(.bottom, DS.Space.xl)
            }
            .scrollTargetBehavior(HeaderSnap(distance: headerHeight + DS.Space.l))
            .navigationTitle("ホーム").navigationBarTitleDisplayMode(.inline)
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .pack(let id): PackScreen(environment: environment, packID: id).navigationTransition(.zoom(sourceID: route, in: zoom)).navigationBarShown()
                case .collection(let id): if let collection = StickerCollection.find(id) { CollectionScreen(collection: collection).navigationTransition(.zoom(sourceID: route, in: zoom)) }
                }
            }
            .sheet(isPresented: $showsSettings) { SettingsView(environment: environment) }
        }
        .tabBarHidden(!router.homePath.isEmpty)
        .loadsProjects($projects)
        .onAppear { library.refreshPublished() }
        .onChange(of: scenePhase) { if scenePhase == .active { today = StickerCollection.today() } }
    }

    @ViewBuilder private var packs: some View {
        if library.packs.isEmpty {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                PageHeading("LINEやSignalから")
                Button("スタンプを読み込む") { router.importRequest = ImportRequest() }.buttonStyle(.glass).controlSize(.large).buttonBorderShape(.capsule)
            }
            .padding(.horizontal, DS.Space.margin)
        } else {
            RecentPacks(environment: environment, zoom: zoom) { HomeRoute.pack($0) }
        }
    }
}
