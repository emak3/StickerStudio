import ImagePlayground
import SwiftUI

struct PackEditorView: View {
    /// 画像を選んだ後に何をするか。
    private enum Purpose: Equatable { case add, animation, replace(String) }

    let environment: AppEnvironment
    let packID: UUID
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var editing: EditorRequest?
    @State private var exporting: ExportRequest?
    @State private var showsInfo = false
    @State private var isSelecting = false
    @State private var showsTemplates = false
    @State private var applying: Task<Void, Never>?
    @Environment(TemplateHistory.self) private var templates
    @State private var detail: Sticker?
    @State private var pendingPackDeletion: LocatedPack?
    @State private var selection: Set<String> = []
    @Environment(\.supportsImagePlayground) private var supportsGenmoji
    @State private var imageSource: ImagePickSource?
    @State private var purpose = Purpose.add
    @State private var activity: String?
    @State private var errorTitle = ""
    @State private var errorMessage: String?
    @State private var duplicates: [URL] = []
    @State private var pendingDeletion: Set<String> = []
    @State private var drafts: Set<String> = []
    /// 横向きに見開きで見せているか。
    @State private var isWide = false

    private var studio: StudioRepository { environment.studio }

    var body: some View {
        if let located = library.pack(packID) {
            content(located)
        } else {
            ContentUnavailableView("パックが見つかりません", systemImage: "questionmark.folder")
        }
    }

