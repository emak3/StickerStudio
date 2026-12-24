import SwiftUI

/// 保存したスタンプを眺め、探し、整理する場所。
struct LibraryView: View {
    let environment: AppEnvironment
    @Environment(LibraryStore.self) private var library
    @Environment(AppRouter.self) private var router
    @Environment(CreationFlow.self) private var creation
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("librarySort") private var sort = LibrarySort.manual
    @AppStorage("libraryShowsStickers") private var showsStickers = false
    @State private var detail: StickerSelection?
    @State private var query = ""
    @State private var pendingDeletion: LocatedPack?
    @State private var exporting: ExportRequest?
    @State private var copiedCount = 0
    @State private var isSelecting = false
    @State private var confirmsDeletion = false
    @State private var selection: Set<UUID> = []
    @State private var headerHeight = DS.Size.touch
    @FocusState private var isSearching: Bool
    @Namespace private var zoom

    private var search: LibraryQuery {
        LibraryQuery(text: query, filter: router.libraryFilter, sort: sort, published: library.publishedIDs, unexported: Set(library.unexported.map(\.id)))
    }

    private var canReorder: Bool { sort == .manual && router.libraryFilter == .all && query.isEmpty && !isSelecting }

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.libraryPath) {
            Group { if library.packs.isEmpty && library.isLoaded { emptyPage } else { list } }
                .background(DS.Palette.background)
                .navigationTitle("ライブラリ").navigationBarTitleDisplayMode(.inline)
                .toolbar { if isSelecting { selectionBar } }
                .toolbarVisibility(.hidden, for: .navigationBar)
                .linkCopiedFeedback(trigger: copiedCount)
                .navigationDestination(for: UUID.self) { PackDetailView(environment: environment, packID: $0).navigationTransition(.zoom(sourceID: $0, in: zoom)).navigationBarShown() }
                .stickerDetail($detail)
                .sheet(item: $exporting, onDismiss: library.refreshPublished) { ExportSheet(environment: environment, request: $0) }
        }
        .tabBarHidden(isSelecting || !router.libraryPath.isEmpty)
        .sensoryFeedback(.selection, trigger: selection)
    }

    /// 見出しは時計などを避けるためにスクロールする面に置く。
    private var emptyPage: some View {
        ScrollView {
            VStack(spacing: 0) { header; empty.containerRelativeFrame(.vertical) { height, _ in height * 0.75 } }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("スタンプはまだありません", systemImage: "face.smiling")
        } description: {
            Text("写真から作成するか、LINEやSignalのスタンプを読み込めます。")
        } actions: {
            Button("写真から作成") { creation.start(.photos) }.createButton().controlSize(.large).buttonBorderShape(.capsule)
            Button("スタンプを読み込む") { router.importRequest = ImportRequest() }.frame(minHeight: DS.Size.touch)
        }
    }

    // MARK: 見出しと検索

    private var header: some View {
        ScreenHeader(height: $headerHeight) {
            Text(isSelecting ? "\(selection.count)個を選択中" : "ライブラリ").headline(.title).lineLimit(1).minimumScaleFactor(0.6)
        } actions: {
            if isSelecting {
                Button(action: endSelection) { OpticalLabel("完了", symbol: "checkmark") }
            } else {
                if !library.packs.isEmpty { optionsMenu }
                Button { router.importRequest = ImportRequest() } label: { OpticalLabel("スタンプを読み込む", symbol: "square.and.arrow.down") }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: DS.Space.m) {
            HStack(spacing: DS.Space.s) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("パック 作者 スタンプの名前", text: $query).focused($isSearching).submitLabel(.search).autocorrectionDisabled()
                    .accessibilityAddTraits(.isSearchField)
                if !query.isEmpty {
                    Button("検索文字を消去", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly).foregroundStyle(.secondary).frame(width: DS.Size.touch, height: DS.Size.touch).padding(.trailing, -DS.Space.m)
                }
            }
            .padding(.horizontal, DS.Space.m).frame(minHeight: DS.Size.touch)
            .pressable()
            .contentShape(.capsule).onTapGesture { isSearching = true }
            if isSearching { Button("キャンセル") { query = ""; isSearching = false }.frame(minHeight: DS.Size.touch) }
        }
        .animation(DS.Motion.quick, value: isSearching)
    }

    // MARK: 一覧

    private var list: some View {
        let packs = search.packs(library.packs), groups = showsStickers ? search.stickers(library.packs) : []
        return ScrollView {
            VStack(spacing: DS.Space.l) {
                header
                if !isSelecting { controls }
                if library.isLoaded, showsStickers && !isSelecting ? groups.isEmpty : packs.isEmpty { noResults } else if showsStickers && !isSelecting { stickerGrid(groups) } else { packGrid(packs) }
            }
            .padding(.bottom, DS.Space.xl)
        }
        .scrollTargetBehavior(HeaderSnap(distance: headerHeight + DS.Space.l))
        .scrollDismissesKeyboard(.immediately)
    }

    /// 文字を大きくしても検索欄に重ならないよう、一覧と同じ場所に置く。
    @ViewBuilder private var noResults: some View {
        if query.trimmed.isEmpty { ContentUnavailableView("該当するスタンプがありません", systemImage: "line.3.horizontal.decrease").padding(.top, DS.Space.section) } else {
            ContentUnavailableView.search(text: query).padding(.top, DS.Space.section)
        }
    }

    /// 検索と、見る単位の切り替え。絞り込んでいるときだけ、その条件を出す。
    private var controls: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            searchField
            Picker("表示", selection: $showsStickers) { Text("パック").tag(false); Text("スタンプ").tag(true) }.pickerStyle(.segmented)
            if router.libraryFilter != .all {
                Button { withAnimation(DS.Motion.quick) { router.libraryFilter = .all } } label: {
                    HStack(spacing: DS.Space.s) { Text(router.libraryFilter.rawValue); Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                        .font(.subheadline.weight(.medium)).padding(.horizontal, DS.Space.m).frame(minHeight: 34).pressable()
                        .frame(minHeight: DS.Size.touch).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel("絞り込みを解除、\(router.libraryFilter.rawValue)")
            }
        }
        .padding(.horizontal, DS.Space.margin)
    }

    private func packGrid(_ packs: [LocatedPack]) -> some View {
        LazyVGrid(columns: [GridItem(typeSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 160, maximum: 260), spacing: DS.Grid.wideGap, alignment: .top)], spacing: DS.Space.l) {
            ReorderableForEach(items: packs) { tile($0) }
        }
        .reorders(LocatedPack.self, isEnabled: canReorder) { ids, target in reorder(library.packs.map(\.id).moving(ids, before: target)) }
        .animation(DS.Motion.panel, value: packs.map(\.id))
        .padding(.horizontal, DS.Space.margin)
    }

    /// すべてのスタンプを、パックごとに詰めて並べる。名前などは出さず、画像だけを見せる。
    private func stickerGrid(_ groups: [(pack: LocatedPack, stickers: [Sticker])]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 104 : 76, maximum: 130), spacing: DS.Grid.denseGap)], spacing: DS.Grid.denseGap) {
            ForEach(groups, id: \.pack.id) { group in
                Section {
                    ForEach(group.stickers) { StickerCell(sticker: $0, located: group.pack, detail: $detail) { router.libraryPath = [group.pack.id] } }
                } header: {
                    NavigationLink(value: group.pack.id) {
                        HStack(spacing: DS.Space.xs) {
                            Text(group.pack.pack.title).font(.headline).lineLimit(1)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
                            Spacer(minLength: DS.Space.s)
                            Text("\(group.stickers.count)個").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .frame(minHeight: DS.Size.touch).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(.isHeader)
                }
            }
        }
        .padding(.horizontal, DS.Space.margin)
    }

    @ViewBuilder private func tile(_ located: LocatedPack) -> some View {
        let tile = PackTile(located: located, isPublished: library.publishedIDs.contains(located.id), isSentToWhatsApp: library.whatsAppIDs.contains(located.id),
                            isSelected: isSelecting ? selection.contains(located.id) : nil)
        if isSelecting {
            Button { selection.formSymmetricDifference([located.id]) } label: { tile }.buttonStyle(TileButtonStyle())
        } else {
            NavigationLink(value: located.id) { tile }
                .buttonStyle(TileButtonStyle())
                .matchedTransitionSource(id: located.id, in: zoom)
                .contextMenu { menu(located) }
                .deletionDialog(for: located, pending: $pendingDeletion) { id in Task { await library.delete(id) } }
        }
    }

    @ViewBuilder private func menu(_ located: LocatedPack) -> some View {
        PackShareMenuItems(pack: located.pack, onCopy: { copiedCount += 1 }) { exporting = ExportRequest(packs: [located], platform: $0) }
        if canReorder {
            Divider()
            if library.packs.first?.id != located.id { Button("前へ移動", systemImage: "arrow.left") { reorder(library.packs.map(\.id).shifting(located.id, by: -1)) } }
            if library.packs.last?.id != located.id { Button("後ろへ移動", systemImage: "arrow.right") { reorder(library.packs.map(\.id).shifting(located.id, by: 1)) } }
        }
        Divider()
        Button("削除", systemImage: "trash", role: .destructive) { pendingDeletion = located }
    }

    private func reorder(_ ids: [UUID]) { Task { await library.setOrder(ids) } }

    // MARK: 複数選択と表示オプション

    @ToolbarContentBuilder private var selectionBar: some ToolbarContent {
        let picked = search.packs(library.packs).filter { selection.contains($0.id) }
        ToolbarItem(placement: .bottomBar) {
            Button("削除", role: .destructive) { confirmsDeletion = true }.disabled(picked.isEmpty)
                .confirmationDialog("\(picked.count)個のパックを削除しますか？", isPresented: $confirmsDeletion, titleVisibility: .visible) {
                    Button("パックを削除", role: .destructive) {
                        endSelection()
                        Task { for located in picked { await library.delete(located.id) } }
                    }
                } message: { Text(PackDeletion.message) }
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
            Button("WhatsAppに書き出す") { exporting = ExportRequest(packs: picked, platform: .whatsApp) }.disabled(picked.isEmpty)
        }
    }

    private func endSelection() {
        withAnimation(DS.Motion.quick) { isSelecting = false }
        selection = []
    }

    private var optionsMenu: some View {
        Menu {
            Button("パックを選択", systemImage: "checkmark.circle") { withAnimation(DS.Motion.quick) { isSelecting = true } }
            // メニューの中のPickerは題名が出ないので、題名付きのSectionにToggleを並べる。
            Section("並べ替え") {
                ForEach(LibrarySort.allCases) { option in Toggle(option.rawValue, isOn: Binding(get: { sort == option }, set: { _ in sort = option })) }
            }
            Section("絞り込み") {
                ForEach(LibraryFilter.allCases) { option in Toggle(option.rawValue, isOn: Binding(get: { router.libraryFilter == option }, set: { _ in router.libraryFilter = option })) }
            }
        } label: { OpticalLabel("表示オプション", symbol: "line.3.horizontal.decrease") }
    }
}

