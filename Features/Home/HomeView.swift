import SwiftUI

enum HomeRoute: Hashable { case pack(UUID), collection(String) }

/// 今日のスタンプと、自分の続きが並ぶ画面。カードを押すと、その場から広がる。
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
        NavigationStack(path: $router.homePath) {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.l) {
                    ScreenHeader(height: $headerHeight) {
                        Text("ホーム").headline(.title)
                    } actions: {
                        Button { router.importRequest = ImportRequest() } label: { OpticalLabel("スタンプを読み込む", symbol: "square.and.arrow.down") }
                        Button { showsSettings = true } label: { OpticalLabel("設定", symbol: "gearshape") }
                    }
                    cards
                }
                .padding(.bottom, DS.Space.xl)
            }
            .scrollTargetBehavior(HeaderSnap(distance: headerHeight + DS.Space.l))
            .background(DS.Palette.background)
            .navigationTitle("ホーム").navigationBarTitleDisplayMode(.inline)
            .toolbarVisibility(.hidden, for: .navigationBar) // 見出しと設定は本文に置き、一緒にスクロールさせる。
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

    /// 絵のカードと、自分のものを交互に並べる。
    @ViewBuilder private var cards: some View {
        let collections = today.compactMap { StickerCollection.find($0) }, drafts = (projects ?? []).filter(\.isDraft), saved = (projects ?? []).filter { !$0.isDraft }
        CollectionCard(collection: collections[0], zoom: zoom)
        // 自分のものが揃ってから、まとめて出す。あとから割り込んで、下がずれるのを防ぐ。
        if projects != nil { others(collections, drafts, saved) }
    }

    @ViewBuilder private func others(_ collections: [StickerCollection], _ drafts: [StudioProject], _ saved: [StudioProject]) -> some View {
        if !drafts.isEmpty { DraftCards(drafts: drafts) { router.homePath = [.pack($0)] } }
        packs
        CollectionCard(collection: collections[1], zoom: zoom)
        if !saved.isEmpty {
            RecentWorks(projects: saved, onOpenPack: { router.homePath = [.pack($0)] }) { router.studioPath = [.projects]; router.tab = .studio }.padding(.vertical, DS.Space.m)
        }
        ForEach(collections.dropFirst(2)) { CollectionCard(collection: $0, zoom: zoom) }
    }

    @ViewBuilder private var packs: some View {
        if library.packs.isEmpty {
            ListCard(title: "LINEやSignalから") { Button("読み込む") { router.importRequest = ImportRequest() }.buttonStyle(CapsuleButtonStyle()) }
        } else {
            ListCard(title: "最近のパック") {
                ForEach(library.recent.prefix(5)) { located in
                    NavigationLink(value: HomeRoute.pack(located.id)) { PackRow(located: located) }
                        .buttonStyle(TileButtonStyle())
                        .matchedTransitionSource(id: HomeRoute.pack(located.id), in: zoom)
                        .packActions(located, environment: environment)
                }
            }
        }
    }
}

private struct PackRow: View {
    let located: LocatedPack

    var body: some View {
        HStack(spacing: DS.Space.m) {
            PackBackdrop(url: located.thumbnailURL)
                .overlay { StickerThumbnail(url: located.coverURL, maxPixel: located.pack.stickers.isEmpty ? nil : 240).padding(6) }
                .frame(width: 60, height: 60).clipShape(.rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 2) {
                Text(located.pack.title).font(.body.weight(.semibold)).lineLimit(1)
                Text(located.metaDescription).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: 0)
            CapsuleLabel { Text("開く") }.accessibilityHidden(true)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// 編集中のもの。1つなら幅いっぱいに、いくつかあれば次の端を見せて横に送る。
private struct DraftCards: View {
    let drafts: [StudioProject]
    let onOpenPack: (UUID) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: DS.Space.m) {
                ForEach(drafts) { draft in
                    ProjectButton(project: draft, onOpenPack: { onOpenPack(draft.pack.id) }) {
                        HStack(spacing: DS.Space.l) {
                            VStack(alignment: .leading, spacing: DS.Space.xs) {
                                Text("編集中").font(.title3.bold())
                                Text(draft.date, format: .relative(presentation: .named)).font(.subheadline).foregroundStyle(.secondary)
                                Spacer(minLength: 0)
                                CapsuleLabel(ink: .primary) { Text("続ける") }
                            }
                            .lineLimit(1)
                            Spacer(minLength: 0)
                            StickerThumbnail(url: draft.pack.stillURL(draft.sticker), maxPixel: 600).frame(width: 132, height: 132).shadow(DS.Shadow.sticker)
                        }
                        .padding(DS.Space.l)
                        .frame(minHeight: 172)
                        .background(PackBackdrop(url: draft.pack.thumbnailURL(draft.sticker)))
                        .clipShape(.rect(cornerRadius: DS.Radius.large))
                    }
                    .containerRelativeFrame(.horizontal) { width, _ in drafts.count == 1 ? width : min(width * 0.88, 420) }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, DS.Space.margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden).scrollClipDisabled()
    }
}
