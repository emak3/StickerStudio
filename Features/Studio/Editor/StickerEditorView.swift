import SwiftUI
import UniformTypeIdentifiers

struct StickerEditorView: View {
    @State private var model: StickerEditorModel
    /// 開いたらすぐに、文字の入力を始めるか。
    let startsTyping: Bool
    /// 閉じるときに、新しい内容のパックと、保存したかどうかを受け取る。
    let onClose: (LocatedPack, Bool) -> Void
    @State private var confirmsClose = false
    @State private var renames = false
    @State private var name = ""
    @State private var detent = StudioSheet.half
    @State private var showsPanel = false
    @State private var imageSource: ImagePickSource?
    @State private var savedCount = 0
    @State private var isFinishing = false
    @Environment(LibraryStore.self) private var library
    @State private var savedPack: LocatedPack?
    /// 画像の場所。はがす動きを、同じ場所から始める。
    @State private var place = CGRect.zero
    @State private var peeling: PeelSticker?
    @State private var isLeaving = false
    @State private var compareStart = Date.distantPast
    @State private var showsTemplates = false
    @State private var showsCanvas = false
    @State private var showsChat = false
    @State private var memory = PanelMemory()
    @State private var namesTemplate = false
    @State private var export: ExportedImage?
    @State private var exportedCount = 0
    @Environment(TemplateHistory.self) private var templates
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    init(request: EditorRequest, studio: StudioRepository, onClose: @escaping (LocatedPack, Bool) -> Void) {
        _model = State(initialValue: StickerEditorModel(pack: request.pack, stickerID: request.stickerID, studio: studio))
        startsTyping = request.startsTyping
        self.onClose = onClose
    }

