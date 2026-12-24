import CoreGraphics
import CoreImage
import Foundation

enum StickerRenderError: LocalizedError {
    case empty
    var errorDescription: String? { "スタンプに何も表示されていません。切り抜きや消しゴムの範囲を確認してください。" }
}

/// 編集レシピから画像を作る。
///
/// アクターにして、重い処理がメインスレッドで動かないようにする。画面の表示と保存では別のインスタンスを使う。
actor StickerRenderer {
    enum Stage: Sendable, Hashable {
        /// 完成形。
        case final
        /// 切り取る前の全体。縁取りや文字は付けない。
        case uncropped(longSide: Int, layer: UUID? = nil)
        /// 編集前との比較用。切り取りと配置だけを反映する。
        case original
        /// 残る部分と消える部分の確認用。消える部分を赤く染める。
        case mask(layer: UUID?)
    }

    /// CIContextは作るのに時間がかかり、複数のスレッドから使えるため、共有する。
    static let colorContext = CIContext(options: [.cacheIntermediates: false, .workingFormat: CIFormat.RGBAh])
    static let maskContext = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: NSNull()])

    struct Output: Sendable {
        var data: Data
        var thumbnail: Data
    }

    /// 描き終えたレイヤーを使い回すための目印。見た目に関わる値だけを持つ。
    private struct LayerKey: Hashable { var layer: StickerLayer; var canvas: CanvasSettings; var frame: EditFrame?; var outline: OutlineSettings?; var bleed = 0 }

    private let loader = AssetLoader()
    private let painter = MaskPainter()
    private let retoucher = RetouchEngine()
    private var layerCache: [(key: LayerKey, raster: Raster)] = []
    private var letterCache: [(key: LayerKey, plate: Raster?, letters: [LetterPiece])] = []

    func render(_ document: StickerEditDocument, frame index: Int, assets: URL, stage: Stage = .final) throws -> Raster {
        try Task.checkCancellation()
        guard document.frames.indices.contains(index) else { throw ImageError.corrupted }
        return try autoreleasepool { try draw(document, document.frames[index], assets, stage) }
    }

    private func draw(_ document: StickerEditDocument, _ frame: EditFrame, _ assets: URL, _ stage: Stage) throws -> Raster {
        switch stage {
        case .uncropped(let side, let layer):
            let target = layer.map { document.frame(0, layer: $0) } ?? frame
            let shown = target.id == document.frames[0].id ? frame : target
            let canvas = StickerGeometry.uncroppedCanvas(shown, longSide: side)
            let raster = try picture(shown, StickerGeometry(uncropped: shown, longSide: side), Sheet(canvas: canvas.size), assets)
            let (adjustments, filter) = Self.colors(document, layer)
            return try ColorAdjuster.apply(adjustments, filter, to: raster, shortSide: canvas.shortSide)
        case .original:
            var plain = frame
            plain.retouches = []
            return try picture(plain, StickerGeometry(document, frame: plain), Sheet(canvas: document.canvas.size), assets, cutsOut: false)
        case .mask(let layer):
            let target = document.layers.first { $0.id == layer }?.image ?? frame, geometry = StickerGeometry(document, frame: target, layer: layer)
            let whole = try picture(target, geometry, Sheet(canvas: document.canvas.size), assets, cutsOut: false), kept = try picture(target, geometry, Sheet(canvas: document.canvas.size), assets).alphaMask
            let colors = whole.colors
            let red = Raster(colors: colors.map { SIMD4($0.x * 0.35 + 0.62, $0.y * 0.3, $0.z * 0.3, $0.w) }, width: whole.width, height: whole.height)
            return whole.mixed(with: red, mask: kept.inverted, amount: 1)
        case .final: return try compose(document, frame, assets)
        }
    }

    private static func colors(_ document: StickerEditDocument, _ id: UUID?) -> (AdjustmentSettings, FilterSettings) {
        guard let layer = document.layers.first(where: { $0.id == id }), !layer.isSubject else { return (document.adjustments, document.filter) }
        return (layer.adjustments, layer.filter)
    }

    /// 画像を読み込み、レタッチと切り抜きをしてから、キャンバスの位置に置く。
    private func picture(_ frame: EditFrame, _ geometry: StickerGeometry, _ sheet: Sheet, _ assets: URL, cutsOut: Bool = true) throws -> Raster {
        let needed = max(geometry.source.width, geometry.source.height) * geometry.scale
        let loaded = try loader.image(assets.appending(path: frame.asset), frame: frame, side: needed), image = try retoucher.apply(frame, to: loaded)
        let cutout = cutsOut ? try painter.cutout(frame, image: image, assets: assets) : Cutout(image: image, mask: nil)
        func paint(_ context: CGContext) {
            context.clip(to: geometry.cropRect)
            context.concatenate(geometry.sourceToOriented)
            let bounds = CGRect(origin: .zero, size: geometry.source)
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
            if let mask = cutout.mask { context.clip(to: bounds, mask: mask) }
            context.draw(cutout.image, in: bounds)
        }
        guard let quad = geometry.quad else {
            return try sheet.raster { context in
                context.concatenate(geometry.orientedToCanvas)
                paint(context)
            }
        }
        // 四隅を動かすときは、まっすぐな画像を作ってから変形する。
        let rect = geometry.cropRect, detail = min(geometry.scale, 2_048 / max(rect.width, rect.height))
        let flat = try Raster(size: CGSize(width: max(1, (rect.width * detail).rounded()), height: max(1, (rect.height * detail).rounded()))) { context in
            context.scaleBy(x: detail, y: detail)
            context.translateBy(x: -rect.minX, y: -rect.minY)
            paint(context)
        }
        func vector(_ point: CGPoint) -> CIVector { CIVector(x: point.x, y: sheet.canvas.height - point.y) }
        let bent = CIImage(cgImage: try flat.cgImage()).applyingFilter("CIPerspectiveTransform", parameters: [
            "inputTopLeft": vector(quad[0]), "inputTopRight": vector(quad[1]), "inputBottomRight": vector(quad[2]), "inputBottomLeft": vector(quad[3])])
        guard let result = Self.colorContext.createCGImage(bent, from: sheet.bounds, format: .RGBA8, colorSpace: Raster.colorSpace)
        else { throw ImageError.encodingFailed }
        return try Raster(result, width: Int(sheet.bounds.width), height: Int(sheet.bounds.height))
    }

    // MARK: レイヤーの合成

    private func compose(_ document: StickerEditDocument, _ frame: EditFrame, _ assets: URL) throws -> Raster {
        let canvas = document.canvas, sheet = document.sheet, bounds = sheet.bounds, layers = document.layers.filter { document.isVisible($0, in: frame) }
        var result: Raster?, base: MaskImage?
        let parts = document.animation, time = parts.movesParts ? document.time(of: frame.id) : 0, length = document.length
        let center = CGPoint(x: canvas.size.width * (0.5 + canvas.offset.x), y: canvas.size.height * (0.5 + canvas.offset.y))
        for layer in layers {
            try Task.checkCancellation()
            if layer.isAdjustment {
                guard let below = result else { continue }
                let changed = try ColorAdjuster.apply(layer.adjustments, layer.filter, to: below, shortSide: canvas.shortSide, bleed: sheet.bleed)
                var mask = try layer.mask.flatMap { $0.isEnabled ? $0 : nil }.map { sheet.extended(try MaskPainter.layerMask($0, canvas: canvas.size, assets: assets)) }
                if layer.isClipped, let base { mask = mask.map { $0.multiplied(by: base) } ?? base }
                result = below.mixed(with: changed, mask: mask, amount: layer.opacity * layer.adjustments.opacity)
                continue
            }
            var raster: Raster
            if let style = layer.text { raster = try movedText(layer, style, parts.text, time, sheet, document, frame, assets) } else {
                let own = document.sheet(for: layer)
                raster = try drawn(layer, own, document, frame, assets).moved(parts.picture.state(at: time, length: length), around: center, from: own, on: sheet)
            }
            let shadow = layer.isSubject ? document.shadow : layer.shadow, opacity = layer.opacity * (layer.isSubject ? document.adjustments.opacity : layer.adjustments.opacity)
            if layer.isClipped, let base { raster = raster.masked(by: base) } else if layers.contains(where: \.isClipped) { base = raster.alphaMask }
            // 文字の影は、文字を描くときに付けている。
            let castsShadow = shadow.isEnabled && layer.text == nil
            if result == nil, !castsShadow, opacity >= 1 { result = raster; continue }
            let below = try result?.cgImage(), image = try raster.cgImage()
            result = try sheet.raster { context in
                if let below { context.drawUpright(below, in: bounds) }
                context.setAlpha(opacity)
                context.setBlendMode(layer.blend.mode)
                context.withShadow(castsShadow ? shadow : ShadowSettings(), shortSide: canvas.shortSide) { context.drawUpright(image, in: bounds) }
            }
        }
        let finished = try result ?? sheet.raster { _ in }, motion = frame.motion
        guard motion != FrameMotion() else { return sheet.trimmed(finished) }
        let image = try finished.cgImage(), size = canvas.size
        return try Raster(size: size) { context in
            context.translateBy(x: size.width * (0.5 + motion.x), y: size.height * (0.5 + motion.y))
            context.rotate(by: motion.rotation * .pi / 180)
            context.scaleBy(x: motion.scale, y: motion.scale)
            context.drawUpright(image, in: bounds.offsetBy(dx: -size.width / 2, dy: -size.height / 2))
        }
    }

    /// 文字の動きを付ける。
    private func movedText(_ layer: StickerLayer, _ style: TextStyle, _ motion: PartMotion, _ time: Double, _ sheet: Sheet, _ document: StickerEditDocument, _ frame: EditFrame, _ assets: URL) throws -> Raster {
        let size = document.canvas.size, pivot = CGPoint(x: layer.position.x * size.width, y: layer.position.y * size.height), own = document.sheet(for: layer)
        let count = min(PartMotion.maxPieces, TextRenderer.letterCount(style)), length = document.length, whole = motion.state(at: time, length: length)
        guard motion.isByLetter, count > 1 else { return try drawn(layer, own, document, frame, assets).moved(whole, around: pivot, from: own, on: sheet) }
        let states = (0..<count).map { motion.state(at: time, length: length, piece: $0, of: count) }
        if whole.isResting, states.allSatisfy(\.isResting) { return try drawn(layer, own, document, frame, assets).moved(whole, around: pivot, from: own, on: sheet) }
        let pieces = try letterPieces(layer, style, count, own, document, assets)
        var calm = motion
        if !motion.enters, !motion.leaves { calm.sways = false }
        let plate = try pieces.plate?.moved(calm.state(at: time, length: length), around: pivot, from: own, on: sheet).cgImage()
        // 隣の文字の縁で、文字の面が隠れないように、面だけをあとから重ねる。
        let layers = try [\LetterPiece.body, \.face].flatMap { path in try zip(pieces.letters, states).map { piece, state in try piece[keyPath: path].moved(state, around: piece.center, from: own, on: sheet).cgImage() } }
        return try sheet.raster { context in
            for image in [plate].compactMap(\.self) + layers { context.drawUpright(image, in: sheet.bounds) }
        }
    }

    private struct LetterPiece { var body: Raster; var face: Raster; var center: CGPoint }

    /// 文字を、一緒に動かすまとまりに分けて描いておく。
    private func letterPieces(_ layer: StickerLayer, _ style: TextStyle, _ count: Int, _ sheet: Sheet, _ document: StickerEditDocument, _ assets: URL) throws -> (plate: Raster?, letters: [LetterPiece]) {
        var look = layer
        (look.name, look.opacity, look.blend, look.isLocked, look.isClipped, look.groupID, look.frameID) = ("", 1, .normal, false, false, nil, nil)
        let size = document.canvas.size, key = LayerKey(layer: look, canvas: CanvasSettings(width: document.canvas.width, height: document.canvas.height), frame: nil, outline: nil, bleed: sheet.bleed)
        if let hit = letterCache.first(where: { $0.key == key }) { return (hit.plate, hit.letters) }
        let mask = try layer.mask.flatMap { $0.isEnabled ? sheet.extended(try MaskPainter.layerMask($0, canvas: size, assets: assets)) : nil }
        func paint(_ part: TextRenderer.Part) throws -> Raster {
            try Task.checkCancellation()
            let raster = try sheet.raster { try TextRenderer.draw(layer, style, in: $0, canvas: size, part: part, bleed: sheet.bleed) }
            return mask.map(raster.masked) ?? raster
        }
        let total = TextRenderer.letterCount(style)
        let letters = try (0..<count).map { index in
            let range = total * index / count..<total * (index + 1) / count, face = try paint(.letters(range, isFace: true)), box = face.alphaMask.box
            return LetterPiece(body: try paint(.letters(range, isFace: false)), face: face,
                               center: box.map { CGPoint(x: sheet.bounds.minX + $0.midX * sheet.bounds.width, y: sheet.bounds.minY + $0.midY * sheet.bounds.height) } ?? CGPoint(x: layer.position.x * size.width, y: layer.position.y * size.height))
        }
        let plate = style.background == nil ? nil : try paint(.plate)
        letterCache.append((key, plate, letters))
        if letterCache.count > 2 { letterCache.removeFirst() }
        return (plate, letters)
    }

    /// 1枚のレイヤーを、重ねる前の状態まで描く。中身が変わっていなければ、前に描いたものを使う。
    private func drawn(_ layer: StickerLayer, _ sheet: Sheet, _ document: StickerEditDocument, _ frame: EditFrame, _ assets: URL) throws -> Raster {
        var look = layer
        (look.name, look.opacity, look.blend, look.isLocked, look.isClipped, look.groupID, look.frameID) = ("", 1, .normal, false, false, nil, nil)
        look.adjustments.opacity = 1
        var key = LayerKey(layer: look, canvas: CanvasSettings(width: document.canvas.width, height: document.canvas.height), frame: nil, outline: nil, bleed: sheet.bleed)
        if layer.isSubject {
            key.canvas = document.canvas
            key.layer.adjustments = document.adjustments
            key.layer.adjustments.opacity = 1
            key.layer.filter = document.filter
            key.outline = document.outline
            key.frame = frame
            key.frame?.motion = FrameMotion()
        } else if layer.text == nil { key.layer.shadow = ShadowSettings() }
        if let index = layerCache.firstIndex(where: { $0.key == key }) {
            let hit = layerCache.remove(at: index)
            layerCache.append(hit)
            return hit.raster
        }
        let raster = try paint(layer, sheet, document, frame, assets)
        layerCache.append((key, raster))
        while layerCache.count > 1, layerCache.count > 24 || layerCache.reduce(0, { $0 + $1.raster.pixels.count }) > 64_000_000 { layerCache.removeFirst() }
        return raster
    }

    private func paint(_ layer: StickerLayer, _ sheet: Sheet, _ document: StickerEditDocument, _ frame: EditFrame, _ assets: URL) throws -> Raster {
        let canvas = document.canvas, size = canvas.size
        func masked(_ raster: Raster) throws -> Raster {
            guard let mask = layer.mask, mask.isEnabled else { return raster }
            return raster.masked(by: sheet.extended(try MaskPainter.layerMask(mask, canvas: size, assets: assets)))
        }
        switch layer.content {
        case .subject:
            let subject = try picture(frame, StickerGeometry(document, frame: frame), sheet, assets)
            return try Silhouette.outlined(masked(ColorAdjuster.apply(document.adjustments, document.filter, to: subject, shortSide: canvas.shortSide, bleed: sheet.bleed)), document.outline, shortSide: canvas.shortSide)
        case .image(let image):
            let raster = try picture(image, StickerGeometry(document, frame: image, layer: layer.id), sheet, assets)
            return try Silhouette.outlined(masked(ColorAdjuster.apply(layer.adjustments, layer.filter, to: raster, shortSide: canvas.shortSide, bleed: sheet.bleed)), layer.outline, shortSide: canvas.shortSide)
        case .text(let style): return try masked(sheet.raster { try TextRenderer.draw(layer, style, in: $0, canvas: size, bleed: sheet.bleed) })
        case .shape(let shape):
            return try Silhouette.outlined(masked(sheet.raster { context in
                context.translateBy(x: layer.position.x * size.width, y: layer.position.y * size.height)
                context.rotate(by: layer.rotation * .pi / 180)
                context.scaleBy(x: layer.isFlipped ? -layer.scale : layer.scale, y: layer.scale)
                LayerArtist.draw(shape, in: context, canvas: size)
            }), layer.outline, shortSide: canvas.shortSide)
        case .drawing(let strokes):
            let ink = try sheet.raster { context in
                context.concatenate(layer.drawingTransform(canvas: size))
                LayerArtist.draw(strokes, in: context, canvas: size)
            }
            return try Silhouette.outlined(masked(layer.lettering.map { try TextRenderer.decorated(layer, $0, ink, shortSide: canvas.shortSide) } ?? ink), layer.outline, shortSide: canvas.shortSide)
        case .art(let art):
            let draw = try art.artist(layer.palette)
            return try Silhouette.outlined(masked(sheet.raster { context in
                context.translateBy(x: layer.position.x * size.width, y: layer.position.y * size.height)
                context.rotate(by: layer.rotation * .pi / 180)
                let scale = layer.scale * min(size.width, size.height) / 512
                context.scaleBy(x: layer.isFlipped ? -scale : scale, y: scale)
                context.translateBy(x: -256, y: -256)
                draw(context)
            }), layer.outline, shortSide: canvas.shortSide)
        case .adjustment: return try sheet.raster { _ in }
        }
    }

    /// 主役の形。選択範囲の「被写体」に使う。
    func subjectMask(_ document: StickerEditDocument, frame index: Int, assets: URL) throws -> MaskImage {
        var plain = document
        plain.outline.isEnabled = false
        plain.shadow.isEnabled = false
        plain.adjustments = AdjustmentSettings()
        plain.filter = FilterSettings()
        plain.layers = [.subject]
        return try render(plain, frame: index, assets: assets).alphaMask
    }

    /// 保存用の画像を作る。静止画はPNG、アニメーションはAPNG。
    func export(_ document: StickerEditDocument, assets: URL, progress: @Sendable (Double) -> Void = { _ in }) throws -> Output {
        let delays = document.frameDelays
        var frames: [RasterFrame] = []
        for index in document.frames.indices {
            frames.append(RasterFrame(raster: try render(document, frame: index, assets: assets), delay: delays[index]))
            progress(Double(index + 1) / Double(document.frames.count + 1))
        }
        guard let visible = frames.first(where: \.raster.hasVisiblePixels) else { throw StickerRenderError.empty }
        let data = document.isAnimated ? try ImageEncoder.apng(frames, loopCount: document.animation.loopCount) : try ImageEncoder.png(visible.raster)
        let scale = min(1, 240 / Double(max(visible.raster.width, visible.raster.height)))
        let thumbnail = try Raster(visible.raster.cgImage(), width: max(1, Int(Double(visible.raster.width) * scale)),
                                   height: max(1, Int(Double(visible.raster.height) * scale)))
        progress(1)
        return Output(data: data, thumbnail: try ImageEncoder.png(thumbnail))
    }

    /// 被写体の認識や背景色の判定に使う、向きを補正した元画像。
    func sourceImage(_ frame: EditFrame, assets: URL) throws -> CGImage {
        try loader.image(assets.appending(path: frame.asset), frame: frame, side: 1_024)
    }

    /// メモリが足りないときに、作り直せるものを手放す。
    func purge() { (layerCache, letterCache) = ([], []) }
}

extension MaskImage {
    func multiplied(by other: MaskImage) -> MaskImage {
        MaskImage(width: width, height: height, pixels: Data(zip(pixels, other.pixels).map { UInt8((Int($0) * Int($1) + 127) / 255) }))
    }
}

extension StickerLayer {
    /// 手描きの線を描いたときの位置から、今の位置への変換。
    func drawingTransform(canvas: CGSize) -> CGAffineTransform {
        CGAffineTransform(translationX: -canvas.width / 2, y: -canvas.height / 2)
            .concatenating(.init(scaleX: isFlipped ? -scale : scale, y: scale))
            .concatenating(.init(rotationAngle: rotation * .pi / 180))
            .concatenating(.init(translationX: position.x * canvas.width, y: position.y * canvas.height))
    }
}
