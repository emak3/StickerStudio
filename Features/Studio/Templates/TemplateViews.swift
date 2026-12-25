import SwiftUI

/// テンプレートの見本を、実際の編集と同じ処理で描く。
@MainActor
enum TemplatePreviews {
    /// 一覧は750枚を超えるので、覚える量に上限を付ける。
    private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 96 * 1_024 * 1_024
        return cache
    }()
    private static let renderer = StickerRenderer()

    /// 同じテンプレートでも、絵や言葉、大きさを変えた見本は別に覚える。
    private static func key(_ template: StickerTemplate, _ look: PoseLook, _ side: Int) -> NSString { ([template.id, template.art.rawValue, template.pose == nil ? "" : look.key, "\(side)"] + template.texts).joined(separator: "/") as NSString }

    static func cached(_ template: StickerTemplate, look: PoseLook, side: Int = 512) -> CGImage? { cache.object(forKey: key(template, look, side)) }

    static func image(_ template: StickerTemplate, look: PoseLook, side: Int = 512) async -> CGImage? {
        if let image = cached(template, look: look, side: side) { return image }
        if template.pose != nil, let face = look.face, let folder = look.folder { return await draw(template, look, StickerEditDocument(frames: [face.head(for: template.pose).frame]), folder, side) }
        let folder = URL.cachesDirectory.appending(path: "TemplateSamples-4", directoryHint: .isDirectory), art = template.art
        let name = await Task.detached(priority: .userInitiated) { () -> String? in
            let url = folder.appending(path: "\(art.rawValue).png")
            if FileManager.default.fileExists(atPath: url.path) { return url.lastPathComponent }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard let data = try? ImageEncoder.png(art.raster()) else { return nil }
            return (try? data.write(to: url, options: .atomic)).map { url.lastPathComponent }
        }.value
        guard let name else { return nil }
        return await draw(template, look, StickerEditDocument(frames: [EditFrame(asset: name, width: SampleArt.side, height: SampleArt.side, contentHash: "")]), folder, side)
    }

    private static func draw(_ template: StickerTemplate, _ look: PoseLook, _ start: StickerEditDocument, _ folder: URL, _ side: Int) async -> CGImage? {
        var document = start
        (document.canvas.width, document.canvas.height) = (side, side)
        template.apply(to: &document, head: look.face?.head(for: template.pose), clothes: look.clothes)
        if template.pose != nil, look.face == nil { document.frames[0].crop = PoseHead.sample(asset: "").frame.crop }
        guard !Task.isCancelled else { return nil }
        let image = try? await renderer.render(document, frame: 0, assets: folder).cgImage()
        if let image { cache.setObject(image, forKey: key(template, look, side), cost: image.bytesPerRow * image.height) }
        return image
    }
}

struct TemplateImage: View {
    let template: StickerTemplate
    @Environment(FaceStore.self) private var faces
    @State private var image: CGImage?

    var body: some View {
        let look = faces.look
        ZStack {
            Color.clear
            if let image = image ?? TemplatePreviews.cached(template, look: look) { Image(decorative: image, scale: 1).resizable().scaledToFit() }
        }
        .task(id: [template.id, template.art.rawValue, template.pose == nil ? "" : look.key] + template.texts) {
            // 前の絵を残したまま、できたら差し替える。
            if let new = await TemplatePreviews.image(template, look: look), !Task.isCancelled { image = new }
        }
        .onDisappear { image = nil }
        .accessibilityHidden(true)
    }
}

extension StickerTemplate {
    var backdropColor: Color { Color(cgColor: backdrop.cgColor) }
    /// 見本の絵に、名前と同じ言葉が入っているか。
    var showsNameInArt: Bool { texts.contains { $0.replacing("\n", with: "") == name } }
    /// 見本の背景の上で読める文字の色。
    var ink: Color { inkIsDark ? DS.Palette.ink : .white }
    var inkIsDark: Bool {
        let linear = { (value: Double) in value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(backdrop.red) + 0.7152 * linear(backdrop.green) + 0.0722 * linear(backdrop.blue)
        return luminance > 0.179
    }
}

/// 上から光が当たった、色の面。下のほうは元の色のままなので、題名の読みやすさは変わらない。
struct LitTone: View {
    let color: Color
    var body: some View {
        // 白をそのまま重ねるとくすむので、色の鮮やかさを残す重ね方にする。
        color.overlay { LinearGradient(stops: [.init(color: .white.opacity(0.5), location: 0), .init(color: .white.opacity(0), location: 0.65)], startPoint: .top, endPoint: .bottom).blendMode(.overlay) }.compositingGroup()
    }
}

/// テンプレートの見本。絵を枠いっぱいに見せる。
struct TemplateTile: View {
    let template: StickerTemplate
    let ratio: CGFloat
    let isFavorite: Bool

