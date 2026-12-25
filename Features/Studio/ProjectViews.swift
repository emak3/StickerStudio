import SwiftUI

/// 作品の見本。絵から取った淡い色に置いたシールに見せる。
struct ProjectTile: View {
    let project: StudioProject

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            PackBackdrop(url: project.pack.stillURL(project.sticker)).aspectRatio(1, contentMode: .fit)
                .overlay { StickerThumbnail(url: project.pack.stillURL(project.sticker), maxPixel: 500, isDieCut: true).shadow(DS.Shadow.cut).padding(DS.Space.m) }
                .clipShape(.rect(cornerRadius: DS.Radius.art))
            ProjectCaption(project: project)
        }
        .contentShape(.rect)
    }
}

/// 編集中の印。
struct DraftMark: View {
    var body: some View { OpticalIcon("pencil").font(.caption.bold()).foregroundStyle(DS.Palette.ink).frame(width: 26, height: 26).background(DS.Palette.signal, in: .circle).accessibilityHidden(true) }
}

/// 名前と、最後に編集した時期。
struct ProjectCaption: View {
    let project: StudioProject
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(project.name).font(.footnote).lineLimit(1)
            // 文字が大きいと1行に入らないので、時期を下に送る。
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: DS.Space.xs + 2))
            layout {
                if project.isDraft { HStack(spacing: DS.Space.xs + 2) { Circle().fill(DS.Palette.signal).strokeBorder(.primary.opacity(0.15)).frame(width: 9, height: 9); Text("編集中") } }
                Text(project.date, format: .relative(presentation: .named))
            }
            .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

/// 作品を押すと編集し、長押しで整理する。見るための場所であるライブラリでは、押すと詳細を開く。
struct ProjectButton<Label: View>: View {
    let project: StudioProject
    var opensDetail = false
    /// パックを開く操作。すでにパックが分かっている場所ではnil。
    var onOpenPack: (() -> Void)?
    @ViewBuilder var label: Label
    @Environment(CreationFlow.self) private var creation
    @Environment(LibraryStore.self) private var library
    @Environment(\.studioRepository) private var studio
    @State private var renames = false
    @State private var name = ""
    @State private var deletes = false
    @State private var showsDetail = false

    var body: some View {
        Button { if opensDetail { showsDetail = true } else { edit() } } label: { label.contentShape(.rect) }
            .buttonStyle(TileButtonStyle())
            .accessibilityLabel(project.name + (project.sticker.isAnimated ? "、アニメーション" : "") + (project.isDraft ? "、編集中" : ""))
            .accessibilityValue(Text(project.date, format: .relative(presentation: .named)))
            .accessibilityHint(opensDetail ? "" : "編集します")
            .contextMenu {
                Button("編集", systemImage: "pencil", action: edit)
                Button("複製", systemImage: "plus.square.on.square") { run { try await $0.duplicate(project.sticker.id, in: project.pack) } }
                Button("名前を変更", systemImage: "character.cursor.ibeam") { name = project.sticker.metadata["name"] ?? ""; renames = true }
                Button("詳細と保存", systemImage: "square.and.arrow.down") { showsDetail = true }
                if let onOpenPack { Button("パックを開く", systemImage: "square.grid.2x2", action: onOpenPack) }
                Divider()
                Button("削除", systemImage: "trash", role: .destructive) { deletes = true }
            } preview: { StickerImage(sticker: project.sticker, location: project.pack).frame(width: 260, height: 260).padding() }
            .alert("スタンプの名前", isPresented: $renames) {
                TextField("名前", text: $name)
                Button("キャンセル", role: .cancel) {}
                Button("変更") { run { [name] in try await $0.rename(project.sticker.id, to: name.trimmed, in: project.pack) } }
            }
            .confirmationDialog("このスタンプを削除しますか？", isPresented: $deletes, titleVisibility: .visible) {
                Button("スタンプを削除", role: .destructive) { run { try await $0.deleteStickers([project.sticker.id], in: project.pack) } }
            } message: { Text("元の画像と編集内容も削除されます。") }
            .sheet(isPresented: $showsDetail) { StickerDetailView(sticker: project.sticker, located: project.pack) }
    }

    private func edit() { creation.editing = EditorRequest(pack: project.pack, stickerID: project.sticker.id) }

    private func run(_ body: @escaping (StudioRepository) async throws -> LocatedPack) {
        guard let studio else { return }
        Task {
            do { library.apply(try await body(studio)) } catch { library.errorMessage = error.localizedDescription }
            await library.syncEditedPacks() // iMessageに追加済みなら、新しい内容に入れ替える。
        }
    }
}

