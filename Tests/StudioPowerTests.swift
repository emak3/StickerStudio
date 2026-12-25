import AVFoundation
import CoreGraphics
import Foundation
import simd
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import UniversalStickerManager

/// 触れた場所のまわりを、丸く選ぶ部品。
private struct CircleSegmenter: TouchSegmenting {
    var radius = 0.12
    var blank: ClosedRange<Double>? // この横の位置には、何もない。
    func needsDownload() async -> Bool { false }
    func download() async throws {}
    func segment(_ image: CGImage, box: CGRect?, keep: [CGPoint], drop: [CGPoint]) async throws -> MaskImage? {
        guard let first = keep.first, blank?.contains(first.x) != true else { return nil }
        let size = CGSize(width: image.width, height: image.height), radius = radius * size.width
        return try MaskImage(width: image.width, height: image.height) { context in
            context.setFillColor(gray: 1, alpha: 1)
            // 本物と同じく、最初に触れたものだけを返す。
            context.fillEllipse(in: CGRect(x: first.x * size.width - radius, y: first.y * size.height - radius, width: radius * 2, height: radius * 2))
        }
    }
}

@MainActor @Suite struct TouchCutoutTests {
    private func open(animated: Bool = false, engine: CircleSegmenter = CircleSegmenter()) async throws -> StickerEditorModel {
        let stack = try TestStack(client: FakeLINEClient.still(count: 3)), studio = StudioRepository(library: stack.library)
        var pack = try await studio.createPack(title: "自作", author: "作者")
        let url = animated ? try StudioFixtures.gif(frames: 4, delay: 0.1) : try StudioFixtures.write(StudioFixtures.quadrants(200, 200), type: .png)
        _ = try await studio.addImages([url], to: pack)
        pack = try #require(try await stack.library.loadPacks().first { $0.id == pack.id })
        let model = StickerEditorModel(pack: pack, stickerID: pack.pack.stickers[0].id, studio: studio, touchEngine: engine)
        await model.load()
        model.select(.background)
        return model
    }

    private func mask(_ model: StickerEditorModel) throws -> MaskImage { try #require(model.maskImage(model.frame.background.masks[0].file)) }

    /// 離れたものも足せて、消せて、1つずつ元に戻せる。
    @Test func addsAndRemovesWhatIsTouched() async throws {
        let model = try await open()
        model.startsTouching = true
        await model.touch([CGPoint(x: 0.3, y: 0.25)])
        #expect(model.frame.background.method == .touch && !model.startsTouching && model.picksByTouch && model.errorMessage == nil)
        // 上下が逆になっていないことも確かめる。
        #expect(try mask(model).contains([CGPoint(x: 0.3, y: 0.25)]) && !mask(model).contains([CGPoint(x: 0.3, y: 0.75)]))
        await model.touch([CGPoint(x: 0.75, y: 0.7)])
        #expect(try mask(model).contains([CGPoint(x: 0.3, y: 0.25)]) && mask(model).contains([CGPoint(x: 0.75, y: 0.7)]))
        model.touchKeeps = false
        await model.touch([CGPoint(x: 0.3, y: 0.25)])
        #expect(try !mask(model).contains([CGPoint(x: 0.3, y: 0.25)]) && mask(model).contains([CGPoint(x: 0.75, y: 0.7)]))
        #expect(model.frame.background.touches.map(\.keeps) == [true, true, false])
        model.undo()
        #expect(try mask(model).contains([CGPoint(x: 0.3, y: 0.25)]) && model.frame.background.touches.count == 2)
        model.undo(); model.undo()
        #expect(model.frame.background.masks.isEmpty && !model.picksByTouch)
    }

    @Test func explainsWhenNothingIsThere() async throws {
        let model = try await open(engine: CircleSegmenter(blank: 0.6...1))
        model.touchKeeps = false
        await model.touch([CGPoint(x: 0.3, y: 0.3)])
        #expect(model.frame.background.masks.isEmpty && model.notice != nil)
        model.touchKeeps = true
        await model.touch([CGPoint(x: 0.8, y: 0.3)])
        #expect(model.cutoutFailure != nil && model.frame.background.masks.isEmpty && model.activity == nil)
    }

    /// 動く画像では、触れたコマから隣のコマへ広げる。
    @Test func followsAcrossFrames() async throws {
        let model = try await open(animated: true)
        model.frameIndex = 2
        await model.touch([CGPoint(x: 0.5, y: 0.5)])
        #expect(model.document.frames.allSatisfy { $0.background.masks.count == 1 && $0.background.isEnabled })
        #expect(model.document.frames.map(\.background.touches.count) == [0, 0, 1, 0])
        // 動きを付けただけのコマは、同じマスクを使う。
        let still = try await open()
        still.apply(.bounce)
        still.select(.background)
        await still.touch([CGPoint(x: 0.5, y: 0.5)])
        #expect(Set(still.document.frames.flatMap(\.background.masks).map(\.file)).count == 1 && still.document.frames.allSatisfy(\.background.isEnabled))
    }

    @Test func tracesAreReducedToAFewPoints() {
        let line = CutoutTouch(points: (0...100).map { CGPoint(x: 0.1 + Double($0) * 0.007, y: 0.5) })
        #expect(line.samples.count == 4 && line.samples.first?.x == 0.1 && abs((line.samples.last?.x ?? 0) - 0.8) < 0.001)
        #expect(CutoutTouch(points: [CGPoint(x: 0.2, y: 0.2)]).samples.count == 1)
    }

    @Test func findsTheMiddleAndTheFrameOfAMask() throws {
        let mask = try MaskImage(width: 200, height: 100) { $0.setFillColor(gray: 1, alpha: 1); $0.fill(CGRect(x: 40, y: 20, width: 80, height: 40)) }
        let box = try #require(mask.box), core = try #require(mask.core)
        #expect(box == CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4))
        #expect(mask.contains([core]) && abs(core.y - 0.4) < 0.08)
        #expect(MaskImage(width: 4, height: 4, pixels: Data(count: 16)).box == nil && MaskImage(width: 4, height: 4, pixels: Data(count: 16)).core == nil)
    }

    /// 本物の認識。必要なデータがまだない端末では、受け取らずに状態だけを伝える。
    @Test func realSegmentation() async throws {
        guard let engine = TouchCutout.engine else { return }
        guard await !engine.needsDownload() else { print("STUDIO touch: 認識のデータが未取得"); return }
        let image = try StudioFixtures.disc(600, radius: 150).cgImage(), white = try Raster(size: CGSize(width: 600, height: 600)) { $0.setFillColor(gray: 1, alpha: 1); $0.fill(CGRect(x: 0, y: 0, width: 600, height: 600)); $0.drawUpright(image, in: CGRect(x: 0, y: -100, width: 600, height: 600)) }.cgImage()
        let start = ContinuousClock.now, mask = try await TouchCutout.mask(in: white, touches: [CutoutTouch(points: [CGPoint(x: 0.5, y: 0.33)])], current: nil, restarts: true, engine: engine)
        print("STUDIO touch: \(ContinuousClock.now - start) coverage \(mask.coverage)")
        #expect(mask.contains([CGPoint(x: 0.5, y: 0.33)]) && !mask.contains([CGPoint(x: 0.5, y: 0.9)]))
    }
}

@Suite struct PartMotionTests {
    private static let combinations = (1..<8).map { PartMotion(enters: $0 & 1 > 0, sways: $0 & 2 > 0, leaves: $0 & 4 > 0) }