    private var isLandscape: Bool { verticalSizeClass == .compact }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let insets = canvasInsets(proxy)
                EditorCanvas(model: model, insets: insets, onMove: { place = $0 })
                    .overlay(alignment: .bottom) { floatingControls.padding(.leading, insets.leading).padding(.trailing, insets.trailing).padding(.bottom, insets.bottom) }
                    .overlay(alignment: .top) { if let message = model.notice ?? hint { HintLabel(text: message).padding(.top, insets.top).padding(.trailing, insets.trailing).transition(.opacity) } }
                    .animation(DS.Motion.quick, value: model.notice ?? hint)
                    .ignoresSafeArea()
                    .overlay(alignment: .trailing) { if isLandscape, !model.isEnteringText { sidePanel } }
            }
            .ignoresSafeArea(.keyboard) // キーボードが出ても、画像は動かさない。
            .overlay(alignment: .bottom) { if model.isEnteringText { TextEntryBar(model: model).transition(.opacity) } } // シートの中で入力すると、シートが画面いっぱいに広がる。
            .animation(DS.Motion.quick, value: model.isEnteringText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .tint(DS.Palette.active)
        .opacity(isFinishing && peeling != nil ? 0 : 1) // 手帳に隠れている間に消し、入れ替わるときに透けないようにする。
        .overlay { if let peeling, let savedPack { PeelScene(sticker: peeling, pack: savedPack, stickerID: model.stickerID, origin: place) { order in Task { await finish(order) } }.compositingGroup().opacity(isLeaving ? 0 : 1) } }
        .overlay { if let activity = model.activity { ActivityOverlay(message: activity, onCancel: model.canCancel ? { model.cancelWork() } : nil) } }
        .sheet(isPresented: Binding(get: { showsPanel && !isLandscape && !model.isEnteringText }, set: { _ in })) { sheet }
        .environment(memory)
        .presentationBackground(peeling == nil ? AnyShapeStyle(.background) : AnyShapeStyle(.clear))
        .task {
            await model.load()
            if startsTyping, model.isLoaded, let text = model.document.layers.first(where: { $0.text != nil }) { model.choose(text.id); model.openHome(); model.editText() }
            showsPanel = true // 入力から始めるときに先に出すと、キーボードに押されて画面いっぱいに広がる。
        }
        .onAppear { if !startsTyping { showsPanel = true } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { model.commit(); Task { await model.saveDraft() } } }
        .interactiveDismissDisabled()
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in model.releaseMemory() }
        .feedback(.selection, trigger: model.tool)
        .feedback(.success, trigger: savedCount)
        .onChange(of: model.renamingLayer?.id) { if let layer = model.renamingLayer { name = layer.title } }
    }

    // MARK: 配置

    /// 下から出る標準のシート。しまうとタブバーだけが残り、画像を広く見られる。
    private var sheet: some View {
        panel
            .presentationDetents([StudioSheet.collapsed, StudioSheet.half, StudioSheet.tall], selection: $detent)
            .presentationBackgroundInteraction(.enabled)
            .presentationDragIndicator(.visible)
            .interactiveDismissDisabled()
            .tint(DS.Palette.active)
            .modifier(presentations)
    }

    /// 横向きでは縦の余裕がないため、右に置く。
    private var sidePanel: some View {
        panel
            .clipShape(.rect(cornerRadius: DS.Radius.large)).glassEffect(.regular, in: .rect(cornerRadius: DS.Radius.large))
            .frame(width: Self.sideWidth).padding(.bottom, DS.Space.s)
            .modifier(presentations)
    }

    private static let sideWidth: CGFloat = 380

    /// 画像は、半分の高さのシートに隠れない位置に固定する。シートを動かしても、画像は動かさない。
    private func canvasInsets(_ proxy: GeometryProxy) -> EdgeInsets {
        let safe = proxy.safeAreaInsets
        guard !isLandscape else { return EdgeInsets(top: safe.top, leading: safe.leading, bottom: safe.bottom, trailing: safe.trailing + Self.sideWidth) }
        let height = proxy.size.height + safe.top + safe.bottom
        return EdgeInsets(top: safe.top, leading: 0, bottom: height * StudioSheet.halfRatio, trailing: 0)
    }

    private var panel: some View {
        StudioPanel(model: model, usesTabBar: !isLandscape, onOpen: { if detent == StudioSheet.collapsed { withAnimation(DS.Motion.morph) { detent = StudioSheet.half } } }) { tool in
            if tool == .layers { LayersPanel(model: model) } else { PanelScroll { settings(tool) } } // 一覧は、中でスクロールして並べ替える。
        }
    }

    /// 確認やファイルの選択。シートが出ている間は、シートの上に重ねて出す。
    private var presentations: EditorPresentations {
        EditorPresentations(model: model, confirmsClose: $confirmsClose, renames: $renames, name: $name, showsTemplates: $showsTemplates, showsCanvas: $showsCanvas, showsChat: $showsChat, namesTemplate: $namesTemplate,
                            export: $export, exportedCount: $exportedCount, imageSource: $imageSource, exportName: exportName,
                            onSave: save, onClose: close, onSaveTemplate: saveTemplate, onFail: { showsPanel = false; dismiss() })
    }

    @ViewBuilder private var floatingControls: some View {
        if !model.tool.needsConfirmation || abs(model.zoom - 1) > 0.01 { HStack(spacing: DS.Space.s) {
            if model.arranges, let layer = model.selectedLayer, !layer.isSubject || model.canSwap(layer) { SelectionBar(model: model, layer: layer).transition(.scale(scale: 0.8, anchor: .leading).combined(with: .opacity)) }
            Spacer(minLength: 0)
            if abs(model.zoom - 1) > 0.01 { zoomButton.transition(.scale(scale: 0.8, anchor: .trailing).combined(with: .opacity)) }
            if !model.tool.needsConfirmation { compareButton }
        }
        .padding(.horizontal, DS.Grid.wideGap).padding(.bottom, DS.Space.s)
        .opacity(model.isEnteringText ? 0 : 1).allowsHitTesting(!model.isEnteringText).accessibilityHidden(model.isEnteringText)
        .animation(DS.Motion.panel, value: model.selectedLayerID) }
    }

    private var zoomButton: some View {
        Button { withAnimation(DS.Motion.morph) { model.resetZoom() } } label: {
            Text(model.zoom.formatted(.percent.precision(.fractionLength(0)))).font(.subheadline.weight(.semibold)).monospacedDigit()
                .padding(.horizontal, DS.Space.m).frame(minHeight: DS.Size.touch).contentShape(.capsule).glassEffect(.regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.xxxLarge).accessibilityLabel("全体を表示").accessibilityValue("\(Int(model.zoom * 100))%で表示中")
    }

    /// 画像に触れる前に決めておくことがある操作の案内。
    private var hint: String? {
        if model.picksCloneSource { return "コピー元を押してください" }
        if model.picksMaskColor { return "選びたい色を押してください" }
        if model.drawsShape { return "作りたい形を、指で囲んでください" }
        if model.drawsLasso { return "残したい部分を、指で囲んでください" }
        if model.startsPerforming { return model.performsText ? "文字をつかんで動かしてください" : "絵をつかんで動かしてください" }
        if model.startsTouching { return "残したいものを押すか、なぞってください" }
        return nil
    }

    // MARK: ツールバー

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("閉じる", systemImage: "xmark") {
                model.commit()
                if model.hasUnsavedChanges { confirmsClose = true } else { close(discarding: false) }
            }
            .tint(.primary).disabled(model.isEnteringText)
        }
        ToolbarItem(placement: .principal) { titleMenu }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("元に戻す", systemImage: "arrow.uturn.backward") { model.undo() }.disabled(!model.canUndo || model.isEnteringText).tint(.primary)
                .accessibilityValue(model.canUndo ? model.undoName ?? "" : "元に戻せる操作はありません")
            Button("やり直す", systemImage: "arrow.uturn.forward") { model.redo() }.disabled(!model.canRedo || model.isEnteringText).tint(.primary)
                .accessibilityValue(model.canRedo ? model.redoName ?? "" : "やり直せる操作はありません")
        }
        ToolbarItem(placement: .confirmationAction) {
            Button(action: save) { Text("保存").fontWeight(.semibold) }.buttonStyle(.glassProminent).disabled(!model.isLoaded || model.isEnteringText)
        }
    }

    /// 作品の名前と、保存の状態。押すと、作品全体の操作を出す。
    private var titleMenu: some View {
        Menu {
            Button("名前を変更", systemImage: "pencil") { name = model.document.name; renames = true }
            Button("キャンバスの設定", systemImage: "aspectratio") { showsCanvas = true }.disabled(model.tool.needsConfirmation)
            Section("表示") {
                Button("全体を表示", systemImage: "arrow.down.right.and.arrow.up.left") { withAnimation(DS.Motion.morph) { model.resetZoom() } }
                Button("原寸大で表示", systemImage: "1.magnifyingglass") { withAnimation(DS.Motion.morph) { model.resetZoom(); model.zoom = min(8, model.actualZoom) } }.disabled(model.tool == .crop)
                Button("トークでの見え方", systemImage: "bubble.left.and.bubble.right") { model.commit(); showsChat = true }
            }
            Section("テンプレート") {
                Button("テンプレートを適用", systemImage: "square.grid.2x2") { model.openHome(); showsTemplates = true }
                Button("テンプレートとして保存", systemImage: "square.and.arrow.down") { name = model.document.name; namesTemplate = true }
            }
            Section("ファイルに書き出す") {
                ForEach(StickerEditorModel.ExportFormat.allCases.filter { $0 == .png || model.document.isAnimated }) { format in
                    Button(model.document.isAnimated ? format.rawValue : "PNG", systemImage: format == .png ? "photo" : "film") { exportFile(format) }
                }
            }
        } label: {
            VStack(spacing: 0) {
                HStack(spacing: DS.Space.xs) {
                    Text(exportName).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                }
                Text(model.hasUnsavedChanges ? "下書き" : "保存済み").font(.caption2).foregroundStyle(.secondary)
            }
            .frame(minHeight: DS.Size.touch).contentShape(.rect)
        }
        .tint(.primary).disabled(!model.isLoaded || model.isEnteringText).dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityLabel(exportName).accessibilityValue(model.hasUnsavedChanges ? "下書き" : "保存済み")
    }

    private var compareButton: some View {
        // 押している間だけ元の画像を見せる。VoiceOverでは押すたびに切り替わる。
        OpticalIcon("square.split.2x1").frame(width: DS.Size.touch, height: DS.Size.touch).glassEffect(.regular.interactive(), in: .circle)
            .onLongPressGesture(minimumDuration: .infinity, perform: {}, onPressingChanged: { isPressing in
                model.isComparing = isPressing
                if isPressing { compareStart = .now } else if compareStart.timeIntervalSinceNow > -0.3 { model.notify("押している間、元の画像を表示します") }
            })
            .accessibilityElement().accessibilityLabel("元の画像と比較").accessibilityAddTraits(.isButton)
            .accessibilityAction { model.isComparing.toggle() }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    // MARK: 操作部

    @ViewBuilder private func settings(_ tool: EditorTool) -> some View {
        switch tool {
        case .crop: CropPanel(model: model)
        case .background: BackgroundPanel(model: model)
        case .eraser: EraserPanel(model: model)
        case .edge: EdgePanel(model: model)
        case .outline: OutlinePanel(model: model)
        case .adjust: AdjustPanel(model: model)
        case .filter: FilterPanel(model: model)
        case .texture: TexturePanel(model: model)
        case .text: TextPanel(model: model)
        case .shape: ShapePanel(model: model)
        case .canvas: CanvasPanel(model: model)
        case .corners: CornersPanel(model: model)
        case .color: ColorPanel(model: model)
        case .retouch: RetouchPanel(model: model)
        case .elements: AddPanel(model: model)
        case .draw: DrawPanel(model: model)
        case .mask: MaskPanel(model: model)
        case .layers: EmptyView()
        case .animation: AnimationPanel(model: model, imageSource: $imageSource)
        }
    }

    // MARK: テンプレートとファイル

    private var exportName: String { model.document.name.isEmpty ? "スタンプ" : model.document.name }

    private func exportFile(_ format: StickerEditorModel.ExportFormat) {
        model.run { if let data = await model.exportFile(format) { export = ExportedImage(data: data, type: format == .gif ? .gif : .png) } }
    }

    private func saveTemplate() {
        do {
            var template = StickerTemplate(name: name.trimmed.isEmpty ? "自作テンプレート" : name.trimmed, from: model.document)
            template.look.layers = template.look.layers.isEmpty ? [.subject] : template.look.layers
            try templates.add(template)
            savedCount += 1
        } catch { model.errorMessage = error.localizedDescription }
    }

    // MARK: 終了

    private func save() {
        Task {
            guard let pack = await model.save() else { return }
            savedCount += 1
            savedPack = pack
            showsPanel = false
            // 動きを減らす設定やVoiceOverでは、そのまま閉じる。
            if Preferences.shared.peelsAfterSaving, !reduceMotion, !UIAccessibility.isVoiceOverRunning, let sticker = await model.peel() { peeling = sticker } else { await finish(pack.pack.stickers.map(\.id)) }
        }
    }

    /// 貼った順番を残して閉じる。
    private func finish(_ order: [String]) async {
        guard var pack = savedPack, !isFinishing else { return }
        isFinishing = true
        if order != pack.pack.stickers.map(\.id) { do { pack = try await model.studio.reorder(pack.id, stickerIDs: order) } catch { model.errorMessage = error.localizedDescription } }
        library.focusedSticker = (pack.id, model.stickerID)
        onClose(pack, true)
        guard peeling != nil else { return dismiss() }
        // 下の手帳が同じページを開くのを待ってから、重ねたまま入れ替える。
        try? await Task.sleep(for: .milliseconds(650))
        withAnimation(DS.Motion.quick) { isLeaving = true } completion: { withTransaction(\.disablesAnimations, true) { dismiss() } }
    }

    private func close(discarding: Bool) {
        model.stopPlaying()
        Task {
            if discarding { await model.discard() } else { await model.saveDraft() }
            onClose(model.pack, false)
            showsPanel = false
            dismiss()
        }
    }
}