    private func content(_ located: LocatedPack) -> some View {
        let ids = located.pack.stickers.map(\.id), checks = ExportPlatform.allCases.map { PackCheck($0, pack: located.pack) }.filter { !$0.issues.isEmpty }
        return StickerAlbum(located: located, onEditTitle: { showsInfo = true }, onMove: isSelecting || activity != nil ? nil : { reorder(ids.moving($0, before: $1), located) },
                            onExport: isSelecting || ids.isEmpty ? nil : { exporting = ExportRequest(packs: [located], platform: $0) }, hasNote: !ids.isEmpty && (!checks.isEmpty || !drafts.isEmpty)) { sticker, neighbors in
            tile(sticker, ids, neighbors, located)
        } empty: { emptyPack } note: { note(checks) } controls: { if isSelecting { doneButton } else { moreMenu(located); addMenu } }
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide = $0 }
        .navigationTitle(located.pack.title).navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar(located) }
        .sensoryFeedback(.selection, trigger: selection)
        .overlay { if let activity { ActivityOverlay(message: activity, onCancel: applying.map { task in { task.cancel() } }) } }
        .navigationBarBackButtonHidden(activity != nil)
        .imagePicker($imageSource, allowsMultiple: purpose == .add || purpose == .animation) { handle($0, located) }
        .sheet(isPresented: $showsTemplates) {
            let ids = located.pack.stickers.map(\.id).filter(selection.contains)
            TemplateSheet(preview: { template in
                guard let id = ids.first else { return nil }
                return try? await studio.preview(template, stickerID: id, in: located)
            }) { apply($0, to: ids, located) }
        }
        .sheet(isPresented: $showsInfo) { PackInfoSheet(studio: studio, located: located) }
        .sheet(item: $detail) { StickerDetailView(sticker: $0, located: located) }
        .deletionDialog(for: located, pending: $pendingPackDeletion) { id in Task { await library.delete(id); dismiss() } }
        .sheet(item: $exporting, onDismiss: library.refreshPublished) { ExportSheet(environment: environment, request: $0) }
        .stickerEditor($editing, studio: studio, library: library, onClose: refreshDrafts)
        .alert(errorTitle, isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
        .alert("同じ画像がすでにあります", isPresented: Binding(get: { !duplicates.isEmpty && errorMessage == nil }, set: { if !$0 { clearDuplicates() } })) {
            Button("追加しない", role: .cancel) { clearDuplicates() }
            Button("追加") { let urls = duplicates; duplicates = []; add(urls, to: located, allowsDuplicates: true) }
        } message: { Text("\(duplicates.count)個の画像は、このパックのスタンプで使われています。それでも追加しますか？") }
        .onAppear { refreshDrafts(located) }
        // iMessageに追加済みのパックは、編集を終えたときに新しい内容へ入れ替える。
        .onDisappear { Task { await library.syncEditedPacks() } }
    }

    // MARK: 一覧

    private var emptyPack: some View {
        ContentUnavailableView {
            Label("最初のスタンプを追加", systemImage: "photo.on.rectangle.angled")
        } actions: {
            Button("写真から") { pick(.photos, .add) }.buttonStyle(.borderedProminent).tint(DS.Palette.signal).foregroundStyle(DS.Palette.ink)
            Button("ファイルから") { pick(.files, .add) }
        }
    }

    @ViewBuilder private func tile(_ sticker: Sticker, _ ids: [String], _ neighbors: AlbumNeighbors, _ located: LocatedPack) -> some View {
        let index = ids.firstIndex(of: sticker.id) ?? 0, isDraft = drafts.contains(sticker.id)
        Button {
            if isSelecting { selection.formSymmetricDifference([sticker.id]) } else { editing = EditorRequest(pack: located, stickerID: sticker.id) }
        } label: {
            PastedSticker(sticker: sticker, located: located)
                .overlay(alignment: .topTrailing) { if isSelecting { SelectionMark(isSelected: selection.contains(sticker.id)) } }
                .overlay(alignment: .bottomTrailing) {
                    if isDraft { OpticalIcon("pencil").font(.caption.bold()).foregroundStyle(DS.Palette.ink).frame(width: 26, height: 26).background(DS.Palette.signal, in: .circle) }
                }
                .contentShape(.rect)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel([sticker.metadata["name"] ?? "スタンプ\(index + 1)", sticker.isAnimated ? "アニメーション" : nil, isDraft ? "編集途中" : nil].compactMap(\.self).joined(separator: "、"))
        .accessibilityAddTraits(isSelecting && selection.contains(sticker.id) ? .isSelected : [])
        .modifier(deletionDialog(located, isActive: !isSelecting && pendingDeletion == [sticker.id]))
        .contextMenu { if !isSelecting { menu(sticker, index, ids, neighbors, located) } }
    }

    @ViewBuilder private func menu(_ sticker: Sticker, _ index: Int, _ ids: [String], _ neighbors: AlbumNeighbors, _ located: LocatedPack) -> some View {
        Button("編集", systemImage: "pencil") { editing = EditorRequest(pack: located, stickerID: sticker.id) }
        Menu("画像を置き換え", systemImage: "arrow.triangle.2.circlepath") {
            Button("写真から", systemImage: "photo.on.rectangle") { pick(.photos, .replace(sticker.id)) }
            Button("ファイルから", systemImage: "folder") { pick(.files, .replace(sticker.id)) }
            if supportsGenmoji { Button("ジェン文字から", systemImage: ImagePickSource.genmoji.symbol) { pick(.genmoji, .replace(sticker.id)) } }
        }
        Button("複製", systemImage: "plus.square.on.square") { run("複製しています") { try await studio.duplicate(sticker.id, in: located) } }
        Button("パックのアイコンにする", systemImage: "app.badge.checkmark") { run { try await studio.setIcon(located, stickerID: sticker.id) } }
        Button("詳細と保存", systemImage: "square.and.arrow.down") { detail = sticker }
        Divider()
        if index > 0 { Button("前へ移動", systemImage: "arrow.left") { reorder(ids.shifting(sticker.id, by: -1), located) } }
        if index < ids.count - 1 { Button("後ろへ移動", systemImage: "arrow.right") { reorder(ids.shifting(sticker.id, by: 1), located) } }
        if let previous = neighbors.previous { Button("前のページへ移動", systemImage: "arrow.left.to.line") { reorder(ids.moving([sticker.id], before: previous), located) } }
        if let next = neighbors.next { Button("次のページへ移動", systemImage: "arrow.right.to.line") { reorder(ids.moving([sticker.id], before: next()), located) } }
        Divider()
        Button("削除", systemImage: "trash", role: .destructive) { pendingDeletion = [sticker.id] }
    }

    /// 保存を待つ間に元の位置へ戻って見えないよう、先に画面へ反映する。
    private func reorder(_ ids: [String], _ located: LocatedPack) {
        var next = located
        let rank = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        next.pack.stickers.sort { rank[$0.id, default: .max] < rank[$1.id, default: .max] }
        guard next != located, activity == nil else { return }
        library.apply(next)
        run { try await studio.reorder(packID, stickerIDs: ids) }
    }

    /// 最後のページに書く、書き出しの前に直すこと。
    private func note(_ checks: [PackCheck]) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text("書き出す前に").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            ForEach(checks) { check in
                HStack(alignment: .top, spacing: DS.Space.m) {
                    PlatformIcon(platform: check.platform).accessibilityHidden(false).accessibilityLabel(check.platform.displayName)
                    VStack(alignment: .leading, spacing: DS.Space.xs) { ForEach(check.issues, id: \.self) { Text($0).font(.subheadline) } }
                }
                .accessibilityElement(children: .combine)
            }
            if !drafts.isEmpty { Text("編集途中のスタンプは、最後に保存した内容で書き出されます。").font(.subheadline).foregroundStyle(.secondary) }
        }
    }

    /// 選んだスタンプの見た目をまとめて変える。写真と切り抜きはそのまま残る。
    private func apply(_ template: StickerTemplate, to ids: [String], _ located: LocatedPack) {
        guard activity == nil else { return }
        templates.use(template.id)
        activity = "テンプレートを適用しています"
        applying = Task {
            defer { activity = nil; applying = nil }
            do {
                let result = try await studio.apply(template, to: ids, in: located) { value in
                    Task { @MainActor in if applying != nil { activity = "テンプレートを適用しています（\(Int((value * Double(ids.count)).rounded()))/\(ids.count)）" } }
                }
                (isSelecting, selection) = (false, [])
                if result.failed > 0 { (errorTitle, errorMessage) = ("適用できないスタンプがありました", "\(result.failed)個のスタンプは、元のまま残しました。") }
            } catch where !error.isCancellation { (errorTitle, errorMessage) = ("適用できませんでした", error.localizedDescription) } catch {}
            await library.reload()
        }
    }

    // MARK: ツールバー

    @ToolbarContentBuilder private func toolbar(_ located: LocatedPack) -> some ToolbarContent {
        ToolbarItem(placement: .principal) { Text("") } // 名前は本文に大きく表示する。
        if isSelecting {
            ToolbarItem(placement: .confirmationAction) { doneButton }
            ToolbarItem(placement: .bottomBar) { Button("すべて選択") { selection = Set(located.pack.stickers.map(\.id)) } }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) { Button("テンプレート") { showsTemplates = true }.disabled(selection.isEmpty) }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                Button("削除", role: .destructive) { pendingDeletion = selection }.disabled(selection.isEmpty)
                    .modifier(deletionDialog(located, isActive: isSelecting && !pendingDeletion.isEmpty))
            }
        } else {
            ToolbarItem(placement: .topBarTrailing) { moreMenu(located) }
            ToolbarItem(placement: .primaryAction) { addMenu }
        }
    }

    private var doneButton: some View { Button("完了", systemImage: "checkmark") { withAnimation(DS.Motion.quick) { isSelecting = false }; selection = [] } }

    private func moreMenu(_ located: LocatedPack) -> some View {
        Menu("その他", systemImage: "ellipsis") {
            Button("スタンプを選択", systemImage: "checkmark.circle") { withAnimation(DS.Motion.quick) { isSelecting = true } }.disabled(located.pack.stickers.isEmpty)
            Button("名前とアイコンを編集", systemImage: "pencil") { showsInfo = true }
            Divider()
            // 横向きでは下のボタンを出さないので、ここから書き出す。
            if isWide, !located.pack.stickers.isEmpty {
                PackShareMenuItems(pack: located.pack, onCopy: {}) { exporting = ExportRequest(packs: [located], platform: $0) }
                Divider()
            }
            Button("パックを削除", systemImage: "trash", role: .destructive) { pendingPackDeletion = located }
        }
    }

    private var addMenu: some View {
        Menu("スタンプを追加", systemImage: "plus") {
            Section("画像を1枚ずつスタンプにする") {
                Button("写真から", systemImage: "photo.on.rectangle") { pick(.photos, .add) }
                Button("ファイルから", systemImage: "folder") { pick(.files, .add) }
                if supportsGenmoji { Button("ジェン文字から", systemImage: ImagePickSource.genmoji.symbol) { pick(.genmoji, .add) } }
            }
            Section("画像をまとめてアニメーションにする") {
                Button("写真から", systemImage: "film.stack") { pick(.photos, .animation) }
                Button("ファイルから", systemImage: "folder") { pick(.files, .animation) }
            }
        }
    }

    // MARK: 処理

    private func pick(_ source: ImagePickSource, _ purpose: Purpose) {
        self.purpose = purpose
        imageSource = source
    }

    /// 操作した行やボタンから確認を出す。
    private func deletionDialog(_ located: LocatedPack, isActive: Bool) -> StickerDeletionDialog {
        StickerDeletionDialog(count: pendingDeletion.count, isActive: isActive, onCancel: { pendingDeletion = [] }) {
            let ids = pendingDeletion
            selection = []
            run { try await studio.deleteStickers(ids, in: located) }
        }
    }

    private func refreshDrafts(_ located: LocatedPack) { drafts = studio.draftIDs(in: located) }

    private func handle(_ urls: [URL], _ located: LocatedPack) {
        switch purpose {
        case .add: add(urls, to: located)
        case .animation:
            run("アニメーションを作っています", cleaning: urls) {
                _ = try await studio.addAnimation(urls, to: located)
                return nil
            }
        case .replace(let id): run("画像を置き換えています", cleaning: urls) { try await studio.replaceImage(id, with: urls[0], in: located) }
        }
    }

    private func add(_ urls: [URL], to located: LocatedPack, allowsDuplicates: Bool = false) {
        guard activity == nil else { return }
        activity = "スタンプを追加しています"
        Task {
            do {
                let result = try await studio.addImages(urls, to: located, allowsDuplicates: allowsDuplicates) { value in
                    Task { @MainActor in if activity != nil { activity = "スタンプを追加しています（\(Int(value * Double(urls.count)))/\(urls.count)）" } }
                }
                duplicates = result.duplicates
                ImagePicking.discard(urls.filter { !result.duplicates.contains($0) })
                var failed = result
                failed.duplicates = []
                if let message = failed.message { show("一部の画像を追加できませんでした", message) }
            } catch { show("追加できませんでした", error.localizedDescription) }
            await library.reload()
            activity = nil
        }
    }

    private func clearDuplicates() {
        ImagePicking.discard(duplicates)
        duplicates = []
    }

    private func show(_ title: String, _ message: String) {
        errorTitle = title
        errorMessage = message
    }

    /// 更新後のパックを返さない処理では、ライブラリを読み直す。
    private func run(_ message: String? = nil, cleaning urls: [URL] = [], _ body: @escaping () async throws -> LocatedPack?) {
        guard activity == nil else { return }
        activity = message
        Task {
            do {
                if let pack = try await body() { library.apply(pack) } else { await library.reload() }
            } catch {
                show("変更できませんでした", error.localizedDescription)
                await library.reload()
            }
            ImagePicking.discard(urls)
            if let located = library.pack(packID) { refreshDrafts(located) }
            activity = nil
        }
    }
}

