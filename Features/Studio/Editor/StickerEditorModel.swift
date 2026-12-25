import CoreGraphics
import ImageIO
import Observation
import SwiftUI

/// スタンプ編集画面の状態。レシピの変更、取り消し、プレビュー、下書きの保存を受け持つ。
@MainActor @Observable
final class StickerEditorModel {
    struct Preview {
        var image: CGImage
        var stage: StickerRenderer.Stage
    }

    /// 1つの操作の前の状態と、操作の名前。
    private struct Step {
        var document: StickerEditDocument
        var name: String?
    }

    private struct Session {
        var document: StickerEditDocument
        /// 始めたときの履歴の深さ。
        var depth: Int
        /// 終えたあとに戻るツール。
        var previous: EditorTool
    }

    struct CutoutFailure {
        let title: String
        /// 探すものを限っていたので、「自動」なら見つかるかもしれない。
        let canWiden: Bool
    }

    private(set) var pack: LocatedPack
    let stickerID: String
    private(set) var document: StickerEditDocument
    private(set) var isLoaded = false
    private(set) var tool = EditorTool.canvas
    private(set) var preview: Preview?
    private(set) var frameThumbnails: [UUID: CGImage] = [:]
    private(set) var filterThumbnails: [FilterSettings.Kind: CGImage] = [:]
    /// 時間のかかる処理の説明。nilなら操作できる。
    var activity: String?
    /// 進行中の処理を、利用者がやめられるか。
    private(set) var canCancel = false
    private(set) var isPlaying = false
    var errorMessage: String?
    /// 文字だけのスタンプで、主役の画像が透明な土台になっているか。見えないので、触れても選ばない。
    private(set) var hasBlankSubject = false
    var frameIndex = 0 { didSet { if frameIndex != oldValue { render() } } }
    /// 切り取り・背景・消しゴムを、すべてのコマに適用するか。
    var appliesToAllFrames = true
    var isComparing = false { didSet { if isComparing != oldValue { render() } } }
    /// 文字を入力中。
    private(set) var isEnteringText = false
    /// 入れ替える画像を選んでいる場所。
    var swapSource: ImagePickSource?
    /// 名前を変えようとしているレイヤー。
    var renamingLayer: StickerLayer?
    private(set) var layerThumbnails: [UUID: CGImage] = [:]
    /// 画像の上や一覧で選んだレイヤー。nilなら何も選んでいない。
    var selectedLayerID: UUID? { didSet { if selectedLayerID != oldValue { followSelection(); render() } } }
    var backdrop = PreviewBackdrop.checker { didSet { if backdrop != oldValue { render() } } }
    var backdropColor = RGBAColor(red: 0.2, green: 0.55, blue: 1)
    /// 「元の背景」を選んだときに、後ろへ薄く見せる画像。
    private(set) var original: CGImage?
    var eraserMode = EraserStroke.Mode.erase
    /// 画面上でのブラシの直径（ポイント）。
    var brushSize = 28.0
    var brushHardness = 0.8
    var brushOpacity = 1.0
    var retouchKind = RetouchStroke.Kind.heal
    /// コピーの筆で写し取る位置（元画像の中での位置）。
    var cloneSource: CGPoint?
    var picksCloneSource = false
    var drawingColor = RGBAColor(red: 0.95, green: 0.2, blue: 0.2)
    var drawsEraser = false
    /// 指で囲んで、自由な形を作っている途中か。
    var drawsShape = false
    var maskMode = EraserStroke.Mode.restore
    /// 画像に触れて、選ぶ色を決める途中か。
    var picksMaskColor = false
    /// 残す部分を指で囲んでいるか。1度囲むと終わる。
    var drawsLasso = false
    /// 絵に合う言葉の提案。
    var suggestedWords: [String] = []
    @ObservationIgnored var suggestionSource: StickerEditDocument?
    /// 触れたものを切り抜く操作を始めたか。
    var startsTouching = false
    /// 触れたものを残すか。falseなら消す。
    var touchKeeps = true
    /// 画像に触れて、残すものを選んでいるか。
    var picksByTouch: Bool { touchEngine != nil && !drawsLasso && (startsTouching || (frame.background.method == .touch && !frame.background.masks.isEmpty)) }
    @ObservationIgnored let touchEngine: (any TouchSegmenting)?
    /// 自動で切り抜けなかったときの、次の操作の案内。
    var cutoutFailure: CutoutFailure?
    var colorTolerance = 0.12
    var showsSafeArea = false
    /// 動かしているものを、中央やほかのレイヤーに吸い付ける。
    var snaps = Preferences.shared.snaps { didSet { Preferences.shared.snaps = snaps } }
    /// 手描きの線のぶれを抑える強さ。
    var drawingSmoothing = 0.3
    var drawingBrush = DrawingStroke.Brush.pen
    /// 画面での表示の拡大。画像そのものの大きさは変えない。
    var zoom = 1.0
    var pan = CGSize.zero
    /// 画像の1ピクセルを、画面の1ピクセルで表示する拡大率。
    var actualZoom = 1.0

    /// 指で動きを付ける準備ができているか。
    var startsPerforming = false
    /// 指で付けている途中の動き。
    private(set) var performance: MotionRecorder?
    @ObservationIgnored private var performedPart: WritableKeyPath<AnimationSettings, PartMotion> = \.picture
    @ObservationIgnored private var finger = FrameMotion()
    @ObservationIgnored private var performTask: Task<Void, Never>?

