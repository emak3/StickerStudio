import CoreGraphics
import SwiftUI

/// 画像の上に足せる素材。
enum StudioAsset: Hashable, Identifiable {
    case shape(ShapeStyle.Kind), art(SampleArt)
    var id: String { switch self { case .shape(let kind): "shape-\(kind.rawValue)"; case .art(let art): "art-\(art.rawValue)" } }
    static let shapes = ShapeStyle.Kind.allCases.filter { $0 != .freeform }.map(StudioAsset.shape)
    static let all: [StudioAsset] = SampleArt.allCases.map(StudioAsset.art) + shapes
    private static let byID = Dictionary(all.map { ($0.id, $0) }) { first, _ in first }
    static func find(_ id: String) -> StudioAsset? { byID[id] }
}

/// レイヤーの操作。
extension StickerEditorModel {
    // MARK: 設定の読み書き

    /// 選んでいるレイヤーの値。何も選んでいなければ `fallback`。
    func layerBinding<Value>(_ path: WritableKeyPath<StickerLayer, Value>, _ fallback: Value) -> Binding<Value> {
        Binding(get: { self.selectedLayer?[keyPath: path] ?? fallback }, set: { value in
            guard let id = self.selectedLayerID else { return }
            self.change { $0.updateLayer(id) { $0[keyPath: path] = value } }
        })
    }

    /// 主役の画像では文書の値、ほかのレイヤーではそのレイヤーの値を読み書きする。
    private func look<Value>(_ id: UUID?, _ subject: WritableKeyPath<StickerEditDocument, Value>, _ layer: WritableKeyPath<StickerLayer, Value>) -> Binding<Value> {
        guard let id, id != StickerLayer.subjectID else { return binding(subject) }
        return Binding(get: { self.document.layers.first { $0.id == id }?[keyPath: layer] ?? self.document[keyPath: subject] },
                       set: { value in self.change { $0.updateLayer(id) { $0[keyPath: layer] = value } } })
    }

    var adjustments: Binding<AdjustmentSettings> { look(colorLayerID, \.adjustments, \.adjustments) }
    var filter: Binding<FilterSettings> { look(colorLayerID, \.filter, \.filter) }
    var decoratedID: UUID? { selectedLayer?.isAdjustment == true ? nil : selectedLayerID }
    var outline: Binding<OutlineSettings> { look(decoratedID, \.outline, \.outline) }
    var shadow: Binding<ShadowSettings> { look(decoratedID, \.shadow, \.shadow) }
    var corners: Binding<[CGPoint]> {
        let value = look(imageLayerID, \.canvas.corners, \.corners)
        return Binding(get: { value.wrappedValue.count == 4 ? value.wrappedValue : Array(repeating: .zero, count: 4) }, set: { value.wrappedValue = $0 })
    }

    // MARK: 文字

    func changeText(_ body: (inout TextStyle) -> Void) {
        guard let id = selectedLayerID else { return }
        change { document in
            document.updateLayer(id) { layer in
                guard var text = layer.text else { return }
                body(&text)
                layer.content = .text(text)
            }
        }
    }

    func apply(_ preset: TextPreset) {
        guard let id = selectedLayerID else { return }
        edit { $0.updateLayer(id) { preset.apply(to: &$0) } }
    }

    /// 書いた線のぶれと傾きを直す。
    func tidyDrawing() {
        guard let id = selectedLayerID, let strokes = selectedLayer?.strokes else { return }
        let size = document.canvas.size
        edit("線を整える") { $0.updateLayer(id) { $0.content = .drawing(Handwriting.tidy(strokes, canvas: size)) } }
    }

    func removeLettering() {
        guard let id = selectedLayerID else { return }
        edit { $0.updateLayer(id) { ($0.lettering, $0.outline, $0.shadow) = (nil, OutlineSettings(), ShadowSettings()) } }
    }