    /// 最初のコマはすべて見えていて、最後のコマからなめらかにつながる。
    @Test(arguments: combinations) func startsAndEndsVisible(_ motion: PartMotion) {
        for piece in 0..<5 {
            let first = motion.state(at: 0, piece: piece, of: 5), last = motion.state(at: 0.9999, piece: piece, of: 5)
            #expect(first.opacity == 1 && first.motion.scale > 0.99)
            #expect(last.opacity > 0.99 && abs(last.motion.scale - 1) < 0.02 && abs(last.motion.rotation - first.motion.rotation) < 0.2)
        }
        let hides = (0..<100).contains { motion.state(at: Double($0) / 100).opacity == 0 }
        #expect(hides == (motion.enters || motion.leaves))
    }

    /// 1文字ずつ、順に現れる。
    @Test func lettersEnterInOrder() {
        let motion = PartMotion(enters: true, leaves: true)
        let starts = (0..<4).map { piece in (0..<200).first { motion.state(at: 0.55 + Double($0) / 450, piece: piece, of: 4).opacity == 1 && Double($0) / 450 > 0.07 } ?? 999 }
        #expect(starts == starts.sorted() && Set(starts).count == 4)
    }

    private func document() -> StickerEditDocument {
        var document = StickerEditDocument(frames: [EditFrame(asset: "a.png", width: 200, height: 200, contentHash: "h")])
        document.layers.append(.text(TextStyle(text: "やった ね", size: 0.2)))
        return document
    }

    /// 止まった絵にはコマを足し、動きをなくすと1枚に戻す。
    @Test func addsAndRemovesFrames() {
        var document = document()
        document.setMotion(\.text, PartMotion(enters: true))
        #expect(document.frames.count == PartMotion.frameCount && Set(document.frames.map(\.id)).count == PartMotion.frameCount && document.isAnimated)
        document.setMotion(\.picture, PartMotion(sways: true))
        document.setMotion(\.text, PartMotion())
        #expect(document.frames.count == PartMotion.frameCount)
        document.setMotion(\.picture, PartMotion())
        #expect(document.frames.count == 1)
        // 全体の動きと重ねても、どちらも最後まで続く。
        MotionPreset.bounce.apply(to: &document)
        document.setMotion(\.text, PartMotion(enters: true))
        #expect(document.frames.count == 24 && document.frames[3].motion == document.frames[15].motion && document.frames[3].motion != FrameMotion())
        MotionPreset.swing.apply(to: &document)
        #expect(document.frames.count == 24)
        document.setMotion(\.text, PartMotion())
        #expect(document.frames.contains { $0.motion != FrameMotion() })
    }