/// 「ファイル」に保存する画像。
struct ExportedImage: FileDocument {
    static let readableContentTypes: [UTType] = [.png, .gif]
    let data: Data
    let type: UTType

    init(data: Data, type: UTType) { (self.data, self.type) = (data, type) }
    init(configuration: ReadConfiguration) throws { (data, type) = (configuration.file.regularFileContents ?? Data(), configuration.contentType) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

private struct HintLabel: View {
    let text: String
    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.m).glassEffect(.regular, in: .capsule)
            .padding(DS.Space.m).allowsHitTesting(false)
    }
}

/// 編集画面から出す確認、名前の入力、ファイルの選択。
private struct EditorPresentations: ViewModifier {
    @Bindable var model: StickerEditorModel
    @Binding var confirmsClose: Bool
    @Binding var renames: Bool
    @Binding var name: String
    @Binding var showsTemplates: Bool
    @Binding var showsCanvas: Bool
    @Binding var showsChat: Bool
    @Binding var namesTemplate: Bool
    @Binding var export: ExportedImage?
    @Binding var exportedCount: Int
    @Binding var imageSource: ImagePickSource?
    let exportName: String
    let onSave: () -> Void
    let onClose: (Bool) -> Void
    let onSaveTemplate: () -> Void
    let onFail: () -> Void
    @Environment(TemplateHistory.self) private var templates