    // 設定パネルで開いているページ。ツールを切り替えても覚えておく。
    var textPage = TextPanel.Page.style
    var shapePage = ShapePanel.Page.shape
    /// 素材の一覧で選んでいる分類。nilなら図形。
    var assetGroup: SampleArt.Group? = .effects
    var edgePart = EdgePart.outline
    var motionPage = AnimationPanel.Page.picture
    var colorPage = ColorPanel.Page.curves
    @ObservationIgnored private var lastMembers: [StudioTool: EditorTool] = [:]

    @ObservationIgnored let studio: StudioRepository
    @ObservationIgnored let renderer = StickerRenderer()
    @ObservationIgnored private var saved: StickerEditDocument?
    private var undoStack: [Step] = []
    private var redoStack: [Step] = []
    /// 操作の途中で、まだ履歴に入れていない変更の始点。
    private var pending: StickerEditDocument?
    /// 「完了」か「キャンセル」で終える操作を始めたときの状態。
    private var session: Session?
    /// 文字の入力を始めたときの状態。
    private var textSession: Session?
    /// 終わったことの短い知らせ。少し経つと消える。
    private(set) var notice: String?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var needsRender = false
    @ObservationIgnored private var renderTask: Task<Void, Never>?
    @ObservationIgnored private var commitTask: Task<Void, Never>?
    @ObservationIgnored private var draftTask: Task<Void, Never>?
    @ObservationIgnored private var thumbnailTask: Task<Void, Never>?
    @ObservationIgnored private var playTask: Task<Void, Never>?
    @ObservationIgnored private var maskCache: [String: MaskImage] = [:]
    @ObservationIgnored private var workTask: Task<Void, Never>?

    init(pack: LocatedPack, stickerID: String, studio: StudioRepository, touchEngine: (any TouchSegmenting)? = TouchCutout.engine) {
        self.touchEngine = touchEngine
        self.pack = pack
        self.stickerID = stickerID
        self.studio = studio
        document = StickerEditDocument(frames: [EditFrame(asset: "", width: 1, height: 1, contentHash: "")])
    }

    var assets: URL { StudioFiles(pack: pack.directory, stickerID: stickerID).assets }
    /// 表示中のコマ。
    var currentFrame: EditFrame { document.frames[min(frameIndex, document.frames.count - 1)] }
    /// パネルで操作する対象。何も選んでいなければ主役の画像。
    var activeLayer: StickerLayer { selectedLayer ?? document.layers.first(where: \.isSubject) ?? .subject }
    var selectedLayer: StickerLayer? { document.layers.first { $0.id == selectedLayerID } }
    /// 切り取りや切り抜きの対象になる画像レイヤー。nilなら主役の画像。
    var imageLayerID: UUID? { selectedLayer?.image == nil ? nil : selectedLayerID }
    /// 切り取りや切り抜きの対象になる画像。
    var frame: EditFrame { document.frame(frameIndex, layer: imageLayerID) }
    /// 色を変えるレイヤー。nilなら主役の画像。
    var colorLayerID: UUID? { selectedLayer.map { $0.image != nil || $0.isAdjustment } == true ? selectedLayerID : nil }
    var canUndo: Bool { !undoStack.isEmpty || pending != nil }
    var canRedo: Bool { !redoStack.isEmpty }
    /// 次に戻る操作とやり直す操作の名前。描いている途中では調べない。
    var undoName: String? { pending == nil ? undoStack.last.map { $0.name ?? document.changeName(from: $0.document) } : nil }
    var redoName: String? { redoStack.last?.name }
    var hasUnsavedChanges: Bool { isLoaded && saved.map { !$0.hasSameContent(as: document) } ?? true }
    var stage: StickerRenderer.Stage { isComparing ? .original : tool == .crop ? .uncropped(longSide: 1_024, layer: imageLayerID)
        : backdrop == .mask && tool.group == .cutout ? .mask(layer: imageLayerID) : .final }