    /// 文字だけが動き、絵は動かない。止まっている間は、動きのないときと同じ絵になる。
    @Test(arguments: [TextStyle.Warp.none, .bounce, .arch]) func movesOnlyTheText(_ warp: TextStyle.Warp) async throws {
        let url = try StudioFixtures.write(StudioFixtures.disc(200, radius: 60), type: .png), assets = url.deletingLastPathComponent(), renderer = StickerRenderer()
        var document = document()
        document.frames[0].asset = url.lastPathComponent
        (document.canvas.width, document.canvas.height) = (256, 256)
        document.canvas.scale = 0.5
        document.layers[1].content = .text(TextStyle(text: "やった ね", size: 0.16, warp: warp, background: .white))
        document.setMotion(\.text, PartMotion(enters: true, leaves: true))
        let rest = try await renderer.render(document.resting, frame: 0, assets: assets), first = try await renderer.render(document, frame: 0, assets: assets)
        #expect(rest == first)
        var plain = document
        plain.layers.remove(at: 1)
        let gone = try #require(document.frames.indices.first { document.animation.text.state(at: document.time(of: document.frames[$0].id), piece: 3, of: 4).opacity == 0 && document.animation.text.state(at: document.time(of: document.frames[$0].id)).opacity == 0 })
        let middle = try await renderer.render(document, frame: gone, assets: assets), empty = try await renderer.render(plain, frame: gone, assets: assets)
        #expect(StudioFixtures.difference(middle, empty) < StudioFixtures.difference(first, empty) * 0.4)
        // 分けて描いた文字を元の位置に重ねると、まとめて描いた文字とほぼ同じになる。
        let layer = document.layers[1], style = try #require(layer.text), size = CGSize(width: 256, height: 256)
        let whole = try Raster(size: size) { try TextRenderer.draw(layer, style, in: $0, canvas: size) }
        let parts = try Raster(size: size) { context in
            for part in [.plate] + (0..<4).map({ TextRenderer.Part.letters($0..<($0 + 1), isFace: false) }) + (0..<4).map({ .letters($0..<($0 + 1), isFace: true) }) { try TextRenderer.draw(layer, style, in: context, canvas: size, part: part) }
        }
        #expect(TextRenderer.letterCount(style) == 4 && StudioFixtures.difference(whole, parts) < 0.012, "\(StudioFixtures.difference(whole, parts))")
    }