    var body: some View {
        Color.clear
            .aspectRatio(ratio, contentMode: .fit)
            .overlay {
                LitTone(color: template.backdropColor)
                    .overlay { TemplateImage(template: template).shadow(DS.Shadow.cut).padding(DS.Space.s).padding(.bottom, template.showsNameInArt ? 0 : DS.Space.l) }
                    .overlay(alignment: .bottomLeading) {
                        if !template.showsNameInArt {
                            Text(template.name).font(.headline).foregroundStyle(template.ink).lineLimit(1).minimumScaleFactor(0.7).padding(DS.Space.s)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if isFavorite { Image(systemName: "heart.fill").foregroundStyle(template.ink).padding(DS.Space.s) }
                    }
            }
            .clipShape(.rect(cornerRadius: DS.Radius.art))
            .contentShape(.rect)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(template.name + (isFavorite ? "、お気に入り" : ""))
    }
}

/// 選ぶための、小さな見本。
struct TemplateSwatch: View {
    let template: StickerTemplate
    let isSelected: Bool

    var body: some View {
        LitTone(color: template.backdropColor).aspectRatio(1, contentMode: .fit)
            .overlay { TemplateImage(template: template).shadow(DS.Shadow.cut).padding(DS.Space.s) }
            .clipShape(.rect(cornerRadius: DS.Radius.art))
            .overlay { if isSelected { RoundedRectangle(cornerRadius: DS.Radius.art + 4).strokeBorder(DS.Palette.active, lineWidth: 3).padding(-5) } }
            .contentShape(.rect)
    }
}

/// 高さの違うタイルを2列に並べる。
struct TemplateGallery: View {
    let templates: [StickerTemplate]
    let zoom: Namespace.ID
    @Environment(TemplateHistory.self) private var history
    @State private var renaming: StickerTemplate?
    @State private var deleting: StickerTemplate?
    @State private var name = ""
    @State private var errorMessage: String?
    private static let ratios: [CGFloat] = [0.74, 1, 1, 0.74]

    private func attempt(_ work: () throws -> Void) { do { try work() } catch { errorMessage = error.localizedDescription } }

