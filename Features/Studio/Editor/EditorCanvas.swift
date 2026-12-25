import SwiftUI

/// 透明な部分を示す市松模様。画面にだけ表示し、書き出す画像には含めない。
///
/// 黒い文字や縁取りも見えるよう、ダークモードでも明るい色を使う。
struct Checkerboard: View {
    var body: some View {
        Canvas { context, size in
            let side = 10.0
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(DS.Palette.checkerLight))
            var path = Path()
            for row in 0...Int(size.height / side) {
                for column in 0...Int(size.width / side) where (row + column).isMultiple(of: 2) {
                    path.addRect(CGRect(x: Double(column) * side, y: Double(row) * side, width: side, height: side))
                }
            }
            context.fill(path, with: .color(DS.Palette.checkerDark))
        }
        .accessibilityHidden(true)
    }
}

/// 画像のまわりの机。敷くものは設定で選ぶ。書き出す画像には含めない。
private struct Workspace: View {
    let image: CGImage?
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency

    var body: some View {
        switch Preferences.shared.desk {
        case .mat: CuttingMat()
        case .image:
            DS.Palette.studio.overlay {
                if let image, !reducesTransparency { Image(decorative: image, scale: 1).resizable().scaledToFill().scaleEffect(1.4).blur(radius: 60).opacity(0.45) }
            }
            .clipped()
        case .plain: DS.Palette.studio
        }
    }
}

/// カッティングマット。細い方眼と、5マスごとの太い線がある。
private struct CuttingMat: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Paper.mat))
            for (step, width) in [(16.0, 0.5), (80.0, 1.2)] {
                let lines = Path { path in
                    for x in stride(from: 0, through: size.width, by: step) { path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height)) }
                    for y in stride(from: 0, through: size.height, by: step) { path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y)) }
                }
                context.stroke(lines, with: .color(Paper.matLine), lineWidth: width)
            }
        }
    }
}

/// 編集対象の表示と、選択中のツールに応じた指の操作。
struct EditorCanvas: View {
    @Bindable var model: StickerEditorModel
    /// 上のツールバーと、半分の高さのシートに隠れる分。
    let insets: EdgeInsets
    /// 画像の場所が変わったとき。
    let onMove: (CGRect) -> Void
    /// 画像の下に浮かべるボタンの場所。画像やつまみに重ねない。
    private static let controls = DS.Size.touch
    @Environment(\.displayScale) private var displayScale
    /// 描いている途中の線（画面の座標）。
    @State private var trail: [CGPoint] = []
    @State private var cropHandle: CropMath.Handle?
    @State private var lastLocation = CGPoint.zero
    @State private var strokeStart: StickerEditDocument?
    /// 動かしているレイヤーと、吸い付く前の位置、中心から見た端の位置。
    @State private var moving: (id: UUID, center: CGPoint, low: CGPoint, high: CGPoint)?
    /// 右下のつまみで拡大と回転をしている途中か。
    @State private var turnsHandle = false
    @State private var corner: Int?
    /// 2本の指で、選んでいるものを変形しているか。nilなら、まだ決めていない。
    @State private var twoFingersTransform: Bool?
    /// 吸い付いている線の位置（キャンバスに対する割合）。
    @State private var guides: (x: Double?, y: Double?) = (nil, nil)
    /// 回している途中の、吸い付く前の角度と、吸い付いている角度。
    @State private var turning: Double?
    @State private var angleGuide: Double?
    /// 動きを付けている間に、続いている操作の数。
    @State private var performingTouches = 0

    var body: some View {
        GeometryReader { proxy in
            let rect = canvasRect(in: CGRect(x: insets.leading, y: insets.top, width: proxy.size.width - insets.leading - insets.trailing, height: proxy.size.height - insets.top - insets.bottom - Self.controls))
            ZStack {
                backdrop.frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
                // ツールを切り替えた直後は、前のツール用の画像を違う枠に引き伸ばさない。
                if let preview = model.preview, preview.stage == model.stage {
                    Image(decorative: preview.image, scale: 1).resizable()
                        .frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
                }
                overlay(rect)
                GestureSurface(menu: menu, spoken: spoken(rect)) { handle($0, rect) }
            }
            .onChange(of: rect, initial: true) { onMove(rect) }
            .onChange(of: rect.width / model.zoom, initial: true) { _, width in model.actualZoom = canvasSize.width / displayScale / width }
        }
        .background { Workspace(image: model.layerThumbnails[StickerLayer.subjectID]).accessibilityHidden(true) }
        .onChange(of: model.tool) { trail = [] }
        .feedback(.alignment, trigger: guides.x) { $1 != nil }
        .feedback(.alignment, trigger: guides.y) { $1 != nil }
        .feedback(.alignment, trigger: angleGuide) { $1 != nil }
        .sensoryFeedback(trigger: model.performance != nil) { !Preferences.shared.vibrates ? nil : $1 ? .start : .stop }
        .dropDestination(for: Data.self) { items, _ in
            let files = items.compactMap { data -> URL? in
                let url = URL.temporaryDirectory.appending(path: TemporaryFiles.dropPrefix + UUID().uuidString)
                return (try? data.write(to: url)).map { url }
            }
            guard !files.isEmpty else { return false }
            Task { await model.addImages(files); for file in files { try? FileManager.default.removeItem(at: file) } }
            return true
        }
    }