    /// 枠の外にはみ出した部分も、傾いたり動いたりしたときに見える。空いたところが透けない。
    @Test(arguments: [false, true]) func partsOutsideTheCanvasComeBack(_ isWhole: Bool) async throws {
        let red = try Raster(size: CGSize(width: 200, height: 200)) { $0.setFillColor(red: 1, green: 0, blue: 0, alpha: 1); $0.fill(CGRect(x: 0, y: 0, width: 200, height: 200)) }
        let url = try StudioFixtures.write(red, type: .png), assets = url.deletingLastPathComponent(), renderer = StickerRenderer()
        var document = StickerEditDocument(frames: [EditFrame(asset: url.lastPathComponent, width: 200, height: 200, contentHash: "h")])
        (document.canvas.width, document.canvas.height, document.canvas.margin, document.canvas.scale) = (256, 256, 0, 1.6)
        let still = try await renderer.render(document, frame: 0, assets: assets)
        #expect(document.sheet.bleed == 0)
        if isWhole { MotionPreset.swing.apply(to: &document) } else { document.setMotion(\.picture, PartMotion(sways: true)) }
        #expect((76...78).contains(document.sheet.bleed))
        for index in document.frames.indices {
            let raster = try await renderer.render(document, frame: index, assets: assets)
            #expect(raster.width == 256 && raster.height == 256 && [(1, 1), (254, 1), (1, 254), (254, 254)].allSatisfy { !raster.isClear($0.0, $0.1) }, "\(index)")
            if index == 0, !isWhole { #expect(raster == still) }
        }
    }

    /// 余分に描いても、枠の中の見た目は変わらない。
    @Test(arguments: [FilterSettings.Kind.none, .vintage, .manga, .aurora, .glitch, .halftone, .pixelate]) func drawingOutsideKeepsTheInside(_ kind: FilterSettings.Kind) async throws {
        let url = try StudioFixtures.write(SampleArt.cat.raster(), type: .png), assets = url.deletingLastPathComponent(), renderer = StickerRenderer()
        var document = StickerEditDocument(frames: [EditFrame(asset: url.lastPathComponent, width: 512, height: 512, contentHash: "h")])
        document.canvas.offset = CGPoint(x: 0.3, y: 0.25)
        (document.filter.kind, document.filter.intensity) = (kind, 1)
        document.adjustments.vignette = 0.5
        document.outline.isEnabled = true
        var words = StickerLayer.text(TextStyle(text: "やった", size: 0.3, depth: 0.1), at: CGPoint(x: 0.15, y: 0.9))
        words.outline.isEnabled = true
        document.layers.append(words)
        let still = try await renderer.render(document, frame: 0, assets: assets)
        document.setMotion(\.picture, PartMotion(enters: true))
        document.setMotion(\.text, PartMotion(enters: true))
        #expect(document.sheet.bleed > 50)
        let moving = try await renderer.render(document, frame: 0, assets: assets)
        #expect(StudioFixtures.difference(still, moving) < 0.01, "\(StudioFixtures.difference(still, moving))")
    }

    /// 透明な地に置いた、赤い丸。
    private static func ball(_ radius: Double) throws -> Raster {
        try Raster(size: CGSize(width: 200, height: 200)) { $0.setFillColor(red: 1, green: 0, blue: 0, alpha: 1); $0.fillEllipse(in: CGRect(x: 100 - radius, y: 100 - radius, width: radius * 2, height: radius * 2)) }
    }

    /// 右へ動かしてから離した記録。
    private static func swipe(_ interval: Double = 1 / 60) -> [FrameMotion] {
        var recorder = MotionRecorder()
        for step in 1...Int((1 / interval).rounded()) { recorder.step(to: FrameMotion(x: min(0.4, Double(step) * interval)), by: interval) }
        return recorder.finished()
    }

    /// 指の動きは、元の位置から始まって元の位置に戻る。画面の更新の速さが違っても、同じ動きになる。
    @Test func recordsTheFinger() throws {
        let slow = Self.swipe(1 / 30.0), fast = Self.swipe(1 / 120.0), last = try #require(fast.last)
        #expect(fast.first == FrameMotion() && abs(last.x) < 1e-9 && abs(last.rotation) < 1e-9 && last.scale == 1)
        #expect(slow.count == fast.count && zip(slow, fast).allSatisfy { abs($0.x - $1.x) < 0.02 })
        #expect(fast.contains { $0.x > 0.38 } && fast.contains { $0.rotation > 3 } && fast.allSatisfy { abs($0.rotation) <= 14 })
        var still = MotionRecorder(), long = MotionRecorder()
        for _ in 0..<60 { still.step(to: FrameMotion(x: 0.003), by: 0.016) }
        #expect(still.finished().isEmpty)
        while !long.isFull { long.step(to: FrameMotion(y: -0.2, rotation: 725), by: 0.016) }
        #expect(abs(long.elapsed - 3) < 0.001 && long.finished().count == 68 && long.finished().last?.rotation == 720)
    }

    /// 指の動きの長さに合わせてコマを作り、外すと1枚に戻す。保存しても残る。
    @Test func tracesBecomeFrames() throws {
        var document = document()
        let trace = Self.swipe(), motion = PartMotion(traced: trace)
        document.setMotion(\.picture, motion)
        #expect(abs(document.length - Double(trace.count - 1) * PartMotion.traceInterval) < 0.07 && document.frames[0].delay == PartMotion.traceDelay)
        let moved = document.frames.map { document.animation.picture.state(at: document.time(of: $0.id), length: document.length).motion.x }
        #expect(moved[0] == 0 && moved.max()! > 0.37 && moved.last! < 0.1)
        #expect(try JSONDecoder().decode(StickerEditDocument.self, from: JSONEncoder().encode(document)) == document)
        document.setMotion(\.text, PartMotion(enters: true))
        #expect(document.length > 1.9)
        document.setMotion(\.picture, PartMotion())
        #expect(document.frames.count == 24 && document.frames[0].delay == MotionPreset.delay)
        document.setMotion(\.text, PartMotion())
        #expect(document.frames.count == 1)
        // 全体の動きと重ねても、つなぎ目がずれない。
        MotionPreset.bounce.apply(to: &document)
        document.setMotion(\.picture, motion)
        #expect(document.frames.count.isMultiple(of: 12) && document.length >= document.animation.partLength - 0.01 && Set(document.frames.map(\.id)).count == document.frames.count)
        document.setMotion(\.picture, PartMotion())
        #expect(document.frames.contains { $0.motion != FrameMotion() })
    }

    /// あとの文字ほど遅れてついてきて、最後はすべて元の位置に戻る。
    @Test func lettersFollowTheFinger() {
        let motion = PartMotion(traced: Self.swipe()), length = motion.length(trails: true)
        let early = (0..<4).map { motion.state(at: 0.3 / length, length: length, piece: $0, of: 4).motion.x }
        #expect(early == early.sorted(by: >) && early[0] > 0.2 && early[3] < 0.05)
        #expect((0..<4).allSatisfy { abs(motion.state(at: 0.9999, length: length, piece: $0, of: 4).motion.x) < 0.01 })
        // 短いアニメーションに付けても、最後まで収まる。
        #expect(abs(motion.state(at: 0.9999, length: 0.4).motion.x) < 0.01 && motion.state(at: 0.5, length: 0.4).motion.x > 0.2)
    }

    /// 絵は指の動きどおりに動き、文字は動かない。
    @Test func fingerMovesThePicture() async throws {
        let url = try StudioFixtures.write(Self.ball(60), type: .png), assets = url.deletingLastPathComponent(), renderer = StickerRenderer()
        var document = StickerEditDocument(frames: [EditFrame(asset: url.lastPathComponent, width: 200, height: 200, contentHash: "h")])
        (document.canvas.width, document.canvas.height, document.canvas.scale) = (256, 256, 0.3)
        let still = try await renderer.render(document, frame: 0, assets: assets)
        document.setMotion(\.picture, PartMotion(traced: Self.swipe()))
        #expect(try await renderer.render(document, frame: 0, assets: assets) == still)
        let far = try #require(document.frames.indices.max { a, b in x(a) < x(b) }), box = try #require(try await renderer.render(document, frame: far, assets: assets).alphaMask.box)
        #expect(abs(box.midX - 0.5 - x(far)) < 0.02 && x(far) > 0.37)
        func x(_ index: Int) -> Double { document.animation.picture.state(at: document.time(of: document.frames[index].id), length: document.length).motion.x }
    }

    /// 続けて動かした結果は、1つずつ動かしたときと同じ場所になる。
    @Test func motionsCombine() {
        let a = FrameMotion(x: 0.1, y: -0.05, scale: 0.8, rotation: 20), b = FrameMotion(x: -0.2, y: 0.1, scale: 1.3, rotation: -50), size = CGSize(width: 100, height: 100), point = CGPoint(x: 70, y: 20)
        let one = point.applying(a.transform(canvas: size)).applying(b.transform(canvas: size)), both = point.applying(a.followed(by: b).transform(canvas: size))
        #expect(hypot(one.x - both.x, one.y - both.y) < 1e-9)
    }

    /// シールの見た目は、余白を落として、白い縁を付ける。
    @Test func cutsLikeASticker() throws {
        let disc = try Self.ball(40).cgImage().dieCut(), cut = try Raster(disc, width: disc.width, height: disc.height)
        #expect((90...95).contains(cut.width) && cut.width == cut.height && cut.isClear(1, 1), "\(cut.width) \(cut.height)")
        let edge = cut.colors[cut.width * (cut.height / 2) + 3]
        #expect(edge.x > 0.98 && edge.y > 0.98 && edge.z > 0.98 && edge.w > 0.98)
    }

    /// つまんだ点は指についてきて、まだはがれていないところは動かない。
    @Test(arguments: [12.0, 60, 150, 300]) func curlFollowsTheFinger(_ distance: Double) {
        let grab = SIMD2(100.0, -100.0), delta = simd_normalize(SIMD2(-0.6, 0.8)) * distance, curl = PeelCurl(grab: grab, pulledBy: delta)
        let tip = curl.point(grab).position, far = grab + curl.direction * (curl.contact + 5)
        #expect(simd_distance(SIMD2(tip.x, tip.y), grab + delta) < 0.5 && tip.z > 0)
        #expect(curl.point(far).position == SIMD3(far, 0))
        // 面が途切れず、伸びない。
        let line = (0...200).map { curl.point(grab + curl.direction * (Double($0) / 200 * curl.contact)).position }
        #expect(abs(zip(line, line.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) } - curl.contact) < 1)
    }

    /// シートと手帳が重ならず、手帳はパックの画面と同じ大きさ。指の下の場所を選び、端ではめくる。
    @Test(arguments: [CGSize(width: 393, height: 852), CGSize(width: 852, height: 393), CGSize(width: 1024, height: 1366), CGSize(width: 375, height: 667)], [1, 5, 12, 40])
    @MainActor func peelLayoutFits(_ size: CGSize, _ count: Int) throws {
        let isLow = size.height < 500, insets = EdgeInsets(top: isLow ? 0 : 74, leading: 0, bottom: 20, trailing: 0), layout = PeelLayout(size: size, insets: insets, home: 20, isLow: isLow, heading: 76, count: count, hasNote: count == 1), screen = CGRect(origin: .zero, size: size), album = layout.album
        #expect(album == AlbumLayout.fitting(size, insets: insets, home: 20, isLow: isLow, heading: 76, count: count, hasNote: count == 1))
        #expect(screen.contains(layout.paper) && screen.contains(album.frame.right) && layout.paper.maxY < album.frame.right.minY + layout.drop)
        #expect(album.frame.right.minY + layout.drop < size.height - 60, "スクロールする前から、手帳の上側が見える")
        #expect(layout.cells.count == count && layout.cells.allSatisfy { album.frame.leaf.contains($0) || album.isSpread && album.frame.leftLeaf.contains($0) })
        for index in 0..<count {
            let middle = CGPoint(x: layout.cells[index].midX, y: layout.cells[index].midY)
            #expect(layout.visible(at: index).contains(index) && layout.cell(at: middle, in: layout.visible(at: index)) == index && layout.turn(at: middle, from: index) == nil)
        }
        let edge = CGPoint(x: album.frame.right.maxX + 4, y: 200), next = layout.turn(at: edge, from: 0)
        #expect((next != nil) == !layout.visible(at: 0).contains(count - 1), "続きがあるときだけめくる")
        if let next { #expect(layout.visible(at: next).lowerBound == layout.visible(at: 0).upperBound && layout.turn(at: CGPoint(x: 0, y: 200), from: next) == 0) }
    }

    /// 手帳のページ割り。どのスタンプもちょうど1回ずつ出て、画面に収まる。横向きは見開きでページ数が偶数になる。
    @Test(arguments: [CGSize(width: 402, height: 640), CGSize(width: 728, height: 260), CGSize(width: 320, height: 420), CGSize(width: 1024, height: 1200), CGSize(width: 1366, height: 860)], [0, 1, 8, 40, 120])
    func albumPages(_ size: CGSize, _ count: Int) {
        for hasNote in [false, true] {
            let isSpread = size.width > size.height, frame = BinderFrame(axis: isSpread ? size.width / 2 : 26, top: 10, half: CGSize(width: isSpread ? size.width / 2 : size.width - 60, height: size.height)), layout = AlbumLayout(frame: frame, isSpread: isSpread, heading: 76), pages = layout.pages(count: count, hasNote: hasNote)
            #expect(pages.filter { $0.upperBound <= count }.flatMap { Array($0) } == Array(0..<count))
            #expect(!isSpread || pages.count.isMultiple(of: 2))
            #expect(frame.right.contains(frame.leaf) && frame.left.contains(frame.leftLeaf) && layout.columns >= 3 - (size.width < 360 ? 1 : 0), "紙は表紙からはみ出さない")
            let inner = frame.leaf.height - AlbumLayout.edge * 2, high = { (rows: Int, gap: CGFloat) in CGFloat(rows) * layout.cell + CGFloat(rows - 1) * gap }
            #expect(high(layout.rows, layout.rowGap) <= inner + 0.5 && high(layout.firstRows, layout.firstRowGap) + 76 <= inner + 0.5, "\(layout)")
            for index in 0..<count {
                let page = layout.page(of: index, in: pages)
                #expect(pages[page].contains(index) || layout.isSpread && pages[page + 1].contains(index))
            }
        }
    }

    /// 自作のテンプレートにも動きが残り、動きのないテンプレートに変えると止まる。
    @Test func templatesCarryMotion() throws {
        var source = document()
        source.setMotion(\.text, PartMotion(enters: true))
        let template = try JSONDecoder().decode(StickerTemplate.self, from: JSONEncoder().encode(StickerTemplate(name: "動く", from: source)))
        var target = document()
        template.style(&target)
        #expect(target.animation.text.enters && target.frames.count == 24)
        StickerTemplate(id: "x", name: "", category: .minimal, art: .flower, backdrop: .white).style(&target)
        #expect(!target.animation.movesParts && target.frames.count == 1)
    }

    /// 動くスタンプを書き出し、WhatsAppの条件に収まることを確かめる。
    @Test(arguments: [false, true]) func fitsWhatsApp(_ isTraced: Bool) async throws {
        let url = try StudioFixtures.write(SampleArt.cat.raster(), type: .png)
        var document = document()
        (document.frames[0].asset, document.frames[0].width, document.frames[0].height) = (url.lastPathComponent, 512, 512)
        document.setMotion(\.picture, PartMotion(sways: true, traced: isTraced ? Self.swipe() : []))
        document.setMotion(\.text, PartMotion(enters: true, leaves: true))
        let start = ContinuousClock.now, data = try await StickerRenderer().export(document, assets: url.deletingLastPathComponent()).data
        let file = try StudioFixtures.write(data), result = try WhatsAppExporter.convert(file, isAnimated: true, inset: 8)
        print("STUDIO parts: \(ContinuousClock.now - start), WhatsApp \(result.data.count / 1_024)KB")
        #expect(result.data.count <= 500 * 1_024)
    }
}

@MainActor @Suite struct VideoTests {
    /// 丸が左から右へ動く動画。
    static func movie(seconds: Double) async throws -> URL {
        let url = try ImagePicking.write(Raster(size: CGSize(width: 2, height: 2)) { _ in }, name: "x").deletingLastPathComponent().appending(path: "movie.mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 240])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 240])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        let count = Int(seconds * 24)
        for index in 0..<count {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try #require(adaptor.pixelBufferPool), &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            let context = try #require(CGContext(data: CVPixelBufferGetBaseAddress(pixels), width: 320, height: 240, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
            context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
            context.setFillColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1)
            context.fillEllipse(in: CGRect(x: 20 + 200 * Double(index) / Double(count), y: 80, width: 80, height: 80))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            adaptor.append(pixels, withPresentationTime: CMTime(value: Int64(index), timescale: 24))
        }
        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed, "\(String(describing: writer.error))")
        return url
    }

    @Test func picksAPartOfAVideo() async throws {
        let url = try await Self.movie(seconds: 4), clip = try await VideoClip(url)
        #expect(VideoClip.isVideo(url) && !VideoClip.isVideo(URL(filePath: "/a.jpg")) && abs(clip.duration - 4) < 0.1)
        #expect(await clip.thumbnails(8).count == 8)
        let files = try await clip.write(from: 1, length: 2)
        #expect(try files.count == 24 && Set(files.map { try StudioRepository.hash($0) }).count > 20)
        let stack = try TestStack(client: FakeLINEClient.still(count: 3)), studio = StudioRepository(library: stack.library), pack = try await studio.createPack(title: "自作", author: "作者")
        let start = ContinuousClock.now, made = try await studio.addAnimation(files, to: pack, delay: 1 / VideoClip.rate, tracksSubject: true)
        let located = try #require(try await stack.library.loadPacks().first { $0.id == pack.id }), sticker = try #require(located.pack.stickers.first), document = try await studio.load(made.id, in: located).document
        print("STUDIO video: \(ContinuousClock.now - start), uncut \(made.isUncut)")
        #expect(sticker.isAnimated && sticker.frameCount == 24 && abs(sticker.duration - 2) < 0.1)
        #expect(document.frames.allSatisfy { $0.background.isEnabled != made.isUncut })
        ImagePicking.discard([url] + files)
        #expect(!FileManager.default.fileExists(atPath: files[0].path))
    }

    @Test func staysInsideTheVideo() {
        #expect(VideoClip.times(from: 3.5, length: 2, duration: 4).allSatisfy { (2...3.99).contains($0) })
        #expect(VideoClip.times(from: 0, length: 3, duration: 0.5).count == 6)
        #expect(VideoClip.times(from: 0, length: 3, duration: 60).count == 36 && 36 <= StickerEditDocument.maxFrames)
    }

    @Test func refusesABrokenVideoAndStops() async throws {
        let broken = try StudioFixtures.write(Data("x".utf8), ext: "mov")
        await #expect(throws: VideoClipError.self) { try await VideoClip(broken) }
        let clip = try await VideoClip(Self.movie(seconds: 1)), task = Task { try await clip.write(from: 0, length: 1) }
        task.cancel()
        await #expect(throws: (any Error).self) { try await task.value }
    }

    private func box(_ x: Int, side: Int = 20) throws -> MaskImage { try MaskImage(width: 100, height: 50) { $0.setFillColor(gray: 1, alpha: 1); $0.fill(CGRect(x: x, y: 10, width: side, height: side)) } }

    /// 大きなものを選び、次のコマでは同じものを選び続ける。
    @Test func followsTheSameSubject() throws {
        let person = DetectedSubject(mask: try box(10, side: 30), kind: .person), small = DetectedSubject(mask: try box(80, side: 8), kind: .object)
        #expect(SubjectTracker.choose([small, person], after: nil) == person.mask)
        let moved = DetectedSubject(mask: try box(14, side: 30), kind: .person), other = DetectedSubject(mask: try box(60, side: 38), kind: .object)
        let far = try box(0, side: 10)
        #expect(SubjectTracker.choose([other, moved], after: person.mask) == moved.mask && SubjectTracker.choose([other], after: far) == nil)
    }

    /// 1コマだけの欠けは埋まり、続く動きは変わらない。
    @Test func removesFlicker() throws {
        let steady = try #require(SubjectTracker.steady([try box(10), try box(10, side: 12), try box(10), nil, try box(10)]))
        let expected = try box(10)
        #expect(steady.count == 5 && steady.allSatisfy { $0 == expected })
        let moving = try (0..<4).map { try box(10 + $0 * 2) }
        #expect(SubjectTracker.steady(moving) == moving && SubjectTracker.steady([nil, nil]) == nil)
    }
}

@MainActor @Suite struct ExpressionTests {
    @Test func usesTheFaceThatFitsThePose() async throws {
        let stack = try TestStack(client: FakeLINEClient.still(count: 3)), repository = FaceRepository(layout: stack.layout)
        let store = FaceStore(repository: repository, defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))
        await store.add([try StudioFixtures.write(SampleArt.cat.raster(), type: .png)])
        let face = try #require(store.selected), folder = repository.folder(face.id), before = store.look.key
        try await store.set(.smile, from: try StudioFixtures.write(SampleArt.rabbit.raster(), type: .png), for: face.id)
        let smiling = try #require(store.selected), smile = try #require(smiling.moods?["smile"])
        #expect(smiling.head(for: .yay) == smile && smiling.head(for: .angry) == face.head && smiling.head(for: nil) == face.head && smiling.head == face.head)
        #expect(store.look.key != before && FileManager.default.fileExists(atPath: store.thumbnail(smiling, mood: .smile).path))
        #expect(await repository.all() == [smiling])
        // 入れ替えると、前の写真は残さない。
        try await store.set(.smile, from: try StudioFixtures.write(SampleArt.cat.raster(), type: .png), for: face.id)
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: smile.frame.asset).path))
        try await store.remove(.smile, for: face.id)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)) == ["face.json", "mask.png", "thumbnail.png", face.head.frame.asset])
        // 以前の版で保存した顔も読める。
        var old = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(face)) as? [String: Any])
        old["moods"] = nil
        #expect(try JSONDecoder().decode(StickerFace.self, from: JSONSerialization.data(withJSONObject: old)).head == face.head)
    }

    @Test func everyMoodIsUsedByAPose() { #expect(Set(StickerPose.allCases.flatMap(\.moods)) == Set(FaceMood.allCases)) }
}