extension EnvironmentValues {
    /// 作品の複製や削除に使う。
    @Entry var studioRepository: StudioRepository?
}

extension View {
    /// 作品の一覧を読み込み、パックの変更や編集の終わりに合わせて新しくする。
    func loadsProjects(_ projects: Binding<[StudioProject]?>) -> some View { modifier(ProjectLoader(projects: projects)) }
}

private struct ProjectLoader: ViewModifier {
    private struct Key: Equatable { let packs: [LocatedPack], isEditing: Bool, isLoaded: Bool }
    @Binding var projects: [StudioProject]?
    @Environment(LibraryStore.self) private var library
    @Environment(CreationFlow.self) private var creation

    func body(content: Content) -> some View {
        content.task(id: Key(packs: library.packs, isEditing: creation.editing != nil, isLoaded: library.isLoaded)) {
            guard library.isLoaded else { return }
            let packs = library.editable
            let loaded = await Task.detached { StudioRepository.projects(in: packs) }.value
            if !Task.isCancelled { projects = loaded }
        }
    }
}

/// 横に送る並び。画面の端まで流れる。
struct SideRow<Content: View>: View {
    var spacing = DS.Space.l
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(.horizontal) { LazyHStack(alignment: .top, spacing: spacing) { content }.scrollTargetLayout().padding(.vertical, DS.Space.s) }
            .contentMargins(.horizontal, DS.Space.margin, for: .scrollContent).scrollIndicators(.hidden).scrollClipDisabled().fixedSize(horizontal: false, vertical: true)
    }
}

/// 最近の作品。編集中のものを先に、シールに見立てて並べる。
struct RecentWorks: View {
    let projects: [StudioProject]
    let onOpenPack: (UUID) -> Void
    let onShowAll: () -> Void

    var body: some View {
        let shown = Array((projects.filter(\.isDraft).prefix(3) + projects.filter { !$0.isDraft }).prefix(12))
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onShowAll) { ShowAllHeading(title: "最近の作品") }.buttonStyle(.plain).accessibilityLabel("最近の作品、すべて表示").padding(.horizontal, DS.Space.margin)
            SideRow(spacing: DS.Space.m) {
                ForEach(shown) { project in
                    ProjectButton(project: project, onOpenPack: { onOpenPack(project.pack.id) }) {
                        ProjectTile(project: project).frame(width: 168)
                    }
                }
            }
        }
    }
}

enum ProjectSort: String, CaseIterable, Identifiable {
    case date = "編集した日", name = "名前", pack = "パック"
    var id: Self { self }

    func sorted(_ projects: [StudioProject]) -> [StudioProject] {
        switch self {
        case .date: projects.sorted { $0.date > $1.date }
        case .name: projects.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .pack: projects.sorted { ($0.pack.pack.title, $1.date) < ($1.pack.pack.title, $0.date) }
        }
    }
}

/// 作品を2列以上で並べる。
struct ProjectGrid: View {
    let projects: [StudioProject]
    let onOpenPack: (UUID) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        LazyVGrid(columns: [GridItem(typeSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 150, maximum: 240), spacing: DS.Grid.wideGap, alignment: .top)], spacing: DS.Space.l) {
            ForEach(projects) { project in
                ProjectButton(project: project, onOpenPack: { onOpenPack(project.pack.id) }) { ProjectTile(project: project) }
            }
        }
        .animation(DS.Motion.panel, value: projects.map(\.id))
        .padding(.horizontal, DS.Space.margin)
    }
}

/// すべての作品。名前で探し、並べ替えられる。
struct ProjectsView: View {
    let onOpenPack: (UUID) -> Void
    @State private var projects: [StudioProject]?
    @State private var query = ""
    @AppStorage("projectSort") private var sort = ProjectSort.date

    private var visible: [StudioProject] {
        let query = query.trimmed
        return sort.sorted((projects ?? []).filter { query.isEmpty || $0.name.localizedStandardContains(query) || $0.pack.pack.title.localizedStandardContains(query) })
    }

    var body: some View {
        ScrollView { ProjectGrid(projects: visible, onOpenPack: onOpenPack).padding(.vertical, DS.Space.m) }
            .overlay {
                if projects?.isEmpty == true { ContentUnavailableView("作品がありません", systemImage: "photo") } else if projects != nil, visible.isEmpty { ContentUnavailableView.search(text: query) }
            }
            .navigationTitle("作品").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "作品 パック")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu("並べ替え", systemImage: "arrow.up.arrow.down") {
                        Picker("並べ替え", selection: $sort) { ForEach(ProjectSort.allCases) { Text($0.rawValue).tag($0) } }
                    }
                }
            }
            .loadsProjects($projects)
    }
}