    /// 指で動かせない場合も、大きさと位置を変えられるようにする。
    private func spoken(_ rect: CGRect) -> GestureSurface.Spoken {
        var spoken = GestureSurface.Spoken(label: "編集中のスタンプ", frame: rect)
        guard let layer = model.selectedLayer, !layer.isLocked else { return spoken }
        spoken.value = "\(layer.title)を選択中"
        spoken.resize = { grows in model.edit { $0.resize(layer.id, by: grows ? 1.1 : 1 / 1.1) } }
        spoken.actions = [("左へ動かす", -0.02, 0.0), ("右へ動かす", 0.02, 0), ("上へ動かす", 0, -0.02), ("下へ動かす", 0, 0.02)].map { name, x, y in
            (name, { model.edit { document in for target in model.transformTargets(layer.id) { document.move(target, by: CGPoint(x: x, y: y)) } } })
        }
        if model.canSwap(layer) { spoken.actions += ImagePickSource.photographs.map { source in (source.title, { model.pickSwap(layer.id, from: source) }) } }
        return spoken
    }

    @ViewBuilder private var backdrop: some View {
        switch model.backdrop {
        case .checker, .mask: Checkerboard()
        case .white: Color.white
        case .gray: Color(white: 0.5)
        case .black: Color.black
        case .color: Color(cgColor: model.backdropColor.cgColor)
        case .original:
            ZStack {
                Checkerboard()
                if let original = model.original { Image(decorative: original, scale: 1).resizable().opacity(0.45) }
            }
        }
    }

    /// 表示中の画像の大きさ。
    private var canvasSize: CGSize {
        if case .uncropped(let side, _) = model.stage { StickerGeometry.uncroppedCanvas(model.frame, longSide: side).size } else { model.document.canvas.size }
    }

    private func canvasRect(in area: CGRect) -> CGRect {
        let canvas = canvasSize, padding = 24.0
        let scale = max(0.01, min((area.width - padding * 2) / canvas.width, (area.height - padding * 2) / canvas.height)) * model.zoom
        return CGRect(x: area.midX - canvas.width * scale / 2 + model.pan.width, y: area.midY - canvas.height * scale / 2 + model.pan.height,
                      width: canvas.width * scale, height: canvas.height * scale)
    }

    private func canvasPoint(_ point: CGPoint, _ rect: CGRect) -> CGPoint {
        let scale = canvasSize.width / rect.width
        let shown = CGPoint(x: (point.x - rect.minX) * scale, y: (point.y - rect.minY) * scale), motion = model.currentFrame.motion, size = canvasSize
        guard model.stage == .final, motion != FrameMotion() else { return shown }
        // 動きで画面上の位置がずれていても、触れたとおりの場所を指すようにする。
        return shown.applying(motion.transform(canvas: size).inverted())
    }

    private func screenPoint(_ point: CGPoint, _ rect: CGRect) -> CGPoint {
        let scale = rect.width / canvasSize.width, point = model.stage == .final ? point.applying(model.currentFrame.motion.transform(canvas: canvasSize)) : point
        return CGPoint(x: rect.minX + point.x * scale, y: rect.minY + point.y * scale)
    }

    /// キャンバスに対する割合。
    private func unitPoint(_ point: CGPoint, _ rect: CGRect) -> CGPoint {
        let point = canvasPoint(point, rect)
        return CGPoint(x: point.x / canvasSize.width, y: point.y / canvasSize.height)
    }

    private var geometry: StickerGeometry { StickerGeometry(model.document, frame: model.frame, layer: model.imageLayerID) }
    private func sourcePoint(_ point: CGPoint, _ rect: CGRect) -> CGPoint { geometry.sourcePoint(fromCanvas: canvasPoint(point, rect)) }

    // MARK: 重ねて表示するもの