    /// 絵に合う言葉を探す。同じ絵なら、前に選んだものを使う。
    func suggestWords() async {
        guard WordSuggester.isAvailable, hasPicture else { suggestedWords = []; return }
        var picture = document.resting
        for index in picture.layers.indices where picture.layers[index].text != nil { picture.layers[index].isVisible = false }
        let source = picture
        guard source != suggestionSource else { return }
        suggestedWords = []
        picture = Self.reduced(picture, side: 512)
        guard let sticker = try? await renderer.render(picture, frame: min(frameIndex, picture.frames.count - 1), assets: assets).cgImage(),
              let image = try? Raster(size: picture.canvas.size, draw: { context in
                  let bounds = CGRect(origin: .zero, size: picture.canvas.size)
                  context.setFillColor(gray: 1, alpha: 1)
                  context.fill(bounds)
                  context.drawUpright(sticker, in: bounds)
              }).cgImage() else { return }
        let words = await WordSuggester.suggest(for: image)
        guard !Task.isCancelled, !words.isEmpty else { return }
        (suggestedWords, suggestionSource) = (words, source)
    }

    /// トークでの見え方に使う、仕上がりのコマ。
    func chatFrames() async -> [(image: CGImage, delay: Double)] {
        let small = Self.reduced(document, side: 512), delays = document.frameDelays
        var frames: [(image: CGImage, delay: Double)] = []
        for index in small.frames.indices {
            guard !Task.isCancelled, let image = try? await renderer.render(small, frame: index, assets: assets).cgImage() else { return frames }
            frames.append((image, delays[index]))
        }
        return frames
    }

    /// 新しい手描きを始める。
    func startDrawing() {
        selectedLayerID = nil
        drawsEraser = false
        select(.draw)
    }

    /// 選んだものに切り替える。ここまでの変更は、そのまま残す。
    func choose(_ id: UUID) {
        commit()
        selectedLayerID = id
    }

    /// 選んでいるものの中心。主役の画像とほかのレイヤーを同じように扱う。
    func positionBinding(_ path: WritableKeyPath<CGPoint, CGFloat>) -> Binding<Double> {
        let id = activeLayer.id
        return Binding(get: { self.center(of: id)[keyPath: path] }, set: { value in
            var delta = CGPoint.zero
            delta[keyPath: path] = value - self.center(of: id)[keyPath: path]
            self.change { $0.move(id, by: delta) }
        })
    }

    /// 選んでいるものの辺の長さ（ピクセル）。縦横の比は変えない。
    func edgeBinding(vertical: Bool) -> Binding<Double> {
        let id = activeLayer.id
        func length() -> Double {
            guard let quad = LayerBounds.quad(activeLayer, document, frame: currentFrame) else { return 0 }
            let end = quad[vertical ? 3 : 1]
            return hypot(end.x - quad[0].x, end.y - quad[0].y)
        }
        return Binding(get: length, set: { value in
            let now = length()
            guard now > 0.5, value > 0 else { return }
            self.change { $0.resize(id, by: value / now) }
        })
    }

    /// 選んでいるものの大きさ。長いほうの辺が、キャンバスと同じ長さなら1。
    var sizeBinding: Binding<Double> {
        let id = activeLayer.id
        func length() -> Double {
            guard let quad = LayerBounds.quad(activeLayer, document, frame: currentFrame) else { return 0 }
            return max(hypot(quad[1].x - quad[0].x, quad[1].y - quad[0].y) / document.canvas.size.width, hypot(quad[3].x - quad[0].x, quad[3].y - quad[0].y) / document.canvas.size.height)
        }
        return Binding(get: length, set: { value in
            let now = length()
            guard now > 0.001, value > 0 else { return }
            self.change { $0.resize(id, by: value / now) }
        })
    }

    var rotationBinding: Binding<Double> { look(selectedLayerID, \.canvas.rotation, \.rotation) }

    /// 選んでいるものの不透明度。
    var opacityBinding: Binding<Double> { look(selectedLayerID, \.adjustments.opacity, \.opacity) }

    func addText(_ value: String = "テキスト") {
        let count = document.layers.count { $0.text != nil }
        add(.text(TextStyle(text: value), at: CGPoint(x: 0.5, y: max(0.15, 0.82 - Double(count) * 0.18))))
    }