    func body(content: Content) -> some View {
        content
            .actionFeedback("ファイルに書き出しました", trigger: exportedCount)
            .sheet(isPresented: $showsTemplates) {
                TemplateSheet(preview: { await model.templatePreview($0) }) { template in templates.use(template.id); Task { await model.apply(template) } }
            }
            .sheet(isPresented: $showsCanvas) { CanvasSheet(model: model) }
            .sheet(isPresented: $showsChat) { ChatPreview(model: model) }
            .fileExporter(isPresented: Binding(get: { export != nil }, set: { if !$0 { export = nil } }), document: export, contentType: export?.type ?? .png, defaultFilename: exportName) { result in
                switch result { case .success: exportedCount += 1; case .failure(let error): model.errorMessage = error.localizedDescription }
            }
            .imagePicker($imageSource) { urls in Task { await model.addFrames(urls); ImagePicking.discard(urls) } }
            // 同じビューに2つ付けると片方のファイル選択しか開かないので、分けて付ける。
            .background { Color.clear.imagePicker($model.swapSource, allowsMultiple: false) { urls in model.run { await model.swapImage(with: urls[0]); ImagePicking.discard(urls) } } }
            .alert("変更を保存しますか？", isPresented: $confirmsClose) {
                Button("保存") { onSave() }
                Button("下書きとして残す") { onClose(false) }
                Button("変更を破棄", role: .destructive) { onClose(true) }
                Button("キャンセル", role: .cancel) {}
            } message: { Text("下書きは、次にこのスタンプを開いたときに続きから編集できます。") }
            .alert("テンプレートとして保存", isPresented: $namesTemplate) {
                TextField("テンプレートの名前", text: $name)
                Button("キャンセル", role: .cancel) {}
                Button("保存") { onSaveTemplate() }
            } message: { Text("縁取り、色、文字、図形を保存します。写真は含めません。") }
            .alert("編集できませんでした", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
                Button("OK", role: .cancel) { if !model.isLoaded { onFail() } }
            } message: { Text(model.errorMessage ?? "") }
            .alert(model.cutoutFailure?.title ?? "", isPresented: Binding(get: { model.cutoutFailure != nil }, set: { if !$0 { model.cutoutFailure = nil } }), presenting: model.cutoutFailure) { failure in
                if failure.canWiden { Button("自動で探し直す") { model.run { await model.detectSubjects() } } }
                Button("指で囲む") { model.drawsLasso = true }
                Button("消しゴムで消す") { model.select(.eraser) }
                Button("キャンセル", role: .cancel) {}
            } message: { _ in Text("背景は、手動でも消せます。") }
            .alert("スタンプの名前", isPresented: $renames) {
                TextField("名前", text: $name)
                Button("キャンセル", role: .cancel) {}
                Button("変更") { model.edit { $0.name = name.trimmed } }
            }
            .alert("レイヤーの名前", isPresented: Binding(get: { model.renamingLayer != nil }, set: { if !$0 { model.renamingLayer = nil } }), presenting: model.renamingLayer) { layer in
                TextField("名前", text: $name)
                Button("キャンセル", role: .cancel) {}
                Button("変更") { model.edit { $0.updateLayer(layer.id) { $0.name = name.trimmed } } }
            }
    }
}