    @ViewBuilder private func overlay(_ rect: CGRect) -> some View {
        if model.arranges, !model.isPlaying, !model.isComparing, let layer = model.selectedLayer, let quad = LayerBounds.quad(layer, model.document, frame: model.currentFrame) {
            SelectionFrame(quad: quad.map { screenPoint($0, rect) }, isLocked: layer.isLocked)
        }
        if let x = guides.x { Rectangle().fill(DS.Palette.active).frame(width: 1, height: rect.height).position(x: rect.minX + x * rect.width, y: rect.midY).allowsHitTesting(false) }
        if let y = guides.y { Rectangle().fill(DS.Palette.active).frame(width: rect.width, height: 1).position(x: rect.midX, y: rect.minY + y * rect.height).allowsHitTesting(false) }
        if let angle = angleGuide, let id = model.selectedLayerID {
            let place = model.center(of: id), center = CGPoint(x: place.x * rect.width, y: place.y * rect.height), reach = rect.width + rect.height
            let (x, y) = (cos(angle * .pi / 180) * reach, sin(angle * .pi / 180) * reach)
            Path { $0.move(to: CGPoint(x: center.x - x, y: center.y - y)); $0.addLine(to: CGPoint(x: center.x + x, y: center.y + y)) }.stroke(DS.Palette.active, lineWidth: 1)
                .frame(width: rect.width, height: rect.height).clipped().position(x: rect.midX, y: rect.midY).allowsHitTesting(false).accessibilityHidden(true)
        }
        if let performance = model.performance {
            // 記録できる残りの長さ。
            Capsule().fill(DS.Palette.active).frame(width: rect.width * (1 - performance.elapsed / PartMotion.longestTrace), height: 4).position(x: rect.midX, y: rect.maxY + DS.Space.m).allowsHitTesting(false).accessibilityHidden(true)
        }
        if model.showsSafeArea, model.stage == .final {
            // アプリによっては端が欠けて見えるため、内側90%を目安にする。
            Rectangle().strokeBorder(.tint, style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                .frame(width: rect.width * 0.9, height: rect.height * 0.9).position(x: rect.midX, y: rect.midY).allowsHitTesting(false).accessibilityHidden(true)
        }
        switch model.tool {
        case .crop where !model.isComparing: CropOverlay(crop: model.frame.crop.rect, rect: rect)
        case .eraser, .retouch, .mask, .draw:
            if let source = model.cloneSource, model.tool == .retouch, model.retouchKind == .clone { CloneMark(point: screenPoint(cloneMark(source, rect), rect)) }
            if let point = trail.last {
                Circle().strokeBorder(.white).background(Circle().strokeBorder(.black, lineWidth: 2))
                    .frame(width: model.brushSize, height: model.brushSize).position(point)
            }
        case .background: outlineTrail(isClosed: model.drawsLasso)
        case .elements, .shape: outlineTrail(isClosed: true)
        case .corners:
            let points = geometry.outlineOnCanvas.map { screenPoint($0, rect) }
            SelectionFrame(quad: points, isLocked: true)
            ForEach(0..<4, id: \.self) { Circle().fill(.white).stroke(DS.Palette.active, lineWidth: 2).frame(width: 22, height: 22).position(points[$0]) }.accessibilityHidden(true)
        default: EmptyView()
        }
    }

    @ViewBuilder private func outlineTrail(isClosed: Bool) -> some View {
        if trail.count > 1 { Path { $0.addLines(trail); if isClosed { $0.closeSubpath() } }.stroke(.tint, style: StrokeStyle(lineWidth: 2, lineJoin: .round)) }
    }

    /// コピー元のしるしの位置。描いている間は、筆と一緒に動く。
    private func cloneMark(_ source: CGPoint, _ rect: CGRect) -> CGPoint {
        var place = source
        if let point = trail.last, let stroke = model.frame.retouches.last { let now = sourcePoint(point, rect); place = CGPoint(x: now.x + stroke.offset.x, y: now.y + stroke.offset.y) }
        return geometry.canvasPoint(fromSource: place)
    }

    // MARK: 長押しのメニュー

    private func menu() -> [UIMenuElement] {
        guard model.arranges, let layer = model.selectedLayer else { return [] }
        return LayerAction.quick.filter { $0.isShown(layer, model) && $0.isEnabled(layer, model) }.map { action in
            UIAction(title: action.title(layer), image: UIImage(systemName: action.symbol(layer)), attributes: action == .delete ? .destructive : []) { _ in action.perform(layer, model) }
        }
    }

    // MARK: 操作

    private func handle(_ event: GestureSurface.Event, _ rect: CGRect) {
        guard model.activity == nil, model.isLoaded, !model.isComparing else { return }
        if model.startsPerforming || model.performance != nil, perform(event, rect) { return }
        if model.arranges, arrange(event, rect) { return }
        switch (model.tool, event) {
        case (.crop, .drag(let phase, let start, let location)): dragCrop(phase, start, location, rect)
        case (.crop, .pinch(let phase, let factor, _)):
            // 指を広げると枠が狭まり、その部分が大きく写る。
            model.changeFrame { $0.crop.rect = CropMath.scale($0.crop.rect, by: 1 / factor) }
            finish(phase)
        case (.crop, .rotate(let phase, let degrees, _)):
            model.changeFrame { $0.crop.angle = min(45, max(-45, $0.crop.angle + degrees)) }
            finish(phase)

        case (.eraser, .drag(let phase, let start, let location)): erase(phase, start, location, rect)
        case (.eraser, .tap(let point)): dab(point) { erase($0, $1, $2, rect) }
        case (.retouch, .tap(let point)) where model.picksCloneSource:
            model.cloneSource = sourcePoint(point, rect)
            model.picksCloneSource = false
        case (.retouch, .drag(let phase, let start, let location)): retouch(phase, start, location, rect)
        case (.retouch, .tap(let point)): dab(point) { retouch($0, $1, $2, rect) }
        case (.mask, .tap(let point)) where model.picksMaskColor:
            let place = unitPoint(point, rect)
            Task { await model.selectColorRange(at: place) }
        case (.mask, .drag(let phase, let start, let location)): paintMask(phase, start, location, rect)
        case (.mask, .tap(let point)): dab(point) { paintMask($0, $1, $2, rect) }
        case (.draw, .drag(let phase, let start, let location)): draw(phase, start, location, rect)
        case (.draw, .tap(let point)): dab(point) { draw($0, $1, $2, rect) }

        case (.background, .drag(let phase, let start, let location)) where model.drawsLasso:
            lasso(phase, start, location) { points in let points = points.map { sourcePoint($0, rect) }; Task { await model.applyLasso(points) } }
        case (.background, .drag(let phase, let start, let location)) where model.picksByTouch: lasso(phase, start, location) { touch($0, rect) }
        case (.background, .tap(let point)) where model.picksByTouch: touch([point], rect)
        case (.background, .tap(let point)) where model.frame.background.method == .subject: model.toggleSubject(at: sourcePoint(point, rect))
        case (.elements, .drag(let phase, let start, let location)), (.shape, .drag(let phase, let start, let location)):
            lasso(phase, start, location) { points in addShape(points.map { unitPoint($0, rect) }) }
        case (.corners, .drag(let phase, let start, let location)): dragCorner(phase, start, location, rect)

        case (.adjust, .tap(let point)), (.color, .tap(let point)), (.filter, .tap(let point)), (.texture, .tap(let point)), (.animation, .tap(let point)):
            model.selectedLayerID = hitLayer(point, rect, slack: 14 * canvasSize.width / rect.width)

        // それ以外のツールでは、細かい部分を見るために表示を拡大する。
        case (_, .pinch(_, let factor, let point)):
            // 指の間にある部分が動かないように拡大する。
            let zoom = min(8, max(min(1, model.actualZoom), model.zoom * factor)), change = zoom / model.zoom
            model.zoom = zoom
            if zoom <= 1 { model.pan = .zero } else { shift(CGPoint(x: (point.x - rect.midX) * (1 - change), y: (point.y - rect.midY) * (1 - change)), rect) }
        case (_, .pan(_, let delta)) where model.zoom > 1: shift(delta, rect)
        case (.eraser, .doubleTap), (.retouch, .doubleTap), (.mask, .doubleTap), (.draw, .doubleTap): break
        case (_, .doubleTap): withAnimation { model.resetZoom() }
        default: break
        }
    }

    /// 表示をずらす。画像が画面の外へ消えて、見失わないようにする。
    private func shift(_ delta: CGPoint, _ rect: CGRect) {
        model.pan.width = min(rect.width / 2, max(-rect.width / 2, model.pan.width + delta.x))
        model.pan.height = min(rect.height / 2, max(-rect.height / 2, model.pan.height + delta.y))
    }

    /// 1点だけの線を描く。
    private func dab(_ point: CGPoint, _ stroke: (GestureSurface.Phase, CGPoint, CGPoint) -> Void) {
        stroke(.began, point, point)
        stroke(.ended, point, point)
    }

    private func finish(_ phase: GestureSurface.Phase) { if phase == .ended || phase == .cancelled { model.commit() } }

    // MARK: 指で動きを付ける

    /// つかんで動かしたとおりに、記録する。2本の指なら、回したり大きさを変えたりもできる。
    private func perform(_ event: GestureSurface.Event, _ rect: CGRect) -> Bool {
        func track(_ phase: GestureSurface.Phase, _ change: (inout FrameMotion) -> Void) {
            if phase == .began {
                if model.performance == nil {
                    performingTouches = 0
                    model.beginPerforming()
                }
                performingTouches += 1
            }
            model.perform(change)
            guard phase == .ended || phase == .cancelled else { return }
            performingTouches -= 1
            if performingTouches <= 0 { model.finishPerforming() }
        }
        switch event {
        case .drag(let phase, let start, let location): track(phase) { ($0.x, $0.y) = ((location.x - start.x) / rect.width, (location.y - start.y) / rect.height) }
        case .pan(let phase, let delta): track(phase) { $0.x += delta.x / rect.width; $0.y += delta.y / rect.height }
        case .pinch(let phase, let factor, _): track(phase) { $0.scale = min(3, max(0.2, $0.scale * factor)) }
        case .rotate(let phase, let degrees, _): track(phase) { $0.rotation += degrees }
        case .tap, .doubleTap, .longPress: break
        }
        return true
    }

    // MARK: レイヤーを動かす

    private func hitLayer(_ point: CGPoint, _ rect: CGRect, slack: CGFloat) -> UUID? {
        let id = LayerBounds.hit(canvasPoint(point, rect), model.document, frame: model.currentFrame, slack: slack)
        return model.hasBlankSubject && id == StickerLayer.subjectID ? nil : id
    }

    /// 選択と移動。扱わなかった操作は、falseを返して表示の拡大などに回す。
    private func arrange(_ event: GestureSurface.Event, _ rect: CGRect) -> Bool {
        let slack = 14 * canvasSize.width / rect.width
        func hit(_ point: CGPoint) -> UUID? { hitLayer(point, rect, slack: slack) }
        let target = model.selectedLayerID
        switch event {
        case .tap(let point), .longPress(let point):
            let found = hit(point)
            // 選んでいる文字をもう一度押したら、入力を始める。選択は、画像の外を押すとやめる。
            if case .tap = event, found != nil, found == model.selectedLayerID { model.editText() } else { model.selectedLayerID = found }
            if found == nil { explainLock(point, rect) }
            return true
        case .doubleTap(let point):
            guard let id = hit(point), let layer = model.document.layers.first(where: { $0.id == id }), !layer.isSubject else { return false }
            model.selectedLayerID = id
            if layer.text != nil { model.editText() }
            return true
        case .drag(let phase, let start, let location):
            if phase == .began {
                lastLocation = start
                (moving, turnsHandle) = (nil, false)
                if let layer = model.selectedLayer, !layer.isLocked, let quad = LayerBounds.quad(layer, model.document, frame: model.currentFrame) {
                    let handle = screenPoint(quad[2], rect)
                    turnsHandle = hypot(handle.x - start.x, handle.y - start.y) < 28
                }
                if !turnsHandle {
                    guard let id = hit(start), model.document.layers.contains(where: { $0.id == id && !$0.isLocked }) else { explainLock(start, rect); return true }
                    model.selectedLayerID = id
                    let center = model.center(of: id), quad = model.document.layers.first { $0.id == id }.flatMap { LayerBounds.quad($0, model.document, frame: model.currentFrame) } ?? []
                    let xs = quad.map { $0.x / canvasSize.width - center.x }, ys = quad.map { $0.y / canvasSize.height - center.y }
                    moving = (id, center, CGPoint(x: xs.min() ?? 0, y: ys.min() ?? 0), CGPoint(x: xs.max() ?? 0, y: ys.max() ?? 0))
                }
            }
            if turnsHandle, let id = model.selectedLayerID { turn(id, to: location, rect) } else if moving != nil { move(to: location, rect) }
            lastLocation = location
            if phase == .ended || phase == .cancelled { (moving, turnsHandle, guides, turning, angleGuide) = (nil, false, (nil, nil), nil, nil) }
            finish(phase)
            return true
        // 2本の指は、選んでいるものの近くで始めたときだけ、それを変形する。離れた場所では表示を拡大する。
        case .pinch(let phase, let factor, let point):
            if twoFingersTransform == nil { twoFingersTransform = grabs(point, rect) }
            let transforms = twoFingersTransform == true
            if phase == .ended || phase == .cancelled { twoFingersTransform = nil }
            guard transforms, let target else { return false }
            model.change { document in for id in model.transformTargets(target) { document.resize(id, by: factor) } }
            finish(phase)
            return true
        case .rotate(let phase, let degrees, let point):
            if twoFingersTransform == nil { twoFingersTransform = grabs(point, rect) }
            let transforms = twoFingersTransform == true
            if phase == .ended || phase == .cancelled { twoFingersTransform = nil }
            guard transforms, let target else { return false }
            rotate(target, by: degrees)
            if phase == .ended || phase == .cancelled { (turning, angleGuide) = (nil, nil) }
            finish(phase)
            return true
        case .pan(let phase, _):
            if phase == .ended || phase == .cancelled { defer { twoFingersTransform = nil }; return twoFingersTransform == true }
            return twoFingersTransform == true
        }
    }

    /// 選んでいるものか、そのすぐ近くか。小さなものも、2本の指で挟めるようにする。
    private func grabs(_ point: CGPoint, _ rect: CGRect) -> Bool {
        guard let layer = model.selectedLayer, !layer.isLocked, let quad = LayerBounds.quad(layer, model.document, frame: model.currentFrame)?.map({ screenPoint($0, rect) }) else { return false }
        let xs = quad.map(\.x), ys = quad.map(\.y), box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        return box.insetBy(dx: -44, dy: -44).contains(point)
    }

    /// ロックしたものに触れたときは、動かない理由を伝える。
    private func explainLock(_ point: CGPoint, _ rect: CGRect) {
        if LayerBounds.hit(canvasPoint(point, rect), model.document, frame: model.currentFrame, slack: 0, isLocked: true) != nil { model.notify("ロックされています") }
    }

    private func move(to location: CGPoint, _ rect: CGRect) {
        guard var state = moving else { return }
        state.center.x += (location.x - lastLocation.x) / rect.width
        state.center.y += (location.y - lastLocation.y) / rect.height
        moving = state
        // 中央、ほかのレイヤーの中心、キャンバスの端に吸い付ける。
        let members = model.transformTargets(state.id)
        let others = model.document.layers.filter { !members.contains($0.id) && $0.isVisible && !$0.isAdjustment && $0.strokes == nil }.map { model.center(of: $0.id) }
        /// 合わせる線と、そのときの中心。
        func snap(_ value: Double, _ centers: [Double], _ low: Double, _ high: Double, _ length: CGFloat) -> (line: Double, center: Double)? {
            guard model.snaps else { return nil }
            let options: [(line: Double, center: Double)] = ([0.5] + centers).map { ($0, $0) } + [(0, -low), (1, 1 - high)]
            return options.min { abs($0.center - value) < abs($1.center - value) }.flatMap { abs($0.center - value) * length < 7 ? $0 : nil }
        }
        let x = snap(state.center.x, others.map { Double($0.x) }, state.low.x, state.high.x, rect.width)
        let y = snap(state.center.y, others.map { Double($0.y) }, state.low.y, state.high.y, rect.height)
        guides = (x?.line, y?.line)
        let goal = CGPoint(x: x?.center ?? state.center.x, y: y?.center ?? state.center.y), now = model.center(of: state.id)
        model.change { document in for id in members { document.move(id, by: CGPoint(x: goal.x - now.x, y: goal.y - now.y)) } }
    }

    private func turn(_ id: UUID, to location: CGPoint, _ rect: CGRect) {
        let place = model.center(of: id), center = screenPoint(CGPoint(x: place.x * canvasSize.width, y: place.y * canvasSize.height), rect)
        let old = CGPoint(x: lastLocation.x - center.x, y: lastLocation.y - center.y), new = CGPoint(x: location.x - center.x, y: location.y - center.y)
        guard hypot(old.x, old.y) > 4, hypot(new.x, new.y) > 4 else { return }
        let degrees = (atan2(new.y, new.x) - atan2(old.y, old.x)) * 180 / .pi
        model.change { $0.resize(id, by: hypot(new.x, new.y) / hypot(old.x, old.y)) }
        rotate(id, by: degrees.remainder(dividingBy: 360), alone: true)
    }

    /// 切りのよい角度に吸い付けながら回す。
    private func rotate(_ id: UUID, by degrees: Double, alone: Bool = false) {
        let now = model.angle(of: id), raw = (turning ?? now) + degrees, snapped = model.snaps ? Arrangement.snappedAngle(raw) : nil
        (turning, angleGuide) = (raw, snapped)
        let change = (snapped ?? raw) - now
        model.change { document in for member in alone ? [id] : model.transformTargets(id) { document.rotate(member, by: change) } }
    }

    private func dragCorner(_ phase: GestureSurface.Phase, _ start: CGPoint, _ location: CGPoint, _ rect: CGRect) {
        if phase == .began {
            let points = geometry.outlineOnCanvas.map { screenPoint($0, rect) }
            let nearest = points.indices.min { hypot(points[$0].x - start.x, points[$0].y - start.y) < hypot(points[$1].x - start.x, points[$1].y - start.y) }!
            corner = hypot(points[nearest].x - start.x, points[nearest].y - start.y) < 44 ? nearest : nil
            lastLocation = start
        }
        guard let corner else { return }
        let transform = geometry.orientedToCanvas.inverted(), size = geometry.cropRect.size
        let a = canvasPoint(lastLocation, rect).applying(transform), b = canvasPoint(location, rect).applying(transform)
        var next = model.corners.wrappedValue
        next[corner].x += (b.x - a.x) / size.width
        next[corner].y += (b.y - a.y) / size.height
        // 四隅が交差する位置へは動かさない。
        let square = [CGPoint(x: 0, y: 0), CGPoint(x: 1_000, y: 0), CGPoint(x: 1_000, y: 1_000), CGPoint(x: 0, y: 1_000)]
        if Homography.isConvex(zip(square, next).map { CGPoint(x: $0.x + $1.x * 1_000, y: $0.y + $1.y * 1_000) }) { model.corners.wrappedValue = next }
        lastLocation = location
        finish(phase)
    }

    private func dragCrop(_ phase: GestureSurface.Phase, _ start: CGPoint, _ location: CGPoint, _ rect: CGRect) {
        if phase == .began {
            let crop = model.frame.crop.rect
            let frame = CGRect(x: rect.minX + crop.minX * rect.width, y: rect.minY + crop.minY * rect.height,
                               width: crop.width * rect.width, height: crop.height * rect.height)
            let nearest = CropMath.Handle.all.map { ($0, hypot($0.position(in: frame).x - start.x, $0.position(in: frame).y - start.y)) }.min { $0.1 < $1.1 }
            cropHandle = if let nearest, nearest.1 < 32 { nearest.0 } else if frame.contains(start) { .move } else { nil }
            lastLocation = start
        }
        guard let cropHandle else { return }
        let delta = CGPoint(x: (location.x - lastLocation.x) / rect.width, y: (location.y - lastLocation.y) / rect.height)
        lastLocation = location
        model.changeFrame { frame in
            frame.crop.rect = CropMath.drag(frame.crop.rect, cropHandle, by: delta, ratio: StickerEditorModel.normalizedRatio(frame.crop.aspect, frame))
        }
        finish(phase)
    }

    // MARK: 筆

    /// 指の動きを1本の線として記録する。2本目の指が触れたら、描きかけの線を取り消して拡大の操作に譲る。
    private func brush(_ phase: GestureSurface.Phase, _ start: CGPoint, _ location: CGPoint, begin: ([CGPoint]) -> Void, extend: (CGPoint) -> Void) {
        switch phase {
        case .began:
            model.commit()
            strokeStart = model.document
            trail = [start]
            begin(start == location ? [start] : [start, location])
        case .changed:
            guard strokeStart != nil else { return }
            trail = [location]
            extend(location)
        case .ended:
            trail = []
            strokeStart = nil
            model.commit()
        case .cancelled:
            trail = []
            if let strokeStart { model.change { $0 = strokeStart } }
            strokeStart = nil
            model.commit()
        }
    }

    /// 画面上での太さが拡大率によらず一定になるよう、元画像での太さに直す。
    private func sourceWidth(_ rect: CGRect) -> Double { model.brushSize * canvasSize.width / rect.width / geometry.canvasLength(1) }

    private func erase(_ phase: GestureSurface.Phase, _ start: CGPoint, _ location: CGPoint, _ rect: CGRect) {
        brush(phase, start, location) { points in
            let stroke = EraserStroke(mode: model.eraserMode, width: sourceWidth(rect), points: points.map { sourcePoint($0, rect) }, hardness: model.brushHardness, opacity: model.brushOpacity)
            model.changeFrame { $0.eraserStrokes.append(stroke) }
        } extend: { location in
            let point = sourcePoint(location, rect)
            model.changeFrame { if !$0.eraserStrokes.isEmpty { $0.eraserStrokes[$0.eraserStrokes.count - 1].points.append(point) } }
        }
    }

    private func retouch(_ phase: GestureSurface.Phase, _ start: CGPoint, _ location: CGPoint, _ rect: CGRect) {
        if model.retouchKind == .clone, model.cloneSource == nil { model.picksCloneSource = true; return }
        brush(phase, start, location) { points in
            var stroke = RetouchStroke(kind: model.retouchKind, width: sourceWidth(rect), points: points.map { sourcePoint($0, rect) }, hardness: model.brushHardness, opacity: model.brushOpacity)
            if let source = model.cloneSource, model.retouchKind == .clone { stroke.offset = CGPoint(x: source.x - stroke.points[0].x, y: source.y - stroke.points[0].y) }
            model.changeFrame { $0.retouches.append(stroke) }
        } extend: { location in
            let point = sourcePoint(location, rect)
            model.changeFrame { if !$0.retouches.isEmpty { $0.retouches[$0.retouches.count - 1].points.append(point) } }
        }
    }

    private func paintMask(_ phase: GestureSurface.Phase, _ start: CGPoint, _ location: CGPoint, _ rect: CGRect) {
        brush(phase, start, location) { points in
            let stroke = EraserStroke(mode: model.maskMode, width: model.brushSize / max(rect.width, rect.height), points: points.map { unitPoint($0, rect) }, hardness: model.brushHardness, opacity: model.brushOpacity)
            // 最初に「加える」で描いたら、描いた部分だけを範囲にする。
            let startsEmpty = model.mask == nil && model.maskMode == .restore
            model.changeMask { if startsEmpty { $0.isFilled = false }; $0.strokes.append(stroke) }
        } extend: { location in
            let point = unitPoint(location, rect)
            model.changeMask { if !$0.strokes.isEmpty { $0.strokes[$0.strokes.count - 1].points.append(point) } }
        }
    }

    private func draw(_ phase: GestureSurface.Phase, _ start: CGPoint, _ location: CGPoint, _ rect: CGRect) {
        /// レイヤーを動かしたあとでも、指の下に線が出るようにする。
        func place(_ point: CGPoint, _ layer: StickerLayer) -> CGPoint {
            let local = canvasPoint(point, rect).applying(layer.drawingTransform(canvas: canvasSize).inverted())
            return CGPoint(x: local.x / canvasSize.width, y: local.y / canvasSize.height)
        }
        brush(phase, start, location) { points in
            let existing = model.selectedLayer.flatMap { $0.strokes == nil || $0.isLocked ? nil : $0 }, layer = existing ?? StickerLayer(content: .drawing([]))
            let width = model.brushSize / min(rect.width, rect.height) / layer.scale
            let stroke = DrawingStroke(color: model.drawingColor.withOpacity(model.brushOpacity), width: width, points: points.map { place($0, layer) }, isEraser: model.drawsEraser, brush: model.drawingBrush)
            model.change { document in
                if existing == nil { document.layers.append(layer) }
                document.updateLayer(layer.id) { $0.content = .drawing(($0.strokes ?? []) + [stroke]) }
            }
            model.selectedLayerID = layer.id
        } extend: { location in
            guard let layer = model.selectedLayer, var strokes = layer.strokes, !strokes.isEmpty else { return }
            // 前の点に少し引き寄せて、手のぶれをならす。
            let last = strokes[strokes.count - 1].points.last ?? .zero, next = place(location, layer), follow = 1 - model.drawingSmoothing * 0.85
            strokes[strokes.count - 1].points.append(CGPoint(x: last.x + (next.x - last.x) * follow, y: last.y + (next.y - last.y) * follow))
            model.change { [strokes] in $0.updateLayer(layer.id) { $0.content = .drawing(strokes) } }
        }
    }

    private func lasso(_ phase: GestureSurface.Phase, _ start: CGPoint, _ location: CGPoint, finish: ([CGPoint]) -> Void) {
        switch phase {
        case .began: trail = [start, location]
        case .changed: trail.append(location)
        case .cancelled: trail = []
        case .ended:
            let points = trail
            trail = []
            finish(points)
        }
    }

    /// 触れたものを切り抜く。画像の外に出た部分は使わない。
    private func touch(_ points: [CGPoint], _ rect: CGRect) {
        let points = points.map { sourcePoint($0, rect) }.filter { (0..<1).contains($0.x) && (0..<1).contains($0.y) }
        if !points.isEmpty { model.run { await model.touch(points) } }
    }

    /// 指でなぞった形を図形にする。
    private func addShape(_ points: [CGPoint]) {
        guard points.count > 8 else { return }
        let canvas = canvasSize, side = min(canvas.width, canvas.height)
        let box = points.reduce(CGRect(origin: points[0], size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
        guard box.width > 0.02, box.height > 0.02 else { return }
        // 点が多いと編集データが大きくなるので、形が変わらない程度に間引く。
        let step = max(1, points.count / 60), thinned = stride(from: 0, to: points.count, by: step).map { points[$0] }
        var shape = ShapeStyle(kind: .freeform, width: box.width * canvas.width / side, height: box.height * canvas.height / side)
        shape.points = thinned.map { CGPoint(x: ($0.x - box.minX) / box.width, y: ($0.y - box.minY) / box.height) }
        model.drawsShape = false
        model.add(StickerLayer(content: .shape(shape), position: CGPoint(x: box.midX, y: box.midY)))
        model.openHome()
    }
}

extension FrameMotion {
    func transform(canvas: CGSize) -> CGAffineTransform {
        CGAffineTransform(translationX: -canvas.width / 2, y: -canvas.height / 2)
            .concatenating(.init(scaleX: scale, y: scale)).concatenating(.init(rotationAngle: rotation * .pi / 180))
            .concatenating(.init(translationX: canvas.width * (0.5 + x), y: canvas.height * (0.5 + y)))
    }
}

/// 選んでいるレイヤーの枠。右下のつまみで、1本の指でも拡大と回転ができる。
private struct SelectionFrame: View {
    let quad: [CGPoint]
    let isLocked: Bool

    var body: some View {
        ZStack {
            Path { $0.addLines(quad); $0.closeSubpath() }.stroke(.black.opacity(0.35), lineWidth: 3)
            Path { $0.addLines(quad); $0.closeSubpath() }.stroke(DS.Palette.active, style: StrokeStyle(lineWidth: 1.5, dash: isLocked ? [5, 4] : []))
            if !isLocked {
                OpticalIcon("arrow.up.left.and.arrow.down.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 26, height: 26).background(DS.Palette.active, in: .circle).position(quad[2])
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct CloneMark: View {
    let point: CGPoint
    var body: some View {
        Image(systemName: "plus").font(.title3.weight(.bold)).foregroundStyle(DS.Palette.active).shadow(color: .black, radius: 1).position(point).allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct CropOverlay: View {
    let crop: CGRect
    let rect: CGRect

    var body: some View {
        let frame = CGRect(x: rect.minX + crop.minX * rect.width, y: rect.minY + crop.minY * rect.height,
                           width: crop.width * rect.width, height: crop.height * rect.height)
        ZStack {
            Path { $0.addRect(rect); $0.addRect(frame) }.fill(.black.opacity(0.5), style: FillStyle(eoFill: true))
            Path { path in
                for step in 1...2 {
                    let (x, y) = (frame.minX + frame.width * CGFloat(step) / 3, frame.minY + frame.height * CGFloat(step) / 3)
                    path.move(to: CGPoint(x: x, y: frame.minY)); path.addLine(to: CGPoint(x: x, y: frame.maxY))
                    path.move(to: CGPoint(x: frame.minX, y: y)); path.addLine(to: CGPoint(x: frame.maxX, y: y))
                }
            }
            .stroke(.white.opacity(0.6), lineWidth: 0.5)
            Path(frame).stroke(.white, lineWidth: 1.5)
            ForEach(Array(CropMath.Handle.all.enumerated()), id: \.offset) { _, handle in
                Circle().fill(.white).shadow(radius: 1).frame(width: 14, height: 14).position(handle.position(in: frame))
            }
        }
        .accessibilityHidden(true)
    }
}