    func changeShape(_ body: (inout ShapeStyle) -> Void) {
        guard let id = selectedLayerID else { return }
        change { document in
            document.updateLayer(id) { layer in
                guard var shape = layer.shape else { return }
                body(&shape)
                layer.content = .shape(shape)
            }
        }
    }

    // MARK: 追加と削除

    /// 選んでいるレイヤーのすぐ上に足して選ぶ。主役の画像を選んでいるときは、いちばん手前に足す。
    func add(_ layer: StickerLayer) {
        let index = document.layers.firstIndex { $0.id == selectedLayerID && !$0.isSubject }.map { $0 + 1 } ?? document.layers.count
        edit { $0.layers.insert(layer, at: index) }
        selectedLayerID = layer.id
    }

    func add(_ asset: StudioAsset) async {
        switch asset {
        case .shape(let kind): add(StickerLayer(content: .shape(kind.initial)))
        case .art:
            do {
                let file = try asset.file()
                await addImages([file])
                ImagePicking.discard([file])
            } catch { errorMessage = error.localizedDescription }
        }
    }

    /// 画像をレイヤーとして重ねる。
    func addImages(_ urls: [URL]) async {
        guard activity == nil, isLoaded else { return }
        activity = "画像を追加しています"
        defer { activity = nil }
        do {
            for url in urls {
                let frame = try await studio.importLayer(url, stickerID: stickerID, in: pack)
                add(StickerLayer(content: .image(frame), scale: 0.5))
            }
        } catch { errorMessage = error.localizedDescription }
    }

    // MARK: 画像の入れ替え

    /// 画像を入れ替えられるレイヤーか。文字だけのスタンプの、透明な土台は除く。
    func canSwap(_ layer: StickerLayer) -> Bool { !layer.isLocked && (layer.image != nil || (layer.isSubject && !hasBlankSubject)) }

    func pickSwap(_ id: UUID, from source: ImagePickSource) {
        commit()
        selectedLayerID = id
        swapSource = source
    }

    /// 選んでいる画像を、同じ場所と大きさで入れ替える。
    func swapImage(with url: URL) async {
        guard activity == nil, isLoaded, let layer = selectedLayer, canSwap(layer) else { return }
        commit()
        activity = "画像を変更しています"
        defer { activity = nil }
        do {
            let swap = try await studio.swapImage(in: document, frame: frameIndex, layer: imageLayerID, with: url, stickerID: stickerID, pack: pack)
            edit("画像の変更") { $0 = swap.document }
            frameIndex = min(frameIndex, document.frames.count - 1)
            if let failure = swap.failure { cutoutFailure = CutoutFailure(title: failure.title, canWiden: false) }
        } catch where error.isCancellation {
            // 利用者がやめたので、何も伝えない。
        } catch { errorMessage = error.localizedDescription }
    }

    func duplicateLayer(_ id: UUID) {
        guard var copy = document.layers.first(where: { $0.id == id }), !copy.isSubject else { return }
        copy.id = UUID()
        copy.groupID = nil
        copy.position.x += 0.05
        copy.position.y += 0.05
        if case .image(var image) = copy.content { image.id = UUID(); copy.content = .image(image) }
        selectedLayerID = id
        add(copy)
    }

    func removeLayer(_ id: UUID) {
        guard let layer = document.layers.first(where: { $0.id == id }), !layer.isSubject, !layer.isLocked else { return }
        edit { $0.layers.removeAll { $0.id == id } }
        if selectedLayerID == id { selectedLayerID = nil }
    }

    // MARK: 順番とまとまり

    func moveLayer(_ id: UUID, by step: Int) {
        guard let index = document.layers.firstIndex(where: { $0.id == id }), document.layers.indices.contains(index + step) else { return }
        edit { $0.layers.swapAt(index, index + step) }
    }

    /// 一覧は手前のレイヤーから順に並ぶので、向きを逆にして移す。
    func moveLayers(from: IndexSet, to: Int) {
        edit { document in
            var shown = Array(document.layers.reversed())
            shown.move(fromOffsets: from, toOffset: to)
            document.layers = shown.reversed()
        }
    }

