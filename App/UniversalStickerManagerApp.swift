import SwiftUI

@main
struct UniversalStickerManagerApp: App {
    @State private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            RootView(environment: environment)
        }
    }
}

struct ImportRequest: Identifiable {
    let id = UUID()
    var text: String?
}

struct RootView: View {
    let environment: AppEnvironment
    @State private var router = AppRouter()
    @State private var creation = CreationFlow()
    @State private var templates = TemplateHistory()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $router.selection) {
            Tab(AppRouter.Tab.home.title, systemImage: "house", value: AppRouter.Tab.home) { HomeView(environment: environment).background { AppearanceReporter { router.tabAppeared(.home) } } }
            Tab(AppRouter.Tab.studio.title, systemImage: "paintbrush.pointed", value: AppRouter.Tab.studio) { StudioView(environment: environment).background { AppearanceReporter { router.tabAppeared(.studio) } } }
            Tab(AppRouter.Tab.library.title, systemImage: "square.grid.2x2", value: AppRouter.Tab.library) { LibraryView(environment: environment).background { AppearanceReporter { router.tabAppeared(.library) } } }
        }
        .tabBarMinimizeBehavior(.never) // スクロールしても形を変えない。
        .creationFlow(creation, environment: environment, router: router)
        .environment(environment.library)
        .environment(router)
        .environment(creation)
        .environment(templates)
        .environment(environment.faces)
        .environment(\.studioRepository, environment.studio)
        .task {
            await TemporaryFiles.removeLeftovers()
            await environment.faces.load()
            await environment.library.reload()
            await environment.library.syncEditedPacks() // 編集の直後にアプリが終了していた場合に備える。
        }
        .sheet(item: $router.importRequest, onDismiss: receive) { request in
            ImportView(environment: environment, initialText: request.text) { router.open($0, in: .library) }
                .environment(environment.library)
                .id(request.id)
        }
        .alert("問題が発生しました", isPresented: Binding(
            get: { environment.library.errorMessage != nil && router.importRequest == nil },
            set: { if !$0 { environment.library.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(environment.library.errorMessage ?? "") }
        .onAppear { Preferences.shared.applyAppearance() }
        .onOpenURL(perform: open)
        .onChange(of: scenePhase, initial: true) { receive() }
        .onChange(of: creation.isBusy) { receive() }
    }

    /// 預かったリンクの読み込みを始める。読み込みや編集の途中なら、終わってから始める。
    private func receive() {
        guard scenePhase == .active, router.importRequest == nil, !creation.isBusy, let text = environment.inbox.take() else { return }
        router.importRequest = ImportRequest(text: text)
    }

    /// universalstickermanager://import?url=<エンコード済みの共有リンク>
    private func open(_ url: URL) {
        guard url.scheme == "universalstickermanager", url.host() == "import",
              let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value,
              (try? StickerLink.parse(value)) != nil else { return }
        do { try environment.inbox.put(value) } catch { environment.library.errorMessage = error.localizedDescription }
        receive()
    }
}