@Suite struct HandwritingTests {
    private let canvas = CGSize(width: 512, height: 512)
    private func stroke(_ points: [CGPoint], width: Double = 0.03) -> DrawingStroke { DrawingStroke(color: .black, width: width, points: points) }

    @Test func removesWobbleButKeepsCorners() {
        let wobbly = (0...60).map { CGPoint(x: 0.2 + Double($0) * 0.01, y: 0.5 + ($0 % 2 == 0 ? 0.006 : -0.006)) }
        let smooth = Handwriting.smooth(wobbly), middle = smooth.dropFirst(6).dropLast(6)
        #expect(middle.allSatisfy { abs($0.y - 0.5) < 0.003 } && smooth.first == wobbly.first && smooth.last == wobbly.last)
        let corner = (0...30).map { CGPoint(x: 0.2 + Double($0) * 0.01, y: 0.3) } + (1...30).map { CGPoint(x: 0.5, y: 0.3 + Double($0) * 0.01) }
        #expect(Handwriting.smooth(corner).contains { hypot($0.x - 0.5, $0.y - 0.3) < 0.012 })
        #expect(Handwriting.smooth([CGPoint(x: 0.5, y: 0.5)]) == [CGPoint(x: 0.5, y: 0.5)])
    }

    /// 傾いた行をまっすぐにし、太さをそろえる。縦に長い文字は回さない。
    @Test func levelsALine() {
        let strokes = (0..<5).map { index in let x = 0.15 + Double(index) * 0.17; return stroke((0...20).map { CGPoint(x: x, y: 0.4 + x * 0.2 + Double($0) * 0.006) }, width: index == 0 ? 0.05 : 0.03) }
        let tidy = Handwriting.tidy(strokes, canvas: canvas), tops = tidy.map { $0.points.map(\.y).min() ?? 0 }
        #expect((tops.max() ?? 0) - (tops.min() ?? 0) < 0.03 && Set(tidy.map(\.width)) == [0.03])
        let tall = [stroke([CGPoint(x: 0.4, y: 0.1), CGPoint(x: 0.5, y: 0.9)])], same = Handwriting.tidy(tall, canvas: canvas)
        #expect(abs((same[0].points.first?.x ?? 0) - 0.4) < 0.001 && Handwriting.tidy([], canvas: canvas).isEmpty)
    }