    /// すぐ下のレイヤーとまとめて動かせるようにする。
    func groupWithBelow(_ id: UUID) {
        guard let index = document.layers.firstIndex(where: { $0.id == id }), index > 0 else { return }
        let group = document.layers[index - 1].groupID ?? document.layers[index].groupID ?? UUID(), mine = document.group(of: id)
        edit { document in
            document.layers[index - 1].groupID = group
            for i in document.layers.indices where mine.contains(document.layers[i].id) { document.layers[i].groupID = group }
        }
    }

    func ungroup(_ id: UUID) {
        let members = document.group(of: id)
        edit { document in for index in document.layers.indices where members.contains(document.layers[index].id) { document.layers[index].groupID = nil } }
    }

    // MARK: 移動と変形

    /// 指で動かすときの対象。グループなら全員を動かす。
    func transformTargets(_ id: UUID) -> [UUID] {
        document.layers.filter { document.group(of: id).contains($0.id) && !$0.isLocked }.map(\.id)
    }

    func angle(of id: UUID) -> Double { id == StickerLayer.subjectID ? document.canvas.rotation : document.layers.first { $0.id == id }?.rotation ?? 0 }

    func center(of id: UUID) -> CGPoint {
        guard id != StickerLayer.subjectID else { return CGPoint(x: 0.5 + document.canvas.offset.x, y: 0.5 + document.canvas.offset.y) }
        return document.layers.first { $0.id == id }?.position ?? CGPoint(x: 0.5, y: 0.5)
    }

    func flipSelected(vertically: Bool = false) {
        let layer = activeLayer
        if layer.isSubject || layer.image != nil { editCrop { if vertically { $0.flipVertically() } else { $0.flipHorizontally() } } } else {
            // 上下の反転は、左右に反転して半回転したものと同じ。
            edit { $0.updateLayer(layer.id) { $0.isFlipped.toggle() }; if vertically { $0.rotate(layer.id, by: 180) } }
        }
    }

    /// 選んでいるものの端を、キャンバスの端か中央に揃える。
    func alignSelected(x: Int? = nil, y: Int? = nil) async {
        let layer = activeLayer
        guard !layer.isSubject else { await align(x: x, y: y); return }
        guard !layer.isLocked, let quad = LayerBounds.quad(layer, document, frame: currentFrame) else { return }
        let canvas = document.canvas.size, xs = quad.map { $0.x / canvas.width }, ys = quad.map { $0.y / canvas.height }
        func shift(_ side: Int?, _ values: [CGFloat]) -> CGFloat {
            guard let side, let low = values.min(), let high = values.max() else { return 0 }
            return side < 0 ? -low : side > 0 ? 1 - high : 0.5 - (low + high) / 2
        }
        let delta = CGPoint(x: shift(x, xs), y: shift(y, ys))
        edit { $0.move(layer.id, by: delta) }
    }

    /// 同じグループのレイヤーを、両端はそのままに、等しい間隔で並べる。
    func distributeGroup(_ path: WritableKeyPath<CGPoint, CGFloat>) {
        let members = transformTargets(activeLayer.id).sorted { center(of: $0)[keyPath: path] < center(of: $1)[keyPath: path] }
        guard members.count > 2 else { return }
        let first = center(of: members[0])[keyPath: path], last = center(of: members[members.count - 1])[keyPath: path]
        let shifts = members.enumerated().map { index, id in first + (last - first) * CGFloat(index) / CGFloat(members.count - 1) - center(of: id)[keyPath: path] }
        edit { document in
            for (id, shift) in zip(members, shifts) {
                var delta = CGPoint.zero
                delta[keyPath: path] = shift
                document.move(id, by: delta)
            }
        }
    }