    var body: some View {
        HStack(alignment: .top, spacing: DS.Grid.gap) { column(0); column(1) }
            .animation(DS.Motion.quick, value: templates.map(\.id))
            .alert("テンプレートの名前", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { template in
                TextField("名前", text: $name)
                Button("キャンセル", role: .cancel) {}
                Button("変更") { attempt { if !name.trimmed.isEmpty { try history.rename(template.id, to: name.trimmed) } } }
            }
            .alert("テンプレートを削除しますか？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { template in
                Button("削除", role: .destructive) { attempt { try history.delete(template.id) } }
                Button("キャンセル", role: .cancel) {}
            } message: { Text("「\($0.name)」を削除します。このテンプレートで作ったスタンプは変わりません。") }
            .alert("テンプレートを変更できませんでした", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) { Button("OK", role: .cancel) {} } message: { Text(errorMessage ?? "") }
    }

    private func column(_ side: Int) -> some View {
        LazyVStack(spacing: DS.Grid.gap) {
            ForEach(Array(templates.enumerated()).filter { $0.offset % 2 == side }, id: \.element.id) { index, template in
                let isFavorite = history.favorites.contains(template.id)
                NavigationLink(value: StudioRoute.template(template.id)) {
                    TemplateTile(template: template, ratio: Self.ratios[index % 4], isFavorite: isFavorite)
                }
                .buttonStyle(TileButtonStyle())
                .matchedTransitionSource(id: template.id, in: zoom)
                .contextMenu {
                    TemplateFavoriteButton(id: template.id)
                    Button("複製", systemImage: "plus.square.on.square") { attempt { try history.duplicate(template) } }
                    if template.isCustom {
                        Button("名前を変更", systemImage: "pencil") { name = template.name; renaming = template }
                        Button("削除", systemImage: "trash", role: .destructive) { deleting = template }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct TemplateFavoriteButton: View {
    let id: String
    @Environment(TemplateHistory.self) private var history

    var body: some View {
        let isFavorite = history.favorites.contains(id)
        Button(isFavorite ? "お気に入りから外す" : "お気に入りに追加", systemImage: isFavorite ? "heart.slash" : "heart") { history.toggleFavorite(id) }
    }
}

/// すべてのテンプレート。名前と分類で探す。
struct TemplatesView: View {
    private enum Shelf: Hashable { case all, favorite, recent, category(TemplateCategory) }

    let zoom: Namespace.ID
    @Environment(TemplateHistory.self) private var history
    @State private var shelf = Shelf.all
    @State private var query = ""

    private var templates: [StickerTemplate] {
        switch shelf {
        case .all: history.search(query, in: nil)
        case .category(let category): history.search(query, in: category)
        case .favorite: history.search(query, in: nil).filter { history.favorites.contains($0.id) }
        case .recent: history.recentTemplates.filter { Set(history.search(query, in: nil).map(\.id)).contains($0.id) }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                ScrollView(.horizontal) {
                    HStack(spacing: DS.Space.s) {
                        Toggle("すべて", isOn: $shelf.matches(.all))
                        Toggle("お気に入り", isOn: $shelf.matches(.favorite))
                        Toggle("最近", isOn: $shelf.matches(.recent))
                        Toggle("自作", isOn: $shelf.matches(.category(.mine)))
                        ForEach(TemplateCategory.allCases.filter { $0 != .mine }) { Toggle($0.displayName, isOn: $shelf.matches(.category($0))) }
                    }
                    .toggleStyle(.chip)
                }
                .contentMargins(.horizontal, DS.Space.margin, for: .scrollContent).scrollIndicators(.hidden).scrollClipDisabled()
                if templates.isEmpty { empty } else { TemplateGallery(templates: templates, zoom: zoom).padding(.horizontal, DS.Space.margin) }
            }
            .padding(.vertical, DS.Space.s)
        }
        .navigationTitle("テンプレート").navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "名前 文字 分類")
    }

    @ViewBuilder private var empty: some View {
        if !query.trimmed.isEmpty { ContentUnavailableView.search(text: query) } else {
            Text(shelf == .favorite ? "テンプレートを長押しすると、お気に入りに追加できます。" : shelf == .recent ? "使ったテンプレートが、ここに並びます。"
                : "編集画面でスタンプの名前を押すと、見た目をテンプレートとして保存できます。")
                .foregroundStyle(.secondary).padding(.horizontal, DS.Space.margin).frame(minHeight: 120)
        }
    }
}

/// 見本を画面いっぱいに見せ、そのまま画像を選べる。ポーズは、登録した顔を乗せて作る。
struct TemplateDetailView: View {
    let template: StickerTemplate
    @Environment(FaceStore.self) private var faces
    @Environment(TemplateHistory.self) private var history
    @Environment(CreationFlow.self) private var creation
    @State private var cutsOut: Bool

    init(template: StickerTemplate) {
        self.template = template
        _cutsOut = State(initialValue: template.cutsOutSubject)
    }

    var body: some View {
        let isFavorite = history.favorites.contains(template.id)
        TemplateImage(template: template)
            .padding(DS.Space.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { template.backdropColor.ignoresSafeArea() }
            .safeAreaInset(edge: .bottom) { controls }
            .navigationTitle(template.name).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Text("") } // 名前は下に大きく表示する。
                ToolbarItem(placement: .primaryAction) {
                    Button(isFavorite ? "お気に入りから外す" : "お気に入りに追加", systemImage: isFavorite ? "heart.fill" : "heart") { history.toggleFavorite(template.id) }
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .feedback(.impact(weight: .light), trigger: isFavorite)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            Text(template.name).headline(.title)
            if template.pose != nil { if faces.selected != nil { FacePicker().padding(.horizontal, -DS.Space.l) } } else { Toggle("被写体を自動で切り抜く", isOn: $cutsOut).tint(.green) }
            HStack(spacing: DS.Space.s) {
                if template.pose != nil {
                    PoseCreateButton(title: "作成") { history.use(template.id); creation.make(template, look: $0) }
                } else {
                    Button("写真を選ぶ") { start(.photos) }.createButton()
                    Button("ファイル") { start(.files) }.buttonStyle(.glass)
                }
            }
            .font(.headline).controlSize(.large).buttonSizing(.flexible)
        }
        .padding(DS.Space.l)
        .clipShape(.rect(cornerRadius: DS.Radius.large)) // 横に送る顔が、カードの外に出ないようにする。
        .glassEffect(.regular, in: .rect(cornerRadius: DS.Radius.large))
        .padding(.horizontal, DS.Space.m).padding(.bottom, DS.Space.s)
    }

    private func start(_ source: ImagePickSource) {
        history.use(template.id)
        creation.start(source, template: template, cutsOut: cutsOut)
    }
}

/// 名前と分類で絞り込む。スタジオと編集画面で同じものを使う。
struct TemplateFilter: View {
    @Binding var query: String
    @Binding var category: TemplateCategory?
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: DS.Space.m) {
            HStack(spacing: DS.Space.s) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("テンプレートを検索", text: $query).focused($isFocused).submitLabel(.search)
                if !query.isEmpty { Button("検索語を消す", systemImage: "xmark.circle.fill") { query = "" }.labelStyle(.iconOnly).foregroundStyle(.secondary).buttonStyle(.plain) }
            }
            .padding(.horizontal, DS.Space.m).frame(minHeight: DS.Size.touch).pressable()
            .padding(.horizontal, DS.Space.margin)
            ScrollView(.horizontal) {
                HStack(spacing: DS.Space.s) {
                    Toggle("すべて", isOn: $category.matches(nil))
                    // ポーズは頭だけを使うので、今のスタンプには重ねられない。
                    ForEach(TemplateCategory.allCases.filter { $0 != .character }) { Toggle($0.displayName, isOn: $category.matches($0)) }
                }
                .toggleStyle(.chip)
            }
            .contentMargins(.horizontal, DS.Space.margin, for: .scrollContent).scrollIndicators(.hidden).scrollClipDisabled()
        }
    }
}

/// 今のスタンプで見え方を確かめてから、テンプレートを適用する。
struct TemplateSheet: View {
    /// テンプレートを使ったときの見え方。nilなら適用前。
    let preview: (StickerTemplate?) async -> CGImage?
    let onApply: (StickerTemplate) -> Void
    @Environment(TemplateHistory.self) private var history
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var category: TemplateCategory?
    @State private var selected: StickerTemplate?
    @State private var before: CGImage?
    @State private var after: CGImage?
    @State private var showsBefore = false

    var body: some View {
        NavigationStack {
            VStack(spacing: DS.Space.m) {
                ZStack {
                    Checkerboard()
                    if let image = showsBefore || selected == nil ? before : after { Image(decorative: image, scale: 1).resizable().scaledToFit() }
                }
                .aspectRatio(1, contentMode: .fit).frame(maxHeight: 280).clipShape(.rect(cornerRadius: DS.Radius.medium))
                .accessibilityElement().accessibilityLabel(showsBefore || selected == nil ? "適用前のスタンプ" : "適用後のスタンプ").accessibilityAddTraits(.isImage)
                Picker("比べる", selection: $showsBefore) { Text("適用前").tag(true); Text("適用後").tag(false) }
                    .pickerStyle(.segmented).padding(.horizontal, DS.Space.margin).disabled(selected == nil)
                ScrollView {
                    VStack(spacing: DS.Space.m) {
                        TemplateFilter(query: $query, category: $category)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: DS.Space.s)], spacing: DS.Space.s) {
                            ForEach(history.search(query, in: category).filter { $0.category != .character }) { template in
                                Button { selected = template; showsBefore = false } label: {
                                    TemplateSwatch(template: template, isSelected: selected?.id == template.id)
                                }
                                .buttonStyle(.plain).accessibilityLabel(template.name).accessibilityAddTraits(selected?.id == template.id ? .isSelected : [])
                            }
                        }
                        .padding(.horizontal, DS.Space.margin)
                    }
                }
            }
            .navigationTitle("テンプレート").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("適用", systemImage: "checkmark") { if let selected { onApply(selected) }; dismiss() }.disabled(selected == nil)
                        .tint(DS.Palette.signal).foregroundStyle(selected == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(DS.Palette.ink))
                }
            }
        }
        .task { before = await preview(nil) }
        .task(id: selected?.id) {
            guard let selected else { return }
            let image = await preview(selected)
            if !Task.isCancelled { after = image }
        }
    }
}