struct StickerSelection: Identifiable {
    let sticker: Sticker
    let pack: LocatedPack
    var id: String { "\(pack.id)/\(sticker.id)" }
}

/// 画像だけのスタンプ。押すと詳細を開く。自作のものは、長押しで編集や整理もできる。
private struct StickerCell: View {
    let sticker: Sticker
    let located: LocatedPack
    @Binding var detail: StickerSelection?
    let onOpenPack: () -> Void
    @Environment(CreationFlow.self) private var creation
    @Environment(LibraryStore.self) private var library

    var body: some View {
        if located.pack.source.isEditable {
            ProjectButton(project: StudioProject(pack: located, sticker: sticker, date: located.pack.contentDate), opensDetail: true, onOpenPack: onOpenPack) { image }
        } else {
            Button(action: open) { image }
                .buttonStyle(TileButtonStyle())
                .accessibilityLabel("\(located.pack.title)、\(located.spokenName(sticker))")
                .contextMenu {
                    Button("詳細と保存", systemImage: "square.and.arrow.down", action: open)
                    Button("スタジオで編集", systemImage: "pencil") {
                        do { try creation.start(copying: sticker, of: located) } catch { library.errorMessage = error.localizedDescription }
                    }
                    Button("パックを開く", systemImage: "square.grid.2x2", action: onOpenPack)
                } preview: { StickerImage(sticker: sticker, location: located).frame(width: 260, height: 260).padding() } // 動くスタンプは、ここで再生する。
        }
    }