    /// すぐ下のレイヤーと1枚の画像にできるか。主役の画像と色の補正は、あとから変えられるように混ぜない。
    func canMergeDown(_ id: UUID) -> Bool {
        guard let index = document.layers.firstIndex(where: { $0.id == id }), index > 0 else { return false }
        return document.layers[index - 1...index].allSatisfy { !$0.isSubject && !$0.isAdjustment && !$0.isLocked && $0.isVisible && $0.frameID == nil }
    }

    func mergeDown(_ id: UUID) async {
        guard activity == nil, canMergeDown(id), let index = document.layers.firstIndex(where: { $0.id == id }) else { return }
        commit()
        activity = "レイヤーを結合しています"
        defer { activity = nil }
        do {
            let pair = Array(document.layers[index - 1...index])
            var alone = document
            for i in alone.layers.indices where !pair.contains(where: { $0.id == alone.layers[i].id }) { alone.layers[i].isVisible = false }
            // 下のレイヤーの重ね方は、結合したあとの画像に引き継ぐ。
            alone.updateLayer(pair[0].id) { $0.blend = .normal; $0.isClipped = false }
            alone = alone.resting
            for i in alone.frames.indices { alone.frames[i].motion = FrameMotion() }
            let folder = ImagePicking.folder.appending(path: UUID().uuidString, directoryHint: .isDirectory), file = folder.appending(path: "merged.png")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { ImagePicking.discard([file]) }
            try ImageEncoder.png(await renderer.render(alone, frame: min(frameIndex, document.frames.count - 1), assets: assets)).write(to: file)
            let image = try await studio.importLayer(file, stickerID: stickerID, in: pack)
            var merged = StickerLayer(name: pair[0].name, content: .image(image), blend: pair[0].blend, isClipped: pair[0].isClipped)
            merged.groupID = pair[0].groupID
            edit { [merged] in $0.layers.replaceSubrange(index - 1...index, with: [merged]) }
            selectedLayerID = merged.id
        } catch { errorMessage = error.localizedDescription }
    }

    // MARK: 選択範囲

    /// 範囲を付けるレイヤー。何も選んでいなければ主役の画像。
    var maskLayerID: UUID { selectedLayerID ?? StickerLayer.subjectID }
    var mask: LayerMask? { document.layers.first { $0.id == maskLayerID }?.mask }

    func changeMask(_ body: (inout LayerMask) -> Void) {
        let id = maskLayerID
        change { document in
            document.updateLayer(id) { layer in
                var mask = layer.mask ?? LayerMask()
                body(&mask)
                layer.mask = mask
            }
        }
    }

    func editMask(_ body: (inout LayerMask) -> Void) { commit(); changeMask(body); commit() }

    /// 選んだ部分だけを補正するレイヤーを足して、範囲の指定に移る。
    func addPartialAdjustment() {
        selectedLayerID = nil
        var layer = StickerLayer(content: .adjustment)
        layer.mask = LayerMask(isFilled: false)
        layer.adjustments.brightness = 0.25
        add(layer)
        maskMode = .restore
        select(.mask)
    }

    /// 下にあるものすべての色を変えるレイヤーを足す。
    func addAdjustment() {
        add(StickerLayer(content: .adjustment))
        openHome()
    }

    /// 選んだレイヤーに、見せる部分を決めるマスクを付ける。
    func addMask(to id: UUID) {
        choose(id)
        if mask == nil { editMask { _ in } }
        maskMode = .erase
        select(.mask)
    }

    func selectSubjectRange() async {
        await makeRange("被写体を検出しています") { renderer, document, index, assets in try await renderer.subjectMask(document, frame: index, assets: assets) }
    }

    func selectColorRange(at point: CGPoint) async {
        let tolerance = colorTolerance
        picksMaskColor = false
        await makeRange("同じ色の部分を選んでいます") { renderer, document, index, assets in
            var plain = document // 色の補正を付ける前の色で選ぶ。
            for i in plain.layers.indices where plain.layers[i].isAdjustment { plain.layers[i].isVisible = false }
            return ManualMask.colorRange(try await renderer.render(plain, frame: index, assets: assets), at: point, tolerance: tolerance)
        }
    }

