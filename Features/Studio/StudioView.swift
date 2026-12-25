import ImagePlayground
import SwiftUI

/// 作る場所。始め方、続き、テンプレートの順に並べる。
struct StudioView: View {
    let environment: AppEnvironment
    @Environment(LibraryStore.self) private var library
    @Environment(AppRouter.self) private var router
    @Environment(CreationFlow.self) private var creation
    @Environment(TemplateHistory.self) private var history
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.supportsImagePlayground) private var supportsGenmoji
    @State private var headerHeight = DS.Size.touch
    @State private var projects: [StudioProject]?
    @State private var errorMessage: String?
    @Namespace private var zoom

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.studioPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.xl) {
                    ScreenHeader(height: $headerHeight) { Text("スタジオ").headline(.title) } actions: {
                        Button { creation.createEmptyPack() } label: { OpticalLabel("空のパックを作成", symbol: "folder.badge.plus") }
                    }
                    starters.padding(.horizontal, DS.Space.s)
                    works
                    templates
                    if recentAssets.count > 2 { assets }
                    if !library.recent.isEmpty { RecentPacks(environment: environment, zoom: zoom) { StudioRoute.pack($0) } }
                }
                .padding(.bottom, DS.Space.xl)
            }
            .scrollTargetBehavior(HeaderSnap(distance: headerHeight + DS.Space.l))
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationTitle("スタジオ").navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: StudioRoute.self) { route in
                destination(route).navigationBarShown()
            }
        }
        .tabBarHidden(router.studioPath.last?.hidesTabBar == true)
        .loadsProjects($projects)
        .alert("作成を始められませんでした", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) { Button("OK", role: .cancel) {} } message: { Text(errorMessage ?? "") }
    }

    @ViewBuilder private func destination(_ route: StudioRoute) -> some View {
        switch route {
        case .pack(let id): PackScreen(environment: environment, packID: id).navigationTransition(.zoom(sourceID: route, in: zoom))
        case .template(let id):
            if let template = history.find(id) { TemplateDetailView(template: template).navigationTransition(.zoom(sourceID: id, in: zoom)) }
        case .projects: ProjectsView(onOpenPack: openPack)
        case .templates: TemplatesView(zoom: zoom)
        }
    }

    private func openPack(_ id: UUID) { router.studioPath.append(.pack(id)) }
    private func attempt(_ work: () throws -> Void) { do { try work() } catch { errorMessage = error.localizedDescription } }

    // MARK: 作り始める

    /// いちばん使う始め方だけを、黄色にする。どの段も端まで埋まる数で折り返す。
    private var starters: some View {
        let columns = typeSize.isAccessibilitySize ? 1 : supportsGenmoji ? (verticalSizeClass == .compact ? 6 : 3) : 5
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0, alignment: .top), count: columns), spacing: columns == 1 ? DS.Space.s : DS.Space.l) {
            starter("写真から", "photo.on.rectangle", tint: DS.Palette.signal) { creation.start(.photos) }
            starter("文字から", "textformat") { attempt { try creation.startWithText() } }
            if supportsGenmoji { starter("ジェン文字から", ImagePickSource.genmoji.symbol) { creation.start(.genmoji) } }
            starter("動くスタンプ", "film") { creation.start(.photos, kind: .animation) }
            starter("背景を削除", "person.and.background.dotted") { creation.start(.photos, cutsOut: true) }
            starter("ファイルから", "folder") { creation.start(.files) }
        }
    }

    private func starter(_ title: String, _ symbol: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        let isLarge = typeSize.isAccessibilitySize, side: CGFloat = verticalSizeClass == .compact ? 44 : 60
        let layout = isLarge ? AnyLayout(HStackLayout(spacing: DS.Space.m)) : AnyLayout(VStackLayout(spacing: DS.Space.s))
        return Button(action: action) {
            layout {
                OpticalIcon(symbol).font(.system(size: 22, weight: .medium)).foregroundStyle(tint == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(DS.Palette.ink)).frame(width: side, height: side).pressable(.circle, tint: tint).accessibilityHidden(true)
                Text(title).font(isLarge ? .body : .caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: isLarge ? .leading : .center).contentShape(.rect)
        }
        .buttonStyle(TileButtonStyle())
    }

    // MARK: 作品

    @ViewBuilder private var works: some View {
        if let projects {
            if projects.isEmpty {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    PageHeading("最初のスタンプを作ろう")
                    Text("写真や文字から作成したスタンプが、ここに並びます。").font(.subheadline).foregroundStyle(DS.Palette.captionOnTone)
                }
                .padding(.horizontal, DS.Space.margin)
            } else {
                RecentWorks(projects: projects, onOpenPack: openPack) { router.studioPath.append(.projects) }
            }
        }
    }

    // MARK: テンプレートと素材

    /// お気に入り、最近使ったもの、ほかの順に並べる。
    private var templates: some View {
        var ids = Set<String>()
        let picks = (history.favoriteTemplates + history.recentTemplates + history.all.prefix(60)).filter { ids.insert($0.id).inserted }.prefix(12)
        return VStack(alignment: .leading, spacing: 0) {
            NavigationLink(value: StudioRoute.templates) { ShowAllHeading(title: "テンプレート") }.buttonStyle(.plain).accessibilityLabel("テンプレート、すべて表示").padding(.horizontal, DS.Space.margin)
            SideRow(spacing: DS.Space.m) {
                ForEach(picks) { template in
                NavigationLink(value: StudioRoute.template(template.id)) { TemplateTile(template: template, ratio: 1 / 1.22, isFavorite: history.favorites.contains(template.id)) }
                    .buttonStyle(TileButtonStyle())
                    .matchedTransitionSource(id: template.id, in: zoom)
                    .contextMenu { TemplateFavoriteButton(id: template.id) }
                    .frame(width: 168)
                }
            }
        }
    }

    private var recentAssets: [StudioAsset] { history.recentAssets.compactMap { id in StudioAsset.all.first { $0.id == id } } }

    /// 最近使った素材だけで、新しいスタンプを作り始める。
    private var assets: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeading("最近使った素材").padding(.horizontal, DS.Space.margin)
            SideRow {
                    ForEach(recentAssets) { asset in
                        Button { attempt { creation.start(with: [try asset.file()]) } } label: { AssetImage(asset: asset).frame(width: 60, height: 60).contentShape(.rect) }
                            .buttonStyle(TileButtonStyle()).accessibilityLabel("\(asset.displayName)から作成")
                    }
            }
        }
    }
}