    private func open() { detail = StickerSelection(sticker: sticker, pack: located) }

    private var image: some View {
        StickerThumbnail(url: located.thumbnailURL(sticker), isDieCut: true).shadow(color: .black.opacity(0.24), radius: 1.5, y: 1).aspectRatio(1, contentMode: .fit)
            .overlay(alignment: .bottomTrailing) {
                if sticker.isAnimated { OpticalIcon("play.fill").font(.system(size: 8)).foregroundStyle(.white).frame(width: 18, height: 18).background(Color(white: 0.3), in: .circle).accessibilityHidden(true) }
            }
            .contentShape(.rect)
    }
}

enum PackDeletion {
    static let message = "元の画像と、iMessageに追加したスタンプも削除されます。WhatsAppに追加済みのパックは残ります。"
}

extension View {
    func deletionDialog(for located: LocatedPack, pending: Binding<LocatedPack?>, delete: @escaping (UUID) -> Void) -> some View {
        confirmationDialog("「\(located.pack.title)」を削除しますか？", isPresented: Binding(
            get: { pending.wrappedValue?.id == located.id },
            set: { if !$0 { pending.wrappedValue = nil } }), titleVisibility: .visible) {
            Button("パックを削除", role: .destructive) { delete(located.id) }
        } message: {
            Text(PackDeletion.message)
        }
    }
}