    private func makeRange(_ message: String, _ make: @Sendable (StickerRenderer, StickerEditDocument, Int, URL) async throws -> MaskImage) async {
        guard activity == nil else { return }
        activity = message
        defer { activity = nil }
        do {
            let range = try await make(renderer, document, min(frameIndex, document.frames.count - 1), assets)
            let name = try await studio.addMask(range, stickerID: stickerID, in: pack)
            editMask { $0.file = name; $0.strokes = []; $0.isEnabled = true; $0.isInverted = false }
        } catch where error.isCancellation {} catch { errorMessage = error.localizedDescription }
    }

    // MARK: 動き

    func apply(_ preset: MotionPreset) {
        edit { preset.apply(to: &$0) }
        frameIndex = 0
        if !isPlaying { togglePlaying() }
    }

    /// 動きを外す。1枚の画像から作ったコマなら、1枚に戻す。
    func removeMotion() {
        edit { document in
            for index in document.frames.indices { document.frames[index].motion = FrameMotion() }
            let first = document.frames[0]
            if document.repeatsOnePicture, !document.animation.movesParts { document.frames = [first] }
        }
        frameIndex = 0
    }

    /// 絵か文字の動きを変えて、すぐに再生する。
    func setMotion(_ path: WritableKeyPath<AnimationSettings, PartMotion>, _ change: (inout PartMotion) -> Void) {
        var motion = document.animation[keyPath: path]
        change(&motion)
        edit("動き") { $0.setMotion(path, motion) }
        frameIndex = 0
        stopPlaying()
        if document.isAnimated { togglePlaying() }
    }

    /// 動きを付けられる文字があるか。
    var hasText: Bool { document.layers.contains { $0.text != nil && $0.isVisible } }
    /// 動きを付けられる絵があるか。
    var hasPicture: Bool { document.layers.contains { $0.text == nil && !$0.isAdjustment && $0.isVisible && !(hasBlankSubject && $0.isSubject) } }

    var hasMotion: Bool { document.frames.contains { $0.motion != FrameMotion() } }

    // MARK: テンプレート

    func apply(_ template: StickerTemplate) async {
        guard activity == nil else { return }
        activity = "テンプレートを適用しています"
        defer { activity = nil }
        do {
            let styled = try await renderer.restyled(document, with: template, assets: assets)
            edit("テンプレート") { $0 = styled }
            frameIndex = 0
            selectedLayerID = nil
        } catch { errorMessage = error.localizedDescription }
    }

    /// テンプレートを使ったときの見え方。nilなら今の見え方。
    func templatePreview(_ template: StickerTemplate?) async -> CGImage? {
        var copy = document
        if let template, let styled = try? await renderer.restyled(document, with: template, assets: assets) { copy = styled }
        return try? await renderer.render(Self.reduced(copy, side: 512), frame: min(frameIndex, copy.frames.count - 1), assets: assets).cgImage()
    }

    // MARK: ファイルへの書き出し

    enum ExportFormat: String, CaseIterable, Identifiable {
        case png = "PNG（表示中のコマ）", apng = "APNG（アニメーション）", gif = "GIF（アニメーション）"
        var id: Self { self }
        var fileExtension: String { self == .gif ? "gif" : "png" }
    }

