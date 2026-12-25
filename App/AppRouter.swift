import Observation
import SwiftUI

enum StudioRoute: Hashable {
    case pack(UUID), template(String), projects, templates

    /// 下に操作のボタンを置く画面。タブバーと重ならないようにする。
    var hidesTabBar: Bool {
        switch self {
        case .pack, .template: true
        case .projects, .templates: false
        }
    }
}

extension View {
    /// NavigationStackの外側に付ける。開いた画面の側で隠すと、戻る動きが終わりきるまでタブバーが出てこない。
    func tabBarHidden(_ isHidden: Bool) -> some View { toolbarVisibility(isHidden ? .hidden : .visible, for: .tabBar) }

    /// 一覧から開いた画面に付ける。拡大して開いた画面を、指で引いて途中でやめると、
    /// 上のバーが「表示中」の扱いのまま透明で残り、戻るボタンが消える（iOS 27で確認）。画面が戻ったときに出し直す。
    func navigationBarShown() -> some View { background { NavigationBarRestorer().accessibilityHidden(true) } }
}

/// 画面の切り替えが終わって、実際に表示されたことを知らせる。onAppearは切り替えの途中で呼ばれる。
struct AppearanceReporter: UIViewControllerRepresentable {
    let onAppear: () -> Void

    final class Controller: UIViewController {
        var onAppear: () -> Void = {}

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            onAppear()
        }
    }

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) { controller.onAppear = onAppear }
}

private struct NavigationBarRestorer: UIViewControllerRepresentable {
    final class Controller: UIViewController {
        private var showsTabBarEarly = false

        /// 開く動きの途中で引いて戻すと、動きが止まるまで1秒ほど、上のボタンが残りタブバーも出ない。指を離した時点で切り替える。
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            guard let navigation = navigationController, let coordinator = transitionCoordinator, !coordinator.isInteractive else { return }
            coordinator.notifyWhenInteractionChanges { [weak self] context in
                let isReturning = context.isCancelled && !context.isInteractive
                MainActor.assumeIsolated {
                    self?.showTabBar(isReturning, in: navigation.tabBarController)
                    UIView.animate(withDuration: 0.2) { navigation.navigationBar.alpha = isReturning ? 0 : 1 }
                }
            }
            coordinator.animate(alongsideTransition: nil) { context in
                let isCancelled = context.isCancelled
                MainActor.assumeIsolated { if isCancelled { Task { navigation.navigationBar.alpha = 1 } } }
            }
        }

        /// 動きが止まったあとは、`tabBarHidden`が改めて決める。
        private func showTabBar(_ shows: Bool, in controller: UITabBarController?) {
            guard let controller, shows ? controller.isTabBarHidden : showsTabBarEarly else { return }
            showsTabBarEarly = shows
            controller.setTabBarHidden(!shows, animated: true)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let navigation = navigationController, navigation.navigationBar.alpha == 0 else { return }
            navigation.setNavigationBarHidden(true, animated: false)
            navigation.setNavigationBarHidden(false, animated: false)
            navigation.navigationBar.alpha = 1
        }
    }

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}
}

/// タブと画面の移動。別のタブの画面を開くときに使う。
@MainActor @Observable
final class AppRouter {
    enum Tab: String, CaseIterable, Hashable {
        case home, studio, library
        var title: String { switch self { case .home: "ホーム"; case .studio: "スタジオ"; case .library: "ライブラリ" } }
    }

    var tab = Preferences.shared.startTab
    var homePath: [HomeRoute] = []
    var studioPath: [StudioRoute] = []
    var libraryPath: [UUID] = []
    var importRequest: ImportRequest?
    var libraryFilter = LibraryFilter.all
    private var pending: UUID?

    /// タブバーの選択。開いているタブをもう一度押したときは、そのタブの最初に戻る。
    var selection: Tab {
        get { tab }
        set {
            guard newValue == tab else { tab = newValue; return }
            switch tab { case .home: homePath = []; case .studio: studioPath = []; case .library: libraryPath = [] }
        }
    }

    /// ライブラリの一覧を、絞り込まずに開く。
    func showLibrary() {
        (libraryPath, libraryFilter, tab) = ([], .all, .library)
    }

    /// 別のタブのパックを開く。タブの切り替えと同時に開くと、開く動きが終わらない扱いになり、
    /// 指で引いて戻れなくなったり、タブバーが遅れて出たりする。切り替え先が表示されてから開く。
    func open(_ pack: UUID, in tab: Tab) {
        if self.tab == tab { push(pack) } else { (pending, self.tab) = (pack, tab) }
    }

    /// タブが表示されたときに呼ぶ。
    func tabAppeared(_ tab: Tab) {
        guard tab == self.tab, let pack = pending else { return }
        pending = nil
        push(pack)
    }

    private func push(_ pack: UUID) {
        switch tab {
        case .home: homePath = [.pack(pack)]
        case .studio: studioPath = [.pack(pack)]
        case .library: libraryPath = [pack]
        }
    }
}

/// ホームとスタジオでパックを開く。自作のパックは、そのまま編集できる画面にする。ライブラリでは、どのパックも`PackDetailView`で見る。
struct PackScreen: View {
    let environment: AppEnvironment
    let packID: UUID
    @Environment(LibraryStore.self) private var library

    var body: some View {
        if library.pack(packID)?.pack.source.isEditable == true {
            PackEditorView(environment: environment, packID: packID)
        } else {
            PackDetailView(environment: environment, packID: packID)
        }
    }
}