private struct StickerDeletionDialog: ViewModifier {
    let count: Int
    let isActive: Bool
    let onCancel: () -> Void
    let onDelete: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog("\(count)個のスタンプを削除しますか？", isPresented: Binding(get: { isActive }, set: { if !$0 { onCancel() } }),
                                   titleVisibility: .visible) {
            Button("スタンプを削除", role: .destructive, action: onDelete)
        } message: { Text("元の画像と編集内容も削除されます。") }
    }
}

private struct PackInfoSheet: View {
    let studio: StudioRepository
    let located: LocatedPack
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var author: String
    @State private var summary: String
    @State private var imageSource: ImagePickSource?
    @State private var errorMessage: String?

    init(studio: StudioRepository, located: LocatedPack) {
        self.studio = studio
        self.located = located
        _title = State(initialValue: located.pack.title)
        _author = State(initialValue: located.pack.author)
        _summary = State(initialValue: located.pack.summary ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 16) {
                        StickerThumbnail(url: located.thumbnailURL).frame(width: 112, height: 112)
                        Menu("アイコンを変更") {
                            Button("写真から", systemImage: "photo.on.rectangle") { imageSource = .photos }
                            Button("ファイルから", systemImage: "folder") { imageSource = .files }
                        }
                    }
                }
                Section("名前") { TextField("パックの名前", text: $title) }
                Section("作者") { TextField("作者の名前", text: $author) }
                Section("説明") { TextField("説明", text: $summary, axis: .vertical).lineLimit(2...6) }
            }
            .navigationTitle("パックの情報").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", systemImage: "checkmark") {
                        perform { try await studio.updateMetadata(located.id, title: title.trimmed, author: author.trimmed, summary: summary.trimmed) } then: { dismiss() }
                    }
                    .disabled(title.trimmed.isEmpty || author.trimmed.isEmpty)
                }
            }
            .imagePicker($imageSource, allowsMultiple: false) { urls in
                perform { try await studio.setIcon(located, image: urls[0]) } then: { ImagePicking.discard(urls) }
            }
            .alert("変更できませんでした", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
        }
    }

    private func perform(_ body: @escaping () async throws -> LocatedPack, then: @escaping () -> Void) {
        Task {
            do { library.apply(try await body()); then() } catch { errorMessage = error.localizedDescription }
        }
    }
}