    func load() async {
        guard !isLoaded else { return }
        do {
            document = try await studio.load(stickerID, in: pack).document
            saved = await studio.savedDocument(stickerID, in: pack)
            isLoaded = true
            try await openFirstTool()
            render()
            refreshThumbnails()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// 開いてすぐに使いそうなものを出す。
    private func openFirstTool() async throws {
        if document.isAnimated { return select(.animation) }
        let image = try await renderer.sourceImage(frame, assets: assets)
        if image.isOpaque, frame.background.masks.isEmpty, frame.eraserStrokes.isEmpty { return select(.background) } // 背景のある写真は、切り抜きから。
        hasBlankSubject = try !Raster(image, width: 64, height: 64).hasVisiblePixels
        if hasBlankSubject, let layer = document.layers.last(where: { !$0.isSubject && !$0.isAdjustment }) { selectedLayerID = layer.id } // 文字だけのスタンプは、その文字を選んでおく。
    }

    // MARK: 変更と履歴

    /// 操作の途中の変更。しばらく続かなければ、1つの操作として履歴に入れる。
    func change(_ body: (inout StickerEditDocument) -> Void) {
        guard isLoaded else { return }
        var next = document
        body(&next)
        guard next != document else { return }
        if pending == nil { pending = document }
        document = next
        stopPlaying()
        render()
        commitTask?.cancel()
        commitTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { self?.commit() }
        }
    }

    /// ここまでの変更を1つの操作として確定する。
    func commit() {
        commitTask?.cancel()
        guard let start = pending else { return }
        pending = nil
        guard !start.hasSameContent(as: document) else { return }
        undoStack.append(Step(document: start))
        if undoStack.count > 100 {
            undoStack.removeFirst()
            session?.depth = max(0, (session?.depth ?? 0) - 1)
            textSession?.depth = max(0, (textSession?.depth ?? 0) - 1)
        }
        redoStack = []
        didCommit()
    }

    /// - Parameter name: 前後を比べても分からない操作の名前。
    func edit(_ name: String? = nil, _ body: (inout StickerEditDocument) -> Void) {
        commit()
        let depth = undoStack.count
        change(body)
        commit()
        if let name, undoStack.count > depth { undoStack[undoStack.count - 1].name = name }
    }

    /// 画像そのものへの編集。範囲の設定に応じて、今のコマかすべてのコマに反映する。
    func changeFrame(_ body: (inout EditFrame) -> Void) { change { changeFrames(in: &$0, body) } }

    private func changeFrames(in document: inout StickerEditDocument, _ body: (inout EditFrame) -> Void) {
        if let id = imageLayerID {
            document.updateLayer(id) { layer in
                guard var image = layer.image else { return }
                body(&image)
                layer.content = .image(image)
            }
        } else {
            let current = currentFrame.id
            for index in document.frames.indices where appliesToAllFrames || document.frames[index].id == current { body(&document.frames[index]) }
        }
    }

    func binding<Value>(_ path: WritableKeyPath<StickerEditDocument, Value>) -> Binding<Value> {
        Binding(get: { self.document[keyPath: path] }, set: { value in self.change { $0[keyPath: path] = value } })
    }

    func frameBinding<Value>(_ path: WritableKeyPath<EditFrame, Value>) -> Binding<Value> {
        Binding(get: { self.frame[keyPath: path] }, set: { value in self.changeFrame { $0[keyPath: path] = value } })
    }

    func undo() {
        commit()
        guard let step = undoStack.popLast() else { return }
        let name = step.name ?? document.changeName(from: step.document)
        redoStack.append(Step(document: document, name: name))
        restore(step.document)
        // 始める前まで戻ったら、キャンセルで戻る先もそこに合わせる。
        if let depth = session?.depth, undoStack.count < depth { session?.document = document; session?.depth = undoStack.count }
        notify("「\(name)」を元に戻しました")
    }

    func redo() {
        guard let step = redoStack.popLast() else { return }
        undoStack.append(Step(document: document, name: step.name))
        restore(step.document)
        notify("「\(step.name ?? "編集")」をやり直しました")
    }

    private func restore(_ value: StickerEditDocument) {
        document = value
        frameIndex = min(frameIndex, value.frames.count - 1)
        if selectedLayer == nil { selectedLayerID = nil }
        if !tool.needsConfirmation, !members(of: tool.group).contains(tool) { select(members(of: tool.group).first ?? .canvas) } // 使えなくなった設定を開いたままにしない。
        stopPlaying()
        render()
        didCommit()
    }

    /// 終わったことを短く知らせる。
    func notify(_ message: String) {
        notice = message
        AccessibilityNotification.Announcement(message).post()
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    private func didCommit() {
        refreshThumbnails()
        draftTask?.cancel()
        draftTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { await self?.saveDraft() }
        }
    }

    // MARK: ツール

    /// タブを開く。今の選択に使えなければ、主役の画像を対象にする。
    func open(_ group: StudioTool) {
        guard tool.group != group else { return }
        if group == .decorate { // 文字や図形を選んでいればその設定、いなければ追加から始める。
            let home = selectedLayer?.strokes == nil ? EditorTool.home(for: activeLayer) : .draw
            return select(home.group == .decorate ? home : .elements)
        }
        let needed = group == .cutout ? [group.members[0]] : group.members
        if !needed.contains(where: { $0.supports(activeLayer) }) { selectedLayerID = nil }
        let usable = members(of: group)
        if let member = lastMembers[group].flatMap({ usable.contains($0) ? $0 : nil }) ?? usable.first { select(member) }
    }

    /// タブの中で、今の選択に使えるもの。対象がないと意味のない設定は、対象ができてから出す。
    func members(of group: StudioTool) -> [EditorTool] {
        group.members.filter { member in
            guard member.supports(activeLayer) else { return false }
            return switch member {
            case .text: selectedLayer?.text != nil
            case .shape: selectedLayer?.shape != nil
            case .draw: selectedLayer?.strokes != nil || tool == .draw
            case .edge: !frame.background.activeMasks.isEmpty
            case .mask: mask != nil || tool == .mask
            default: true
            }
        }
    }

    /// タブの中で切り替える。
    func use(_ member: EditorTool) {
        if member == .draw, selectedLayer?.strokes == nil { startDrawing() } else { select(member) }
    }

    func select(_ tool: EditorTool) {
        commit()
        if !tool.needsConfirmation { session = nil } else if tool != self.tool {
            session = Session(document: document, depth: undoStack.count, previous: self.tool.needsConfirmation ? session?.previous ?? .canvas : self.tool)
        }
        if (tool == .crop) != (self.tool == .crop) { resetZoom() } // 切り取りでは、違う範囲を表示する。
        self.tool = tool
        if !tool.needsConfirmation { lastMembers[tool.group] = tool }
        stopPlaying()
        cancelPerforming()
        (drawsLasso, startsTouching, touchKeeps) = (false, false, true)
        if tool != .retouch { picksCloneSource = false }
        if tool != .elements, tool != .shape { drawsShape = false }
        if tool != .mask { picksMaskColor = false }
        if tool.group != .cutout { backdrop = .checker }
        if tool == .filter { refreshFilterThumbnails() }
        render()
    }

    /// 選んでいるものの基本のツールに戻る。
    func openHome() { select(.home(for: activeLayer)) }

    /// 選んだものに合わせて、使うツールを切り替える。使い続けられるツールなら変えない。
    private func followSelection() {
        guard isLoaded, tool != .layers else { return }
        let home = EditorTool.home(for: activeLayer)
        if !tool.supports(activeLayer) || (tool == .canvas && home != .canvas) || ((tool == .text || tool == .shape) && home != tool)
            || (tool == .draw && selectedLayer.map { $0.strokes == nil } == true) || (tool == .elements && selectedLayer != nil) { select(home) }
    }

    // MARK: 完了とキャンセル

    /// 切り取りや変形を終えて、前のツールに戻る。
    /// - Parameter cancels: trueなら、始める前の状態に戻す。
    func finishSession(cancels: Bool) {
        guard let session else { return }
        end(session, cancels: cancels)
        select(members(of: session.previous.group).contains(session.previous) ? session.previous : .home(for: activeLayer))
    }

    /// 始めてからの変更を、なかったことにするか、1回で元に戻せる1つの操作にまとめる。
    private func end(_ session: Session, cancels: Bool) {
        if !cancels {
            commit()
            undoStack.removeLast(max(0, undoStack.count - session.depth - 1))
            return
        }
        commitTask?.cancel()
        pending = nil
        undoStack.removeLast(max(0, undoStack.count - session.depth))
        guard !session.document.hasSameContent(as: document) else { return }
        redoStack = []
        restore(session.document)
    }

    /// 文字を足して、すぐに入力を始める。
    func startText() {
        commit()
        textSession = Session(document: document, depth: undoStack.count, previous: tool)
        addText()
        openHome()
        isEnteringText = true
    }

    /// 選んでいる文字を入力し直す。
    func editText() {
        guard selectedLayer?.text != nil, selectedLayer?.isLocked == false else { return }
        commit()
        textSession = Session(document: document, depth: undoStack.count, previous: tool)
        isEnteringText = true
    }

    /// 入力を終える。何も入力しなかった文字は残さない。
    func finishText(cancels: Bool, isEmpty: Bool) {
        guard isEnteringText, let entry = textSession else { return }
        (isEnteringText, textSession) = (false, nil)
        let id = selectedLayer?.text == nil ? nil : selectedLayerID, isNew = id.map { id in !entry.document.layers.contains { $0.id == id } } ?? false
        end(entry, cancels: cancels || (isEmpty && isNew))
        if isEmpty, !cancels, !isNew, let id { removeLayer(id) }
        if isNew, selectedLayer == nil { select(entry.previous.needsConfirmation ? .elements : entry.previous) }
    }

    // MARK: 初期値に戻す

    /// 開いている設定に、戻せる変更があるか。
    /// すべてのコマか、今のコマだけかを選べるか。
    var hasFrameScope: Bool { document.isAnimated && imageLayerID == nil }

    var canReset: Bool {
        guard isLoaded, tool.hasReset else { return false }
        var copy = document
        reset(&copy)
        return !copy.hasSameContent(as: document)
    }

    /// 開いている設定だけを初期値に戻す。「元に戻す」で取り消せる。
    func resetTool() { edit("\(tool.title)のリセット", reset) }

    private func reset(_ document: inout StickerEditDocument) {
        let new = AdjustmentSettings()
        func look(_ body: (inout AdjustmentSettings) -> Void) {
            if let id = colorLayerID, id != StickerLayer.subjectID { document.updateLayer(id) { body(&$0.adjustments) } } else { body(&document.adjustments) }
        }
        func edge(_ part: EdgePart) {
            let outline = activeLayer.text == nil ? OutlineSettings() : StickerLayer.text().outline
            let id = decoratedID.flatMap { $0 == StickerLayer.subjectID ? nil : $0 }
            switch (part, id) {
            case (.outline, let id?): document.updateLayer(id) { $0.outline = outline }
            case (.outline, nil): document.outline = outline
            case (.shadow, let id?): document.updateLayer(id) { $0.shadow = ShadowSettings() }
            case (.shadow, nil): document.shadow = ShadowSettings()
            }
        }
        let layerID = activeLayer.id
        switch tool {
        case .background: changeFrames(in: &document) { $0.background = BackgroundRemovalSettings() }
        case .eraser: changeFrames(in: &document) { $0.eraserStrokes = [] }
        case .retouch: changeFrames(in: &document) { $0.retouches = [] }
        case .crop: changeFrames(in: &document) { $0.crop = CropParameters() }
        case .edge:
            changeFrames(in: &document) {
                ($0.background.expansion, $0.background.feather, $0.background.smoothing, $0.background.contrast) = (0, 0, 0, 0)
                $0.background.useRecommendedEdges()
            }
        case .filter:
            if let id = colorLayerID, id != StickerLayer.subjectID { document.updateLayer(id) { $0.filter = FilterSettings() } } else { document.filter = FilterSettings() }
        case .adjust:
            look {
                ($0.exposure, $0.brightness, $0.contrast, $0.highlights, $0.shadows, $0.whites, $0.blacks) = (0, 0, 0, 0, 0, 0, 0)
                ($0.saturation, $0.vibrance, $0.temperature, $0.tint) = (0, 0, 0, 0)
            }
        case .texture: look { ($0.blur, $0.sharpness, $0.clarity, $0.noiseReduction, $0.vignette, $0.grain) = (0, 0, 0, 0, 0, 0) }
        case .color:
            look {
                switch colorPage {
                case .curves: $0.curves = new.curves
                case .levels: $0.levels = new.levels
                case .hues: $0.hues = new.hues
                case .balance: $0.balance = new.balance
                case .selective: $0.selective = new.selective
                case .gradient: $0.gradientMap = new.gradientMap
                }
            }
        case .outline: edge(edgePart)
        case .corners:
            if imageLayerID == nil { document.canvas.corners = [] } else { document.updateLayer(layerID) { $0.corners = [] } }
        case .canvas:
            if layerID == StickerLayer.subjectID {
                var canvas = CanvasSettings()
                (canvas.width, canvas.height, canvas.corners) = (document.canvas.width, document.canvas.height, document.canvas.corners)
                document.canvas = canvas
                document.adjustments.opacity = 1
            } else { document.updateLayer(layerID) { ($0.rotation, $0.opacity, $0.blend) = (0, 1, .normal) } }
        case .text:
            if textPage == .outline { edge(.outline) } else if textPage == .shadow { edge(.shadow) } else {
                document.updateLayer(layerID) { layer in
                    guard var text = layer.text else { return }
                    let new = TextStyle()
                    switch textPage {
                    case .style:
                        let plain = StickerLayer.text()
                        (text.fontName, text.isBold, text.isItalic, text.letterSpacing) = (new.fontName, new.isBold, new.isItalic, new.letterSpacing)
                        (text.color, text.endColor, text.background, text.plate) = (new.color, new.endColor, new.background, new.plate)
                        (text.curve, text.depth, text.depthColor, text.warp, text.warpAmount) = (new.curve, new.depth, new.depthColor, new.warp, new.warpAmount)
                        (layer.outline, layer.shadow) = (plain.outline, plain.shadow)
                    case .font:
                        (text.fontName, text.isBold, text.isItalic, text.alignment) = (new.fontName, new.isBold, new.isItalic, new.alignment)
                    case .size: (text.size, text.letterSpacing, text.lineSpacing) = (hasBlankSubject ? TextStyle.aloneSize : new.size, new.letterSpacing, new.lineSpacing)
                    case .color: (text.color, text.endColor, text.background, text.plate) = (new.color, new.endColor, new.background, new.plate)
                    case .shape: (text.curve, text.depth, text.depthColor, text.warp, text.warpAmount) = (new.curve, new.depth, new.depthColor, new.warp, new.warpAmount)
                    case .outline, .shadow: break
                    }
                    layer.content = .text(text)
                }
            }
        case .shape:
            if shapePage == .outline { edge(.outline) } else if shapePage == .shadow { edge(.shadow) } else {
                document.updateLayer(layerID) { layer in
                    guard var shape = layer.shape else { return }
                    let new = shape.kind.initial
                    if shapePage == .shape { (shape.cornerRadius, shape.pointCount) = (new.cornerRadius, new.pointCount) } else {
                        (shape.fill, shape.endColor, shape.strokeColor, shape.strokeWidth) = (new.fill, new.endColor, new.strokeColor, new.strokeWidth)
                    }
                    layer.content = .shape(shape)
                }
            }
        case .elements, .draw, .layers, .mask, .animation: break
        }
    }

    /// 画像の上のものを、選んだり動かしたりできる状態か。
    var arranges: Bool {
        switch tool {
        case .text, .outline, .layers, .canvas: true
        case .elements, .shape: !drawsShape
        default: false
        }
    }

    func resetZoom() { (zoom, pan) = (1, .zero) }

    // MARK: 保存

    /// 下書きを保存する。保存済みの内容と同じなら、残っている下書きを消す。
    func saveDraft() async {
        draftTask?.cancel()
        guard isLoaded, activity == nil else { return }
        do {
            if hasUnsavedChanges { try await studio.saveDraft(document, stickerID: stickerID, in: pack) } else {
                try? FileManager.default.removeItem(at: StudioFiles(pack: pack.directory, stickerID: stickerID).draft)
            }
        } catch {
            errorMessage = "編集内容を自動保存できませんでした。\(error.localizedDescription)"
        }
    }

    func save() async -> LocatedPack? {
        commit()
        draftTask?.cancel()
        stopPlaying()
        activity = "保存しています"
        defer { activity = nil }
        do {
            let saving = document // 保存の間に変わった分は、保存済みにしない。
            let result = try await studio.save(saving, stickerID: stickerID, in: pack)
            saved = saving
            return result
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func discard() async {
        commitTask?.cancel()
        draftTask?.cancel()
        pending = nil
        isLoaded = false // この後に遅れて下書きが書かれないようにする。
        do { try await studio.discardDraft(stickerID, in: pack) } catch { errorMessage = error.localizedDescription }
    }

    /// 保存した絵を、はがせるシールにする。
    func peel() async -> PeelSticker? {
        stopPlaying()
        if stage != .final { select(.canvas) }
        resetZoom()
        guard let image = try? await renderer.render(document.resting, frame: 0, assets: assets).cgImage() else { return nil }
        return PeelSticker(image)
    }

    // MARK: 指で動かす

    /// - Parameter path: 動かすのが、絵か文字か。
    func startPerforming(_ path: WritableKeyPath<AnimationSettings, PartMotion>) {
        performedPart = path
        commit()
        stopPlaying()
        frameIndex = 0
        startsPerforming = true
        render()
    }

    func cancelPerforming() {
        performTask?.cancel()
        (startsPerforming, performance, performTask) = (false, nil, nil)
        render()
    }

    var performsText: Bool { performedPart == \.text }

    /// 触れたところから記録を始める。
    func beginPerforming() {
        (startsPerforming, finger, performance) = (false, FrameMotion(), MotionRecorder())
        performTask = Task { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled, let self, performance != nil else { return }
                let now = ContinuousClock.now
                performance?.step(to: finger, by: (now - last) / .seconds(1))
                last = now
                render()
                if performance?.isFull == true { finishPerforming() }
            }
        }
    }

    func perform(_ change: (inout FrameMotion) -> Void) { change(&finger) }

    /// 記録した動きを付けて、すぐに再生する。
    func finishPerforming() {
        guard let traced = performance?.finished() else { return }
        cancelPerforming()
        if traced.isEmpty { startPerforming(performedPart) } else { setMotion(performedPart) { $0.traced = traced } }
    }

    /// 動かしている途中の絵。指に遅れないよう、小さく描く。
    private func performed(_ motion: FrameMotion) -> StickerEditDocument {
        var copy = Self.reduced(document.resting, side: 512)
        copy.animation[keyPath: performedPart].traced = [motion]
        return copy
    }

    // MARK: プレビュー

    /// 描画中に次の変更が来たら、途中の状態は飛ばして最新の内容だけを描く。
    private func render() {
        guard isLoaded, !isPlaying else { return }
        needsRender = true
        guard renderTask == nil else { return }
        renderTask = Task {
            while needsRender {
                needsRender = false
                let (document, index, stage, showsOriginal) = (performance.map { performed($0.current) } ?? (tool == .animation ? document : document.resting), min(frameIndex, document.frames.count - 1), stage, backdrop == .original)
                do {
                    let image = try await renderer.render(document, frame: index, assets: assets, stage: stage).cgImage()
                    original = showsOriginal ? try await renderer.render(document, frame: index, assets: assets, stage: .original).cgImage() : nil
                    if !isPlaying { preview = Preview(image: image, stage: stage) }
                } catch {
                    if !error.isCancellation { errorMessage = error.localizedDescription }
                }
            }
            renderTask = nil
        }
    }

    /// 位置と大きさを割合で持っているので、キャンバスを小さくするだけで縮小版を描ける。
    static func reduced(_ document: StickerEditDocument, side: Int) -> StickerEditDocument {
        var document = document
        let scale = min(1, Double(side) / Double(max(document.canvas.width, document.canvas.height)))
        document.canvas.width = max(1, Int(Double(document.canvas.width) * scale))
        document.canvas.height = max(1, Int(Double(document.canvas.height) * scale))
        return document
    }

    private func refreshThumbnails() {
        thumbnailTask?.cancel()
        if !document.isAnimated { frameThumbnails = [:] }
        let small = Self.reduced(document, side: 96), index = min(frameIndex, document.frames.count - 1)
        thumbnailTask = Task { [renderer, assets] in
            var layers: [UUID: CGImage] = [:]
            for layer in small.layers where layer.isSubject || layer.image != nil {
                guard !Task.isCancelled else { return }
                var alone = small.resting
                for i in alone.layers.indices {
                    alone.layers[i].isVisible = alone.layers[i].id == layer.id
                    if alone.layers[i].id == layer.id, !layer.isSubject { (alone.layers[i].position, alone.layers[i].scale, alone.layers[i].isClipped) = (CGPoint(x: 0.5, y: 0.5), 1, false) }
                }
                layers[layer.id] = try? await renderer.render(alone, frame: index, assets: assets).cgImage()
            }
            guard !Task.isCancelled else { return }
            layerThumbnails = layers
            guard small.isAnimated else { return }
            var result: [UUID: CGImage] = [:]
            for index in small.frames.indices {
                guard !Task.isCancelled else { return }
                result[small.frames[index].id] = try? await renderer.render(small, frame: index, assets: assets).cgImage()
            }
            if !Task.isCancelled { frameThumbnails = result }
        }
    }

    private func refreshFilterThumbnails() {
        var small = Self.reduced(document, side: 160)
        let index = min(frameIndex, document.frames.count - 1), target = colorLayerID
        // ほかのレイヤーを除き、対象の画像だけで効果を見せる。
        if let target, small.layers.first(where: { $0.id == target })?.image != nil { small.layers = small.layers.filter { $0.id == target || $0.isSubject }; small.updateLayer(StickerLayer.subjectID) { $0.isVisible = false } } else {
            small.layers = small.layers.filter { $0.isSubject || $0.id == target }
        }
        let base = small
        Task { [renderer, assets] in
            for kind in FilterSettings.Kind.allCases {
                var copy = base
                let look = FilterSettings(kind: kind, customColor: document.filter.customColor)
                if let target { copy.updateLayer(target) { $0.filter = look } } else { copy.filter = look }
                filterThumbnails[kind] = try? await renderer.render(copy, frame: index, assets: assets).cgImage()
            }
        }
    }

    func togglePlaying() {
        guard !isPlaying else { stopPlaying(); render(); return }
        commit()
        isPlaying = true
        let small = Self.reduced(document, side: 320), delays = document.frameDelays, loops = document.animation.loopCount
        // 終わりのない再生が、閉じた編集画面を残し続けないようにする。
        playTask = Task { [weak self, renderer, assets] in
            var images: [CGImage] = []
            for index in small.frames.indices {
                guard !Task.isCancelled, let image = try? await renderer.render(small, frame: index, assets: assets).cgImage() else { return }
                images.append(image)
            }
            var loop = 0
            var next = ContinuousClock.now
            while !Task.isCancelled, loops == 0 || loop < loops {
                for (index, image) in images.enumerated() {
                    guard self != nil else { return }
                    self?.preview = Preview(image: image, stage: .final)
                    next += .seconds(delays[index])
                    try? await Task.sleep(until: next)
                    guard !Task.isCancelled else { return }
                }
                loop += 1
            }
            self?.stopPlaying()
            self?.render()
        }
    }

    func stopPlaying() {
        playTask?.cancel()
        playTask = nil
        isPlaying = false
    }

    // MARK: 切り取り

    func setAspect(_ aspect: CropAspect) {
        commit()
        changeFrame { frame in
            frame.crop.aspect = aspect
            if let ratio = Self.normalizedRatio(aspect, frame) { frame.crop.rect = CropMath.fit(frame.crop.rect, ratio: ratio) }
        }
        commit()
    }

    /// 正規化した座標での比率。画像が正方形でなければ、実際の比率とは異なる。
    static func normalizedRatio(_ aspect: CropAspect, _ frame: EditFrame) -> Double? {
        let size = StickerGeometry(uncropped: frame, longSide: 1_000).oriented
        return aspect.ratio(for: size).map { $0 * size.height / size.width }
    }

    func editCrop(_ body: (inout CropParameters) -> Void) {
        commit()
        changeFrame { body(&$0.crop) }
        commit()
    }

    // MARK: 背景

    private func targetFrames() -> [EditFrame] { imageLayerID == nil && appliesToAllFrames ? document.frames : [frame] }

    func detectSubjects(_ kind: SubjectKind = .automatic) async {
        await makeMasks("被写体を検出しています", method: .subject) { image, _, _ in try await SubjectDetector.detect(in: image, kind: kind) }
    }

    func removeBackgroundColor() async {
        let tolerance = colorTolerance
        await makeMasks("背景の色を取り除いています", method: .color) { image, _, _ in
            [DetectedSubject(mask: try ManualMask.removingBackgroundColor(image, tolerance: tolerance), kind: .object)]
        }
    }

    func applyLasso(_ points: [CGPoint]) async {
        guard points.count > 8 else { return }
        drawsLasso = false
        await makeMasks("切り抜いています", method: .lasso) { _, frame, _ in [DetectedSubject(mask: try ManualMask.lasso(points, size: frame.size), kind: .object)] }
    }

    /// 触れたものを残すか、残した範囲から外す。
    func touch(_ points: [CGPoint]) async {
        guard let engine = touchEngine, activity == nil, !points.isEmpty else { return }
        let old = frame.background, continues = old.method == .touch && !old.masks.isEmpty && !startsTouching
        guard touchKeeps || continues else { return notify("先に、残したいものを押してください") }
        let touches = (continues ? old.touches : []) + [CutoutTouch(points: points, keeps: touchKeeps)]
        let current = continues ? old.masks.first.flatMap { maskImage($0.file) } : nil, id = frame.id
        if await engine.needsDownload() {
            // 大きなデータを受け取ることがあるので、何を待っているのかを伝え、途中でやめられるようにする。
            activity = "初めて使う準備をしています\nAppleから必要なデータを受け取ります"
            do { try await engine.download() } catch {
                activity = nil
                if !error.isCancellation { errorMessage = error.localizedDescription }
                return
            }
            activity = nil
        }
        await makeMasks("切り抜いています", method: .touch, touches: [id: touches]) { image, frame, neighbor in
            if frame.id != id, let neighbor { return [DetectedSubject(mask: try await TouchCutout.follow(neighbor, in: image, engine: engine), kind: .object)] }
            // ほかのコマに合わせて決まった範囲には、触れた跡がない。今の範囲に足し引きする。
            let mask = try await TouchCutout.mask(in: image, touches: touches, current: current, restarts: !continues || !old.touches.isEmpty, engine: engine)
            return [DetectedSubject(mask: mask, kind: .object)]
        }
        startsTouching = false
        // 消えた部分にも触れて足せるように、元の画像を薄く見せる。
        if frame.background.method == .touch, backdrop == .checker { backdrop = .original }
    }

    /// - Parameter make: 画像と、コマと、先に処理した隣のコマの範囲を受け取る。
    private func makeMasks(_ message: String, method: BackgroundRemovalSettings.Method, touches: [UUID: [CutoutTouch]] = [:],
                           _ make: @escaping @Sendable (CGImage, EditFrame, MaskImage?) async throws -> [DetectedSubject]) async {
        guard activity == nil else { return }
        commit()
        activity = message
        defer { activity = nil }
        do {
            var results: [UUID: [BackgroundRemovalSettings.Mask]] = [:]
            var failure: SubjectDetectionError?
            let targets = targetFrames(), start = targets.firstIndex { touches[$0.id] != nil } ?? 0
            var made: [Int: [DetectedSubject]] = [:], stored: [String: [BackgroundRemovalSettings.Mask]] = [:]
            // 触れたコマから始めて、隣へ順に広げる。
            for (count, index) in (Array(start..<targets.count) + (0..<start).reversed()).enumerated() {
                let frame = targets[index], picture = "\(frame.asset)#\(frame.assetIndex)"
                try Task.checkCancellation()
                // 動きを付けただけのコマは同じ画像なので、求め直さない。
                if let same = stored[picture] { results[frame.id] = same; made[index] = made[index - 1] ?? made[index + 1]; continue }
                if targets.count > 1 { activity = "\(message)（\(count + 1)/\(targets.count)）" }
                do {
                    let image = try await renderer.sourceImage(frame, assets: assets)
                    // 重い計算でメインスレッドを止めない。
                    let neighbor = (made[index - 1] ?? made[index + 1])?.first?.mask
                    let work = Task.detached(priority: .userInitiated) { try await make(image, frame, neighbor) }
                    let subjects = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                    var files: [BackgroundRemovalSettings.Mask] = []
                    for subject in subjects {
                        let name = try await studio.addMask(subject.mask, stickerID: stickerID, in: pack)
                        maskCache[name] = subject.mask
                        files.append(.init(file: name, kind: method == .subject ? subject.kind : nil))
                    }
                    (results[frame.id], stored[picture], made[index]) = (files, files, subjects)
                } catch let error as SubjectDetectionError {
                    failure = error // 被写体のないコマはそのまま残し、ほかのコマは続ける。
                }
            }
            if !results.isEmpty {
                func update(_ frame: inout EditFrame) {
                    guard let masks = results[frame.id] else { return }
                    // 縁の設定は、最初に切り抜いたときだけ決める。やり直しても、自分で変えた値を保つ。
                    if frame.background.masks.isEmpty, method != .lasso { frame.background.useRecommendedEdges() }
                    (frame.background.masks, frame.background.touches) = (masks, touches[frame.id] ?? [])
                    frame.background.method = method
                    frame.background.isEnabled = true
                }
                if imageLayerID != nil { changeFrame(update) } else { change { document in for index in document.frames.indices { update(&document.frames[index]) } } }
                commit()
            }
            if let failure {
                if results.isEmpty { cutoutFailure = CutoutFailure(title: failure.title, canWiden: failure == .noPerson) } else {
                    errorMessage = "\(targets.count - results.count)個のコマで被写体を検出できませんでした。そのコマは、元のまま残しました。"
                }
            }
        } catch where error.isCancellation {
            // 利用者がやめたので、何も伝えない。
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func maskImage(_ file: String) -> MaskImage? {
        if let mask = maskCache[file] { return mask }
        guard let source = CGImageSourceCreateWithURL(assets.appending(path: file) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let mask = try? MaskImage(width: image.width, height: image.height, draw: {
                  $0.drawUpright(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
              }) else { return nil }
        maskCache[file] = mask
        return mask
    }

    /// 画像の上で触れた被写体の、残す・消すを切り替える。
    func toggleSubject(at point: CGPoint) {
        guard frame.background.masks.count > 1, (0..<1).contains(point.x), (0..<1).contains(point.y),
              let hit = frame.background.masks.first(where: { item in
                  guard let mask = maskImage(item.file) else { return false }
                  return mask.pixels[Int(point.y * CGFloat(mask.height)) * mask.width + Int(point.x * CGFloat(mask.width))] > 127
              }) else { return }
        toggleSubject(hit)
    }

    /// 被写体はコマごとに検出するため、今のコマだけを変える。
    func toggleSubject(_ mask: BackgroundRemovalSettings.Mask) {
        let scope = appliesToAllFrames
        appliesToAllFrames = false
        defer { appliesToAllFrames = scope }
        commit()
        changeFrame { frame in
            if let target = frame.background.masks.firstIndex(where: { $0.id == mask.id }) { frame.background.masks[target].isSelected.toggle() }
        }
        commit()
    }

    // MARK: 時間のかかる処理

    /// 途中でやめられる処理を始める。
    func run(_ work: @escaping @MainActor () async -> Void) {
        workTask?.cancel()
        canCancel = true
        workTask = Task { await work(); canCancel = false }
    }

    func cancelWork() { workTask?.cancel() }

    /// メモリが足りないと知らされたときに、作り直せるものを手放す。
    func releaseMemory() {
        maskCache = [:]
        Task { [renderer] in await renderer.purge() }
    }

    // MARK: キャンバス

    /// 見えている絵の端を、キャンバスの余白の内側に揃える。0は中央、-1は左・上、1は右・下、nilは今のまま。
    func align(x: Int? = nil, y: Int? = nil) async { await arrange { $0.align(x: x, y: y, $1) } }

    /// 余白の内側にちょうど収まる大きさと位置にする。
    func fitToContent() async { await arrange { $0.fit($1) } }

    private func arrange(_ change: (inout CanvasSettings, StickerPlacement) -> Void) async {
        guard activity == nil else { return }
        commit()
        activity = "合わせています"
        defer { activity = nil }
        do {
            let placement = try await renderer.placement(of: document, assets: assets)
            edit { change(&$0.canvas, placement) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: アニメーション

    func addFrames(_ urls: [URL]) async {
        guard activity == nil else { return }
        activity = "画像を追加しています"
        defer { activity = nil }
        do {
            let frames = try await studio.importFrames(urls, stickerID: stickerID, in: pack)
            guard document.frames.count + frames.count <= StickerEditDocument.maxFrames else { throw StudioError.tooManyFrames }
            let position = min(frameIndex, document.frames.count - 1) + 1
            edit { $0.frames.insert(contentsOf: frames, at: position) }
            frameIndex = position
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func duplicateFrame(_ id: UUID) {
        guard let index = document.frames.firstIndex(where: { $0.id == id }) else { return }
        guard document.frames.count < StickerEditDocument.maxFrames else { errorMessage = StudioError.tooManyFrames.localizedDescription; return }
        var copy = document.frames[index]
        copy.id = UUID()
        edit { $0.frames.insert(copy, at: index + 1) }
        frameIndex = index + 1
    }

    func removeFrames(_ ids: Set<UUID>) {
        guard document.frames.count > ids.count else { errorMessage = "最後の1コマは削除できません。"; return }
        edit { document in
            document.frames.removeAll { ids.contains($0.id) }
            document.layers.removeAll { $0.frameID.map(ids.contains) ?? false }
        }
        frameIndex = min(frameIndex, document.frames.count - 1)
        if selectedLayer == nil { selectedLayerID = nil }
        render()
    }

    func moveFrames(from: IndexSet, to: Int) {
        let current = currentFrame.id
        edit { $0.frames.move(fromOffsets: from, toOffset: to) }
        frameIndex = document.frames.firstIndex { $0.id == current } ?? 0
        render()
    }
}