    /// 手描きにも、文字と同じ色、縁、立体が付く。外すと元に戻る。
    @Test func drawingsTakeTextStyles() async throws {
        let url = try StudioFixtures.write(Raster(size: CGSize(width: 64, height: 64)) { _ in }, type: .png), renderer = StickerRenderer(), assets = url.deletingLastPathComponent()
        var document = StickerEditDocument(frames: [EditFrame(asset: url.lastPathComponent, width: 64, height: 64, contentHash: "h")])
        document.layers.append(StickerLayer(content: .drawing([stroke([CGPoint(x: 0.3, y: 0.5), CGPoint(x: 0.7, y: 0.5)], width: 0.1)])))
        let plain = try await renderer.render(document, frame: 0, assets: assets)
        var seen = Set<Data>([plain.pixels])
        for preset in TextPreset.all {
            preset.apply(to: &document.layers[1])
            #expect(preset.matches(document.layers[1]) && document.layers[1].strokes?.count == 1)
            let raster = try await renderer.render(document, frame: 0, assets: assets)
            #expect(raster.hasVisiblePixels)
            seen.insert(raster.pixels)
            #expect(try preset.sample(of: document.layers[1]).width == 300)
        }
        #expect(seen.count > TextPreset.all.count / 2)
    }
}

@Suite struct ArrangementTests {
    @Test func anglesSnap() {
        #expect(Arrangement.snappedAngle(3) == 0 && Arrangement.snappedAngle(-86) == -90 && Arrangement.snappedAngle(181) == 180 && Arrangement.snappedAngle(41) == 45)
        #expect(Arrangement.snappedAngle(14) == 15 && Arrangement.snappedAngle(-31) == -30 && Arrangement.snappedAngle(22) == nil && Arrangement.snappedAngle(8) == nil)
    }

}

@Suite struct WordSuggestionTests {
    @Test func offersOnlyReadyWords() async throws {
        #expect(WordSuggester.words.count > 150 && Set(WordSuggester.words).count == WordSuggester.words.count && WordSuggester.words.allSatisfy { !$0.contains("\n") && !$0.isEmpty })
        guard WordSuggester.isAvailable else { print("STUDIO words: この端末では使えない"); return }
        let start = ContinuousClock.now, words = await WordSuggester.suggest(for: try SampleArt.cat.raster().cgImage())
        print("STUDIO words: \(ContinuousClock.now - start) \(words)")
        #expect(!words.isEmpty && words.allSatisfy(WordSuggester.words.contains) && Set(words).count == words.count)
    }
}