    func exportFile(_ format: ExportFormat) async -> Data? {
        guard activity == nil else { return nil }
        commit()
        activity = "画像を作っています"
        defer { activity = nil }
        do {
            guard format != .png else { return try await ImageEncoder.png(renderer.render(document, frame: min(frameIndex, document.frames.count - 1), assets: assets)) }
            var frames: [RasterFrame] = []
            for (index, delay) in document.frameDelays.enumerated() {
                activity = "画像を作っています（\(index + 1)/\(document.frames.count)）"
                frames.append(RasterFrame(raster: try await renderer.render(document, frame: index, assets: assets), delay: delay))
            }
            let (images, loops) = (frames, document.animation.loopCount)
            return try await Task.detached { try format == .gif ? ImageEncoder.gif(images, loopCount: loops) : ImageEncoder.apng(images, loopCount: loops) }.value
        } catch where error.isCancellation { return nil } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}

/// 選択枠と、触れた場所の判定。
enum LayerBounds {
    /// レイヤーを囲む四角形の四隅（キャンバスのピクセル、左上から時計回り）。
    static func quad(_ layer: StickerLayer, _ document: StickerEditDocument, frame: EditFrame) -> [CGPoint]? {
        let canvas = document.canvas.size
        switch layer.content {
        case .subject: return StickerGeometry(document, frame: frame).outlineOnCanvas
        case .image(let image): return StickerGeometry(document, frame: image, layer: layer.id).outlineOnCanvas
        case .adjustment: return nil
        case .text(let text): return corners(TextRenderer.size(of: text, canvas: canvas), 1, layer, canvas)
        case .shape(let shape): return corners(LayerArtist.size(shape, canvas: canvas), layer.scale, layer, canvas)
        case .art:
            let side = min(canvas.width, canvas.height)
            return corners(CGSize(width: side, height: side), layer.scale, layer, canvas)
        case .drawing(let strokes):
            let side = min(canvas.width, canvas.height), points = strokes.flatMap(\.points)
            guard let first = points.first else { return nil }
            let half = (strokes.map(\.width).max() ?? 0) * side / 2
            let box = points.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
            let rect = CGRect(x: box.minX * canvas.width, y: box.minY * canvas.height, width: box.width * canvas.width, height: box.height * canvas.height).insetBy(dx: -half, dy: -half)
            let transform = layer.drawingTransform(canvas: canvas)
            return [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)].map { $0.applying(transform) }
        }
    }

    private static func corners(_ size: CGSize, _ scale: Double, _ layer: StickerLayer, _ canvas: CGSize) -> [CGPoint] {
        let transform = CGAffineTransform(rotationAngle: layer.rotation * .pi / 180).concatenating(.init(translationX: layer.position.x * canvas.width, y: layer.position.y * canvas.height))
        let (x, y) = (size.width * scale / 2, size.height * scale / 2)
        return [CGPoint(x: -x, y: -y), CGPoint(x: x, y: -y), CGPoint(x: x, y: y), CGPoint(x: -x, y: y)].map { $0.applying(transform) }
    }

    /// 触れた位置にある、いちばん手前のレイヤー。小さなものも選べるように、少し外側まで含める。
    static func hit(_ point: CGPoint, _ document: StickerEditDocument, frame: EditFrame, slack: CGFloat, isLocked: Bool = false) -> UUID? {
        document.layers.last { layer in
            guard document.isVisible(layer, in: frame), layer.isLocked == isLocked, let quad = quad(layer, document, frame: frame) else { return false }
            let path = CGMutablePath()
            path.addLines(between: quad)
            path.closeSubpath()
            return path.contains(point) || (!layer.isSubject && path.copy(strokingWithWidth: slack * 2, lineCap: .round, lineJoin: .round, miterLimit: 1).contains(point))
        }?.id
    }
}

extension ShapeStyle.Kind {
    /// 足した直後の大きさと形。
    var initial: ShapeStyle {
        var shape = ShapeStyle(kind: self, width: 0.42, height: [.bubble, .cloud, .crown].contains(self) ? 0.34 : 0.42)
        shape.pointCount = switch self { case .burst: 9; case .badge: 10; case .polygon: 6; default: 5 }
        return shape
    }
}

extension StudioAsset {
    /// 画像として使うときのファイル。使い終わったら `ImagePicking.discard` で消す。
    func file() throws -> URL {
        let raster = switch self {
        case .art(let art): try art.raster()
        case .shape(let kind):
            try Raster(size: CGSize(width: 512, height: 512)) { context in
                var shape = kind.initial
                (shape.width, shape.height) = (shape.width * 2, shape.height * 2)
                context.translateBy(x: 256, y: 256)
                LayerArtist.draw(shape, in: context, canvas: CGSize(width: 512, height: 512))
            }
        }
        return try ImagePicking.write(raster, name: id)
    }

    var displayName: String { switch self { case .shape(let kind): kind.displayName; case .art(let art): art.displayName } }
}
