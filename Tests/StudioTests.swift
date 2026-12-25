import CoreGraphics
import Foundation
import ImageIO
import Observation
import Testing
import UniformTypeIdentifiers
@testable import UniversalStickerManager

/// Sticker Studioの描画と保存のテスト。
enum StudioFixtures {
    /// 左上が赤、右上が緑、左下が青、右下が白の不透明な画像。向きの確認に使う。
    static func quadrants(_ width: Int = 200, _ height: Int = 100) throws -> Raster {
        try Raster(size: CGSize(width: width, height: height)) { context in
            let (w, h) = (CGFloat(width) / 2, CGFloat(height) / 2)
            for (x, y, color) in [(0, 0, [1, 0, 0]), (1, 0, [0, 1, 0]), (0, 1, [0, 0, 1]), (1, 1, [1, 1, 1])] as [(CGFloat, CGFloat, [CGFloat])] {
                context.setFillColor(CGColor(srgbRed: color[0], green: color[1], blue: color[2], alpha: 1))
                context.fill(CGRect(x: x * w, y: y * h, width: w, height: h))
            }
        }
    }

    /// 白い背景に赤い円。
    static func disc(_ side: Int = 200, radius: CGFloat = 50) throws -> Raster {
        try Raster(size: CGSize(width: side, height: side)) { context in
            context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            context.setFillColor(CGColor(srgbRed: 0.9, green: 0.1, blue: 0.1, alpha: 1))
            let c = CGFloat(side) / 2
            context.fillEllipse(in: CGRect(x: c - radius, y: c - radius, width: radius * 2, height: radius * 2))
        }
    }

    /// 画素の値の差の平均。0で同じ、1で正反対。
    static func difference(_ a: Raster, _ b: Raster) -> Double {
        a.pixels.count == b.pixels.count ? zip(a.pixels, b.pixels).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(a.pixels.count) / 255 : 1
    }

    static func write(_ raster: Raster, type: UTType, orientation: Int = 1, name: String = UUID().uuidString) throws -> URL {
        let url = try Fixtures.temporaryDirectory().appending(path: "\(name).\(type.preferredFilenameExtension!)")
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try raster.cgImage(), [kCGImagePropertyOrientation: orientation, kCGImageDestinationLossyCompressionQuality: 1] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }

    static func write(_ data: Data, ext: String = "png") throws -> URL {
        let url = try Fixtures.temporaryDirectory().appending(path: "\(UUID().uuidString).\(ext)")
        try data.write(to: url)
        return url
    }

    static func gif(frames: Int, delay: Double) throws -> URL {
        let url = try Fixtures.temporaryDirectory().appending(path: "a.gif")
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames, nil))
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for index in 0..<frames {
            CGImageDestinationAddImage(destination, try Fixtures.raster(120, 120, phase: index).cgImage(),
                                       [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
        }
        #expect(CGImageDestinationFinalize(destination))
        return url
    }
}

extension Raster {
    /// 左上原点の画素（RGBA）。
    func pixel(_ x: Int, _ y: Int) -> [Int] { (0..<4).map { Int(pixels[(y * width + x) * 4 + $0]) } }
    func isClear(_ x: Int, _ y: Int) -> Bool { pixel(x, y)[3] < 8 }
}

@Suite struct StudioRenderTests {
    private func document(_ raster: Raster, canvas: (Int, Int) = (200, 100)) throws -> (StickerEditDocument, URL) {
        let url = try StudioFixtures.write(raster, type: .png)
        var document = StickerEditDocument(frames: [EditFrame(asset: url.lastPathComponent, width: raster.width, height: raster.height, contentHash: "")])
        (document.canvas.width, document.canvas.height) = canvas
        return (document, url.deletingLastPathComponent())
    }

    private func render(_ document: StickerEditDocument, _ assets: URL, _ stage: StickerRenderer.Stage = .final) async throws -> Raster {
        try await StickerRenderer().render(document, frame: 0, assets: assets, stage: stage)
    }

    private func isColor(_ pixel: [Int], _ r: Int, _ g: Int, _ b: Int) -> Bool {
        abs(pixel[0] - r) < 12 && abs(pixel[1] - g) < 12 && abs(pixel[2] - b) < 12 && pixel[3] > 243
    }

    @Test func identityKeepsPixels() async throws {
        let raster = try StudioFixtures.quadrants(), (document, assets) = try document(raster)
        let result = try await render(document, assets)
        #expect(isColor(result.pixel(20, 20), 255, 0, 0) && isColor(result.pixel(180, 20), 0, 255, 0))
        #expect(isColor(result.pixel(20, 80), 0, 0, 255) && isColor(result.pixel(180, 80), 255, 255, 255))
    }

    @Test func cropRotateAndFlip() async throws {
        var (document, assets) = try document(StudioFixtures.quadrants())
        document.frames[0].crop.rect = CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5) // 緑だけ
        document.canvas.width = 200
        #expect(try await isColor(render(document, assets).pixel(100, 50), 0, 255, 0))

        document.frames[0].crop = CropParameters()
        document.frames[0].crop.rotateClockwise() // 左下の青が左上に来る
        (document.canvas.width, document.canvas.height) = (100, 200)
        var result = try await render(document, assets)
        #expect(isColor(result.pixel(10, 20), 0, 0, 255) && isColor(result.pixel(90, 20), 255, 0, 0))

        document.frames[0].crop.flipHorizontally() // 見えている向きのまま左右が入れ替わる
        result = try await render(document, assets)
        #expect(isColor(result.pixel(10, 20), 255, 0, 0) && isColor(result.pixel(90, 20), 0, 0, 255))

        document.frames[0].crop.rotateClockwise()
        (document.canvas.width, document.canvas.height) = (200, 100)
        result = try await render(document, assets)
        #expect(isColor(result.pixel(190, 10), 255, 0, 0)) // 左上の赤が、右回りで右上へ
    }

    /// 回転や反転の後も、切り取った範囲が同じ絵を指し続ける。
    @Test func cropRectFollowsRotation() async throws {
        var (document, assets) = try document(StudioFixtures.quadrants())
        document.frames[0].crop.rect = CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        for step in 0..<4 {
            #expect(try await isColor(render(document, assets).pixel(100, 50), 255, 0, 0), "\(step)")
            document.frames[0].crop.rotateClockwise()
        }
        document.frames[0].crop.flipHorizontally()
        document.frames[0].crop.flipVertically()
        #expect(try await isColor(render(document, assets).pixel(100, 50), 255, 0, 0))
    }

    @Test func canvasPlacementAndMargin() async throws {
        var (document, assets) = try document(StudioFixtures.quadrants(200, 200), canvas: (200, 200))
        document.canvas.margin = 0.1
        var result = try await render(document, assets)
        #expect(result.isClear(10, 100) && result.isClear(100, 190) && !result.isClear(25, 25))
        document.canvas.margin = 0
        document.canvas.scale = 0.5
        document.canvas.offset = CGPoint(x: 0.25, y: -0.25)
        result = try await render(document, assets)
        #expect(result.isClear(50, 50) && isColor(result.pixel(110, 10), 255, 0, 0) && isColor(result.pixel(190, 90), 255, 255, 255))
    }

    @Test func eraserAndRestore() async throws {
        var (document, assets) = try document(StudioFixtures.quadrants())
        document.frames[0].eraserStrokes = [EraserStroke(mode: .erase, width: 0.2, points: [CGPoint(x: 0.1, y: 0.5), CGPoint(x: 0.9, y: 0.5)])]
        #expect(try await render(document, assets).isClear(100, 50))
        #expect(try await !render(document, assets).isClear(100, 10))
        document.frames[0].eraserStrokes.append(EraserStroke(mode: .restore, width: 0.1, points: [CGPoint(x: 0.5, y: 0.5)]))
        let result = try await render(document, assets)
        #expect(!result.isClear(100, 50) && result.isClear(40, 50))
        #expect(try await !render(document, assets, .original).isClear(40, 50))
    }

    /// 消した線を同じ太さでなぞって戻すと、縁に半透明の線が残らない。
    @Test func restoringSameStrokeLeavesNoSeam() async throws {
        var (document, assets) = try document(StudioFixtures.quadrants(400, 200))
        let points = [CGPoint(x: 0.11, y: 0.33), CGPoint(x: 0.52, y: 0.71), CGPoint(x: 0.87, y: 0.42)]
        document.frames[0].eraserStrokes = [EraserStroke(mode: .erase, width: 0.1, points: points), EraserStroke(mode: .restore, width: 0.1, points: points)]
        let result = try await render(document, assets)
        let lowest = (5..<95).flatMap { y in (5..<195).map { x in result.pixel(x, y)[3] } }.min()
        #expect(lowest == 255)
    }

    /// 画面で触れた位置が、切り取り・回転・配置をした後でも、元画像の正しい場所に対応する。
    @Test func canvasPointsMapBackToSource() async throws {
        var (document, assets) = try document(StudioFixtures.quadrants(400, 400), canvas: (300, 300))
        document.frames[0].crop.rect = CGRect(x: 0.1, y: 0.2, width: 0.6, height: 0.5)
        document.frames[0].crop.angle = 12
        document.frames[0].crop.rotateClockwise()
        document.frames[0].crop.flipVertically()
        document.canvas.rotation = 25
        document.canvas.scale = 0.8
        document.canvas.offset = CGPoint(x: 0.05, y: -0.08)
        let geometry = StickerGeometry(document, frame: document.frames[0])
        document.frames[0].eraserStrokes = [EraserStroke(mode: .erase, width: 0.05, points: [geometry.sourcePoint(fromCanvas: CGPoint(x: 150, y: 130))])]
        let result = try await render(document, assets)
        #expect(result.isClear(150, 130) && !result.isClear(150, 150))
    }

    @Test func backgroundColorRemovalAndOutline() async throws {
        let raster = try StudioFixtures.disc()
        var (document, assets) = try document(raster, canvas: (200, 200))
        let mask = try ManualMask.removingBackgroundColor(raster.cgImage(), tolerance: 0.1)
        #expect(abs(mask.coverage - .pi * 2_500 / 40_000) < 0.01)
        try mask.png().write(to: assets.appending(path: "m.png"))
        document.frames[0].background = .init(isEnabled: true, method: .color, masks: [.init(file: "m.png")])
        var result = try await render(document, assets)
        #expect(result.isClear(10, 10) && result.isClear(100, 40) && !result.isClear(100, 100))

        // 縁取りは透明な部分だけに付き、中心からの距離がどの向きでも同じになる。
        document.outline = OutlineSettings(isEnabled: true, color: .init(red: 0, green: 0, blue: 1), width: 0.05)
        document.canvas.margin = 0
        result = try await render(document, assets)
        #expect(isColor(result.pixel(100, 100), 230, 26, 26))
        let radius = 50.0 * 0.9 + 5 // 縁の分だけ内側に縮む
        for angle in stride(from: 0.0, to: 360, by: 45) {
            let (x, y) = (cos(angle * .pi / 180), sin(angle * .pi / 180))
            #expect(isColor(result.pixel(Int(100 + x * (radius)), Int(100 + y * (radius))), 0, 0, 255), "\(angle)")
            #expect(result.isClear(Int(100 + x * (radius + 14)), Int(100 + y * (radius + 14))), "\(angle)")
        }
    }

    @Test func maskExpansionAndLasso() async throws {
        let raster = try StudioFixtures.quadrants(200, 200)
        var (document, assets) = try document(raster, canvas: (200, 200))
        let square = [CGPoint(x: 0.25, y: 0.25), CGPoint(x: 0.75, y: 0.25), CGPoint(x: 0.75, y: 0.75), CGPoint(x: 0.25, y: 0.75)]
        try ManualMask.lasso(square, size: CGSize(width: 200, height: 200)).png().write(to: assets.appending(path: "m.png"))
        document.frames[0].background = .init(isEnabled: true, method: .lasso, masks: [.init(file: "m.png")])
        #expect(try await render(document, assets).isClear(43, 100))
        document.frames[0].background.expansion = 0.05
        #expect(try await !render(document, assets).isClear(43, 100))
        document.frames[0].background.expansion = -0.05
        #expect(try await render(document, assets).isClear(55, 100))
        document.frames[0].background.masks[0].isSelected = false // 何も選ばなければ全体を残す
        #expect(try await !render(document, assets).isClear(5, 5))
    }

    @Test func shadowFallsInTheChosenDirection() async throws {
        var (document, assets) = try document(StudioFixtures.quadrants(200, 200), canvas: (200, 200))
        document.canvas.scale = 0.3
        document.shadow = ShadowSettings(isEnabled: true, opacity: 1, blur: 0.005, distance: 0.1, angle: 90)
        let result = try await render(document, assets)
        #expect(!result.isClear(100, 145) && result.isClear(100, 55) && result.isClear(145, 100))
    }

    @Test func adjustmentsChangeColorsButNotTransparency() async throws {
        let raster = try Fixtures.raster(200, 200)
        var (document, assets) = try document(raster, canvas: (200, 200))
        let before = try await render(document, assets), center = before.pixel(60, 130)
        func after(_ change: (inout StickerEditDocument) -> Void) async throws -> Raster {
            var copy = document
            change(&copy)
            return try await render(copy, assets)
        }
        for (name, change) in [
            ("明るさ", { $0.adjustments.brightness = 0.5 }), ("暗く", { $0.adjustments.brightness = -0.5 }), ("コントラスト", { $0.adjustments.contrast = 0.6 }),
            ("彩度", { $0.adjustments.saturation = -1 }), ("露出", { $0.adjustments.exposure = -0.7 }), ("色温度", { $0.adjustments.temperature = -0.8 }),
            ("色合い", { $0.adjustments.tint = 0.8 }),
            ("モノクロ", { $0.filter.kind = .mono }), ("セピア", { $0.filter.kind = .sepia }), ("ビビッド", { $0.filter.kind = .vivid }),
            ("ソフト", { $0.filter.kind = .soft }), ("高コントラスト", { $0.filter.kind = .highContrast }), ("カスタム", { $0.filter.kind = .custom }),
        ] as [(String, (inout StickerEditDocument) -> Void)] {
            let result = try await after(change)
            #expect(result.pixel(60, 130) != center, "\(name)")
            #expect(result.pixel(195, 5) == [0, 0, 0, 0], "\(name)")
            #expect(stride(from: 3, to: result.pixels.count, by: 4).allSatisfy { abs(Int(result.pixels[$0]) - Int(before.pixels[$0])) <= 2 }, "\(name)")
        }
        let gray = try await after { $0.filter.kind = .mono }.pixel(60, 130)
        #expect(abs(gray[0] - gray[1]) < 4 && abs(gray[1] - gray[2]) < 4)
        document.adjustments.temperature = 0.8
        let warm = try await render(document, assets).pixel(60, 130)
        document.adjustments.temperature = -0.8
        let cool = try await render(document, assets).pixel(60, 130)
        #expect(warm[0] - warm[2] > cool[0] - cool[2])
        document.adjustments = .init(opacity: 0.5)
        let half = try await render(document, assets).pixel(60, 130)[3]
        #expect(abs(half - 128) < 4)
        document.adjustments = .init(blur: 0.5)
        #expect(try await render(document, assets) != before)
        document.adjustments = .init(sharpness: 0.8)
        #expect(try await render(document, assets).isClear(195, 5))
    }

    private func setText(_ document: inout StickerEditDocument, _ body: (inout TextStyle) -> Void) {
        guard var text = document.layers[1].text else { return }
        body(&text)
        document.layers[1].content = .text(text)
    }

    @Test(arguments: ["こんにちは", "Hello", "🎉", "ありがとう🎉\nThanks"])
    func drawsText(_ text: String) async throws {
        var (document, assets) = try document(Raster(size: CGSize(width: 300, height: 300)) { _ in }, canvas: (300, 300))
        var layer = StickerLayer.text(TextStyle(text: text, size: 0.12), at: CGPoint(x: 0.5, y: 0.5))
        layer.outline.isEnabled = false
        document.layers = [.subject, layer]
        let area = { (raster: Raster) in stride(from: 3, to: raster.pixels.count, by: 4).count { raster.pixels[$0] > 128 } }
        let plain = area(try await render(document, assets))
        #expect(plain > 100)
        document.layers[1].outline = OutlineSettings(isEnabled: true, width: 0.02)
        let outlined = area(try await render(document, assets))
        #expect(outlined > plain * 5 / 4) // 絵文字にも縁が付く
        setText(&document) { $0.background = .black }
        #expect(try await area(render(document, assets)) > outlined)
        setText(&document) { $0.isItalic = true }
        document.layers[1].rotation = 30
        #expect(try await area(render(document, assets)) > outlined)
        document.layers[1].frameID = UUID() // ほかのコマ用の文字は出ない
        #expect(try await area(render(document, assets)) == 0)
    }

    @Test func emptyResultIsRejected() async throws {
        let (document, assets) = try document(Raster(size: CGSize(width: 50, height: 50)) { _ in })
        await #expect(throws: StickerRenderError.self) { try await StickerRenderer().export(document, assets: assets) }
    }

    /// 4,800万画素の写真でも、必要な大きさだけを展開する。
    @Test func largePhotoIsDownsampled() async throws {
        let small = try StudioFixtures.quadrants(400, 300)
        let large = try StudioFixtures.write(Raster(small.cgImage(), width: 8_000, height: 6_000), type: .jpeg)
        let info = try AssetLoader.inspect(large)
        #expect(info.width == 8_000 && info.height == 6_000)
        var document = StickerEditDocument(frames: [EditFrame(asset: large.lastPathComponent, width: 8_000, height: 6_000, contentHash: "")])
        let start = ContinuousClock.now
        let image = try await StickerRenderer().sourceImage(document.frames[0], assets: large.deletingLastPathComponent())
        #expect(max(image.width, image.height) == 1_024)
        document.frames[0].crop.rect = CGRect(x: 0, y: 0, width: 0.2, height: 0.2)
        #expect(try await isColor(render(document, large.deletingLastPathComponent()).pixel(256, 256), 255, 0, 0))
        print("STUDIO large", ContinuousClock.now - start)
    }
}

@MainActor @Suite struct StudioRepositoryTests {
    private func setUp() async throws -> (TestStack, StudioRepository, LocatedPack) {
        let stack = try TestStack(client: FakeLINEClient.still(count: 3))
        let studio = StudioRepository(library: stack.library)
        return (stack, studio, try await studio.createPack(title: "自作", author: "作者"))
    }

    private func current(_ stack: TestStack, _ id: UUID) async throws -> LocatedPack {
        try #require(try await stack.library.loadPacks().first { $0.id == id })
    }

    @Test(arguments: [UTType.png, .jpeg, .heic, .tiff])
    func importsStillFormats(_ type: UTType) async throws {
        let (stack, studio, pack) = try await setUp()
        // 向きの情報（90度回転）も反映される。
        let url = try StudioFixtures.write(StudioFixtures.quadrants(), type: type, orientation: 6)
        let result = try await studio.addImages([url], to: pack)
        #expect(result.added == 1 && result.failures.isEmpty, "\(result.failures)")
        let located = try await current(stack, pack.id), sticker = try #require(located.pack.stickers.first)
        #expect(sticker.originalFormat == .png && !sticker.isAnimated && sticker.width == 512)
        let frame = try await studio.load(sticker.id, in: located).document.frames[0]
        #expect(frame.width == 100 && frame.height == 200)
        // 元画像は無加工で残る。
        #expect(try Data(contentsOf: StudioFiles(pack: located.directory, stickerID: sticker.id).assets.appending(path: frame.asset)) == Data(contentsOf: url))
    }

    @Test func importsManyDetectsDuplicatesAndReportsFailures() async throws {
        let (stack, studio, pack) = try await setUp()
        let urls = try (0..<4).map { try StudioFixtures.write(Fixtures.raster(200, 200, phase: $0), type: .png) }
        let broken = try StudioFixtures.write(Data("broken".utf8))
        let result = try await studio.addImages(urls + [urls[1], broken], to: pack)
        #expect(result.added == 4 && result.duplicates == [urls[1]] && result.failures.count == 1)
        let located = try await current(stack, pack.id)
        #expect(located.pack.stickers.count == 4 && located.pack.thumbnailFile == located.pack.stickers[0].thumbnailFile)
        #expect(try await studio.addImages([urls[0]], to: located, allowsDuplicates: true).added == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: pack.directory.appending(path: "studio").path).count == 5)
    }

    /// テンプレートで追加しても元画像は残り、切り抜けなかった数を正直に返す。
    @Test func importsWithTemplate() async throws {
        let (stack, studio, pack) = try await setUp()
        let template = try #require(StickerTemplate.find("thanks"))
        let url = try StudioFixtures.write(StudioFixtures.disc(), type: .png)
        let plain = try await studio.addImages([url], to: pack, template: template)
        #expect(plain.added == 1 && plain.uncut == 0)
        let saved = try await current(stack, pack.id), files = StudioFiles(pack: saved.directory, stickerID: plain.addedIDs[0])
        let document = try await studio.load(plain.addedIDs[0], in: saved).document
        #expect(document.layers.compactMap(\.text?.text) == ["ありがとう"] && document.outline.isEnabled)
        #expect(document.frames[0].background.masks.isEmpty)
        #expect(try Data(contentsOf: files.assets.appending(path: document.frames[0].asset)) == Data(contentsOf: url))

        let other = try StudioFixtures.write(StudioFixtures.quadrants(), type: .png)
        let cut = try await studio.addImages([other], to: saved, template: template, cutsOut: true)
        let after = try await studio.load(cut.addedIDs[0], in: try await current(stack, pack.id)).document
        #expect(cut.added == 1)
        #expect((cut.uncut == 1) == after.frames[0].background.masks.isEmpty)
        let recent = StudioRepository.projects(in: [try await current(stack, pack.id)])
        #expect(recent.first?.sticker.id == cut.addedIDs[0] && recent.first?.isDraft == false)
    }

    /// 背景のない写真から顔を登録する。シミュレーターでも同じ結果になる。
    private func register(_ stack: TestStack) async throws -> (FaceRepository, StickerFace) {
        let faces = FaceRepository(layout: stack.layout), url = try StudioFixtures.write(SampleArt.cat.raster(), type: .png)
        let added = try await faces.add(url)
        #expect(added.count == 1)
        return (faces, try #require(added.first))
    }

    /// 登録した顔がどのポーズにも乗り、1つずつ作れる。写真とマスクも残り、あとから直せる。
    @Test func makesEachPoseOneByOne() async throws {
        let (stack, studio, pack) = try await setUp(), (faces, face) = try await register(stack), set = StickerSet.all[0].stickers
        for (index, template) in set.enumerated() {
            let request = NewPackRequest(template: template, isFinished: true, look: PoseLook(face: face, folder: faces.folder(face.id), clothes: .pink))
            #expect(request.jobs.count == 1 && !request.isEmpty)
            let made = try await studio.add(request.jobs, to: pack, allowsDuplicates: true, isSample: true), located = try await current(stack, pack.id)
            #expect(made.added == 1 && made.failures.isEmpty && made.uncut == 0 && located.pack.stickers.count == index + 1, "\(made.failures)")
            let id = made.addedIDs[0], document = try await studio.load(id, in: located).document, assets = StudioFiles(pack: located.directory, stickerID: id).assets
            #expect(document.layers.compactMap(\.text?.text) == template.texts && document.sample == nil)
            #expect(document.poseLayers.allSatisfy { $0.palette?.clothes == .pink } && document.poseLayers.first?.art == template.pose?.back)
            #expect(document.referencedFiles.count == 2 && document.referencedFiles.allSatisfy { FileManager.default.fileExists(atPath: assets.appending(path: $0).path) })
        }
    }

    /// 顔は次に開いたときも残り、消してもスタンプには影響しない。
    @Test func facesAreKeptAndRemoved() async throws {
        let (stack, studio, pack) = try await setUp(), (faces, face) = try await register(stack), again = FaceRepository(layout: stack.layout)
        #expect(await again.all() == [face] && FileManager.default.fileExists(atPath: again.thumbnail(face.id).path))
        let template = try #require(StickerTemplate.find("chara-daily-hi"))
        let id = try await studio.add([StudioJob(source: .head(face.head, folder: faces.folder(face.id)), template: template)], to: pack).addedIDs[0]
        try await again.remove(face.id)
        #expect(await again.all().isEmpty)
        let located = try await current(stack, pack.id)
        #expect(try await !studio.preview(nil, stickerID: id, in: located).isOpaque)
    }

    /// ポーズの写真を入れ替えても、体と言葉は残り、あごの位置は動かない。
    @Test func swappingTheFaceKeepsThePose() async throws {
        let (stack, studio, pack) = try await setUp(), (faces, face) = try await register(stack), template = try #require(StickerTemplate.find("chara-daily-think"))
        let id = try await studio.add([StudioJob(source: .head(face.head, folder: faces.folder(face.id)), template: template)], to: pack).addedIDs[0]
        let located = try await current(stack, pack.id), before = try await studio.load(id, in: located).document
        let swap = try await studio.swapImage(in: before, frame: 0, layer: nil, with: try StudioFixtures.write(SampleArt.rabbit.raster(), type: .png), stickerID: id, pack: located)
        #expect(swap.failure == nil && swap.document.layers.map(\.id) == before.layers.map(\.id) && swap.document.frames[0].asset != before.frames[0].asset)
        func chin(_ document: StickerEditDocument) -> CGPoint { StickerGeometry(document, frame: document.frames[0]).outlineOnCanvas[2...3].reduce(.zero) { CGPoint(x: $0.x + $1.x / 2, y: $0.y + $1.y / 2) } }
        #expect(hypot(chin(before).x - chin(swap.document).x, chin(before).y - chin(swap.document).y) < 1)
    }

    /// 途中でやめると、そこで止まる。
    @Test func creationCanBeCancelled() async throws {
        let (stack, studio, pack) = try await setUp(), (faces, face) = try await register(stack)
        let jobs = NewPackRequest(template: StickerSet.all[1].stickers[0], isFinished: true, look: PoseLook(face: face, folder: faces.folder(face.id))).jobs
        let task = Task { try await studio.add(jobs, to: pack, allowsDuplicates: true, isSample: true) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    /// 名前の変更は、保存済みのレシピと編集途中のレシピの両方に反映し、編集内容は変えない。
    @Test func renamesStickersAndListsDrafts() async throws {
        let (stack, studio, pack) = try await setUp()
        let id = try await studio.addImages([try StudioFixtures.write(StudioFixtures.quadrants(), type: .png)], to: pack).addedIDs[0]
        var draft = try await studio.load(id, in: try await current(stack, pack.id)).document
        draft.adjustments.brightness = 0.4
        try await studio.saveDraft(draft, stickerID: id, in: pack)
        let renamed = try await studio.rename(id, to: "あいさつ", in: try await current(stack, pack.id))
        #expect(renamed.pack.stickers.first?.metadata["name"] == "あいさつ")
        let loaded = try await studio.load(id, in: renamed)
        #expect(loaded.isDraft && loaded.document.name == "あいさつ" && loaded.document.adjustments.brightness == 0.4)
        #expect(await studio.savedDocument(id, in: renamed)?.name == "あいさつ")
        let project = try #require(StudioRepository.projects(in: [renamed]).first)
        #expect(project.isDraft && project.name == "あいさつ")
        let cleared = try await studio.rename(id, to: "", in: renamed)
        #expect(StudioRepository.projects(in: [cleared]).first?.name == cleared.pack.title)
    }

    @Test func importsGIFAndAPNGAsEditableFrames() async throws {
        let (stack, studio, pack) = try await setUp()
        let gif = try StudioFixtures.gif(frames: 5, delay: 0.12)
        let apng = try StudioFixtures.write(Fixtures.apng(frames: 6, delay: 0.1, loops: 3))
        #expect(try await studio.addImages([gif, apng], to: pack).added == 2)
        let stickers = try await current(stack, pack.id).pack.stickers
        #expect(stickers.map(\.frameCount) == [5, 6] && stickers.allSatisfy { $0.originalFormat == .apng })
        #expect(abs(stickers[0].duration - 0.6) < 0.01 && abs(stickers[1].duration - 0.6) < 0.01)
        #expect(stickers[1].metadata["loopCount"] == "3")
    }

    @Test func animationFramesSpeedLoopAndTransparency() async throws {
        let (stack, studio, pack) = try await setUp()
        let urls = try (0..<3).map { try StudioFixtures.write(Fixtures.raster(200, 200, phase: $0 * 4), type: .png) }
        await #expect(throws: StudioError.self) { try await studio.addAnimation([urls[0]], to: pack) }
        let id = try await studio.addAnimation(urls, to: pack).id
        var located = try await current(stack, pack.id)
        var document = try await studio.load(id, in: located).document
        document.frames.swapAt(0, 2)
        document.frames.append(document.frames[0])
        document.frames[3].id = UUID()
        document.frames[0].delay = 0.4
        document.animation = .init(speed: 2, loopCount: 5)
        located = try await studio.save(document, stickerID: id, in: located)
        let sticker = located.pack.stickers[0], info = try ImageInspector.inspect(located.originalURL(sticker))
        #expect(info.frameCount == 4 && info.loopCount == 5)
        #expect(zip(info.frameDelays, [0.2, 0.1, 0.1, 0.1]).allSatisfy { abs($0 - $1) < 0.005 }, "\(info.frameDelays)")
        let frames = try FrameDecoder.frames(of: located.originalURL(sticker), info: info, width: 512, height: 512)
        #expect(frames.allSatisfy { $0.raster.isClear(2, 2) && $0.raster.hasVisiblePixels })
        // 並べ替えが反映され、先頭と末尾が同じ絵になる。
        #expect(frames[0].raster == frames[3].raster && frames[0].raster != frames[1].raster)
    }

    @Test func draftSurvivesRelaunchAndCanBeDiscarded() async throws {
        let (stack, studio, pack) = try await setUp()
        _ = try await studio.addImages([StudioFixtures.write(StudioFixtures.disc(), type: .png)], to: pack)
        let located = try await current(stack, pack.id), id = located.pack.stickers[0].id
        var document = try await studio.load(id, in: located).document
        document.name = "あいさつ"
        document.layers.append(.text())
        try await studio.saveDraft(document, stickerID: id, in: located)

        let relaunched = StudioRepository(library: FileStickerLibrary(layout: stack.layout) { _ in [] })
        #expect(relaunched.draftIDs(in: located) == [id])
        let (draft, isDraft) = try await relaunched.load(id, in: located)
        #expect(isDraft && draft.hasSameContent(as: document))
        try await relaunched.discardDraft(id, in: located)
        #expect(try await relaunched.load(id, in: located).document.layers == [.subject])

        let saved = try await studio.save(document, stickerID: id, in: located)
        #expect(saved.pack.stickers[0].metadata["name"] == "あいさつ" && studio.draftIDs(in: saved).isEmpty)
        #expect(saved.pack.stickers[0].originalFile != located.pack.stickers[0].originalFile)
        #expect(try FileManager.default.contentsOfDirectory(atPath: saved.directory.appending(path: "originals").path).count == 1)
    }

    @Test func packEditing() async throws {
        let (stack, studio, pack) = try await setUp()
        _ = try await studio.addImages((0..<4).map { try StudioFixtures.write(Fixtures.raster(200, 200, phase: $0), type: .png) }, to: pack)
        var located = try await current(stack, pack.id)
        let ids = located.pack.stickers.map(\.id)
        located = try await studio.reorder(pack.id, stickerIDs: ids.reversed())
        #expect(located.pack.stickers.map(\.id) == ids.reversed())
        located = try await studio.setIcon(located, stickerID: ids[1])
        #expect(located.pack.thumbnailFile.contains(ids[1]))
        located = try await studio.duplicate(ids[3], in: located)
        #expect(located.pack.stickers.count == 5 && located.pack.stickers[0].id == ids[3] && located.pack.stickers[2].id == ids[2])
        located = try await studio.deleteStickers([ids[1], ids[2]], in: located)
        #expect(located.pack.stickers.count == 3 && located.pack.thumbnailFile == located.pack.stickers[0].thumbnailFile)
        located = try await studio.replaceImage(ids[0], with: StudioFixtures.gif(frames: 3, delay: 0.1), in: located)
        #expect(located.pack.animatedCount == 1)
        located = try await studio.setIcon(located, image: StudioFixtures.write(StudioFixtures.disc(), type: .jpeg))
        #expect(located.pack.thumbnailFile.hasPrefix("icon-") && FileManager.default.fileExists(atPath: located.thumbnailURL.path))
        located = try await studio.updateMetadata(pack.id, title: "新しい名前", author: "別の作者", summary: "説明")
        #expect(try await current(stack, pack.id).pack == located.pack && located.pack.summary == "説明")
    }

    /// 自作とLINEのパックが同じライブラリで共存し、管理情報が壊れても復旧できる。
    @Test func coexistsWithLINEAndRecovers() async throws {
        let (stack, studio, pack) = try await setUp()
        let line = try await stack.importPack()
        _ = try await studio.addImages([StudioFixtures.write(StudioFixtures.disc(), type: .png)], to: pack)
        #expect(try await stack.library.loadPacks().count == 2)
        #expect(!line.pack.source.isEditable && pack.pack.source.isEditable && pack.pack.source.shareURL == nil)
        for name in ["pack.json", "pack.backup.json"] { try Data("{".utf8).write(to: pack.directory.appending(path: name)) }
        let rebuilt = try await current(stack, pack.id)
        #expect(rebuilt.pack.stickers.count == 1 && rebuilt.pack.source.isEditable)
        #expect(try await current(stack, line.id).pack == line.pack)
    }

    /// 以前の版が保存したパックを読める。
    @Test func readsOldSourceFormat() throws {
        #expect(try JSONDecoder().decode(StickerSource.self, from: Data(#"{"platform":"line","productID":"1"}"#.utf8)) == .init(platform: .lineImported, productID: "1"))
    }

    @Test func exportsToBothPlatformsAndFollowsEdits() async throws {
        let (stack, studio, pack) = try await setUp()
        _ = try await studio.addImages((0..<3).map { try StudioFixtures.write(Fixtures.raster(300, 300, phase: $0), type: .png) }, to: pack)
        for index in 0..<3 { _ = try await studio.addImages([StudioFixtures.gif(frames: 4 + index, delay: 0.1)], to: current(stack, pack.id)) }
        var located = try await current(stack, pack.id)
        #expect(located.pack.exportCapabilities.allSatisfy { $0.isSupported })

        let first = try await stack.manager.optimizeAssets(located, for: .whatsApp, options: .init()) { _ in }
        #expect(first.supportedCount == 6 && first.parts.map(\.isAnimated) == [false, true])
        for part in first.parts { try await stack.manager.exportToWhatsApp(located, part: part, options: .init()) }
        #expect(stack.handoff.payloads.count == 2)
        let directory = try #require(await stack.manager.preparedDirectory(located, for: .whatsApp, options: .init()))
        for sticker in first.stickers { // 透明な部分が残っている
            let url = directory.appending(path: sticker.file!), info = try ImageInspector.inspect(url)
            #expect(try FrameDecoder.frames(of: url, info: info, width: 512, height: 512)[0].raster.isClear(1, 1))
        }

        _ = try await stack.manager.exportToiMessage(located)
        let catalog = IMessageCatalog(layout: stack.layout)
        #expect(catalog.packs().first?.entries.count == 6)
        located = try await studio.deleteStickers([located.pack.stickers[0].id], in: located)
        try await stack.manager.refreshiMessage(located)
        #expect(catalog.packs().first?.entries.count == 5)
        let history = await stack.library.history().count
        try await stack.manager.refreshiMessage(located) // 変更がなければ何もしない
        #expect(await stack.library.history().count == history)
        // 静止画が2個になったので、WhatsAppにはアニメーションだけを渡せる。以前の内容とは識別子が違う。
        let second = try await stack.manager.optimizeAssets(located, for: .whatsApp, options: .init()) { _ in }
        #expect(second.parts.count == 1 && second.unsupported.count == 2)
        #expect(Set(second.parts.map(\.identifier)).isDisjoint(with: first.parts.map(\.identifier)))
        located = try await studio.deleteStickers(Set(located.pack.stickers.map(\.id)), in: located)
        try await stack.manager.refreshiMessage(located)
        #expect(catalog.packs().isEmpty)
    }
}

/// 被写体の認識は端末のNeural Engineを使うため、実機でだけ確かめる。
@Suite struct SubjectDetectionTests {
    @Test func findsSubjectOrExplainsWhy() async throws {
        let image = try StudioFixtures.disc(600, radius: 160).cgImage()
        do {
            let masks = try await SubjectDetector.detect(in: image).map(\.mask)
            print("STUDIO subjects", masks.count, masks.map(\.coverage))
            #expect(!masks.isEmpty && masks.allSatisfy { $0.width == 600 && $0.coverage > 0.01 })
        } catch let error as SubjectDetectionError {
            print("STUDIO subjects unavailable:", error)
        }
    }

    /// 離れて並ぶ2つの絵を別々に見つけ、人のいない絵を「人物」と呼ばない。
    @Test func separatesObjectsAndDoesNotInventPeople() async throws {
        let (cat, fish) = (try SampleArt.cat.raster().cgImage(), try SampleArt.fish.raster().cgImage())
        let image = try Raster(size: CGSize(width: 1_200, height: 600)) { context in
            context.setFillColor(CGColor(srgbRed: 0.85, green: 0.9, blue: 0.95, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 1_200, height: 600))
            context.drawUpright(cat, in: CGRect(x: 60, y: 60, width: 480, height: 480))
            context.drawUpright(fish, in: CGRect(x: 660, y: 60, width: 480, height: 480))
        }.cgImage()
        do {
            let found = try await SubjectDetector.detect(in: image)
            print("STUDIO two subjects:", found.map { "\($0.kind) \($0.mask.coverage)" })
            #expect(found.count >= 2 && found.allSatisfy { $0.kind == .object })
            await #expect(throws: SubjectDetectionError.self) { try await SubjectDetector.detect(in: image, kind: .person) }
        } catch SubjectDetectionError.unavailable { print("STUDIO subjects unavailable in this environment") }
    }
}

@MainActor @Suite struct StudioEditorTests {
    private func open(animated: Bool = false) async throws -> (StickerEditorModel, StudioRepository, LocatedPack) {
        let stack = try TestStack(client: FakeLINEClient.still(count: 3)), studio = StudioRepository(library: stack.library)
        var pack = try await studio.createPack(title: "自作", author: "作者")
        let url = animated ? try StudioFixtures.gif(frames: 4, delay: 0.1) : try StudioFixtures.write(StudioFixtures.disc(), type: .png)
        #expect(try await studio.addImages([url], to: pack).added == 1)
        pack = try #require(try await stack.library.loadPacks().first { $0.id == pack.id })
        let model = StickerEditorModel(pack: pack, stickerID: pack.pack.stickers[0].id, studio: studio)
        await model.load()
        #expect(model.isLoaded)
        return (model, studio, pack)
    }

    /// 終わりのない再生の途中で手放しても、編集画面のデータが残らない。
    @Test func playingDoesNotKeepAClosedEditorAlive() async throws {
        weak var closed: StickerEditorModel?
        do {
            let (model, _, _) = try await open(animated: true)
            #expect(model.document.animation.loopCount == 0)
            closed = model
            model.togglePlaying()
            try await Task.sleep(for: .milliseconds(500))
            #expect(model.isPlaying)
        }
        for _ in 0..<50 where closed != nil { try await Task.sleep(for: .milliseconds(100)) }
        #expect(closed == nil)
    }

    /// 保存している間に変わった分は、保存済みとして扱わない。
    @Test func changesDuringSavingStayUnsaved() async throws {
        let (model, _, _) = try await open()
        model.change { $0.canvas.width = 300 }
        withObservationTracking { _ = model.activity } onChange: { Task { @MainActor in model.change { $0.canvas.width = 222 } } }
        #expect(await model.save() != nil)
        #expect(model.document.canvas.width == 222 && model.hasUnsavedChanges)
    }

    /// 切り取りは、キャンセルで始める前に戻り、完了すると1回で元に戻せる。
    @Test func confirmingOrCancellingASession() async throws {
        let (model, _, _) = try await open()
        model.edit { $0.filter.kind = .mono }
        model.select(.eraser)
        model.select(.crop)
        model.editCrop { $0.rotateClockwise() }
        model.editCrop { $0.flipHorizontally() }
        model.finishSession(cancels: true)
        #expect(model.tool == .eraser && model.frame.crop.isIdentity && model.document.filter.kind == .mono)
        model.select(.crop)
        model.editCrop { $0.rotateClockwise() }
        model.editCrop { $0.flipHorizontally() }
        model.finishSession(cancels: false)
        #expect(model.tool == .eraser && model.frame.crop.quarterTurns == 1 && model.frame.crop.flipsHorizontally)
        model.undo()
        #expect(model.frame.crop.isIdentity && model.document.filter.kind == .mono)
        model.undo()
        #expect(model.document.filter.kind == .none && !model.canUndo)
    }

    /// 始める前まで元に戻してから進めても、キャンセルで今の状態より先へは戻らない。
    @Test func undoingPastTheStartOfASession() async throws {
        let (model, _, _) = try await open()
        model.edit { $0.filter.kind = .mono }
        model.select(.crop)
        model.undo()
        model.editCrop { $0.rotateClockwise() }
        model.finishSession(cancels: true)
        #expect(model.frame.crop.isIdentity && model.document.filter.kind == .none && !model.canUndo)
    }

    /// 文字の入力は、キャンセルか空のまま終えると残らない。入力した文字は1回で元に戻せる。
    @Test func finishingTextEntry() async throws {
        let (model, _, _) = try await open()
        model.select(.elements)
        for (cancels, isEmpty) in [(true, false), (false, true)] {
            model.startText()
            if !isEmpty { model.changeText { $0.text = "途中" } }
            model.finishText(cancels: cancels, isEmpty: isEmpty)
            #expect(model.document.layers == [.subject] && !model.isEnteringText && !model.canUndo && model.tool == .elements)
        }
        model.startText()
        model.changeText { $0.text = "こんにちは" }
        model.finishText(cancels: false, isEmpty: false)
        let id = try #require(model.selectedLayerID)
        #expect(model.tool == .text && model.undoName == "文字の追加")
        model.editText()
        model.changeText { $0.text = "さようなら" }
        model.finishText(cancels: true, isEmpty: false)
        #expect(model.activeLayer.text?.text == "こんにちは")
        model.editText()
        model.finishText(cancels: false, isEmpty: true)
        #expect(!model.document.layers.contains { $0.id == id })
        model.undo()
        #expect(model.document.layers.contains { $0.id == id })
        model.undo()
        #expect(model.document.layers == [.subject] && !model.canUndo)
    }

    /// リセットは開いている設定だけに効き、元に戻せる。
    @Test func resetTouchesOnlyTheOpenTool() async throws {
        let (model, _, _) = try await open()
        model.select(.adjust)
        #expect(!model.canReset)
        model.edit { $0.adjustments.brightness = 0.3; $0.adjustments.blur = 0.2; $0.adjustments.opacity = 0.5; $0.filter.kind = .mono; $0.outline.isEnabled = true }
        #expect(model.canReset)
        model.resetTool()
        #expect(model.document.adjustments.brightness == 0 && model.document.adjustments.blur == 0.2 && model.document.adjustments.opacity == 0.5)
        #expect(model.document.filter.kind == .mono && model.document.outline.isEnabled && !model.canReset && model.undoName == "色調補正のリセット")
        model.undo()
        #expect(model.document.adjustments.brightness == 0.3)
        for tool in EditorTool.allCases where !tool.hasReset { model.select(tool); #expect(!model.canReset) }
    }

    @Test func undoSaysWhatItReverts() async throws {
        let (model, _, _) = try await open()
        await model.add(.shape(.star))
        let id = try #require(model.selectedLayerID)
        #expect(model.undoName == "図形の追加")
        let steps: [(String, (inout StickerEditDocument) -> Void)] = [
            ("移動", { $0.updateLayer(id) { $0.position.x = 0.2 } }), ("大きさと回転", { $0.updateLayer(id) { $0.scale *= 1.5 } }),
            ("非表示", { $0.updateLayer(id) { $0.isVisible = false } }), ("ロック", { $0.updateLayer(id) { $0.isLocked = true } }),
            ("色調補正", { $0.adjustments.contrast = 0.2 }), ("フィルター", { $0.filter.kind = .mono }), ("縁取り", { $0.outline.isEnabled = true }),
            ("消しゴム", { $0.frames[0].eraserStrokes = [EraserStroke(mode: .erase, width: 0.1, points: [.zero])] }), ("余白", { $0.canvas.margin = 0.2 }),
        ]
        for (name, body) in steps { model.edit { body(&$0) }; #expect(model.undoName == name) }
        model.undo()
        #expect(model.redoName == "余白" && model.undoName == "消しゴム")
    }

    /// 背景のある写真は切り抜きから、透明な画像は大きさと位置から始める。
    @Test func opaquePhotosOpenAtCutout() async throws {
        let stack = try TestStack(client: FakeLINEClient.still(count: 3)), studio = StudioRepository(library: stack.library)
        var pack = try await studio.createPack(title: "写真", author: "作者")
        let photo = try Raster(size: CGSize(width: 300, height: 200)) { $0.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.3, alpha: 1)); $0.fill(CGRect(x: 0, y: 0, width: 300, height: 200)) }
        let clear = try Raster(size: CGSize(width: 200, height: 200)) { $0.setFillColor(CGColor(gray: 0, alpha: 1)); $0.fillEllipse(in: CGRect(x: 20, y: 20, width: 160, height: 160)) }
        _ = try await studio.addImages([try StudioFixtures.write(photo, type: .png), try StudioFixtures.write(clear, type: .png)], to: pack)
        pack = try #require(try await stack.library.loadPacks().first { $0.id == pack.id })
        let models = pack.pack.stickers.map { StickerEditorModel(pack: pack, stickerID: $0.id, studio: studio) }
        for model in models { await model.load() }
        let model = models[0]
        #expect(models[1].tool == .canvas)
        #expect(model.tool == .background && !model.members(of: .cutout).contains(.edge))
    }

    /// 写真がなくても、透明な土台と文字だけで保存できる。
    @Test func textOnlySticker() async throws {
        let stack = try TestStack(client: FakeLINEClient.still(count: 3)), studio = StudioRepository(library: stack.library), flow = CreationFlow()
        try flow.startWithText()
        let request = try #require(flow.request)
        #expect(request.startsWithText && request.images.count == 1)
        defer { ImagePicking.discard(request.images) }
        var pack = try await studio.createPack(title: "文字", author: "作者")
        #expect(try await studio.addImages(request.images, to: pack, template: request.template).added == 1)
        pack = try #require(try await stack.library.loadPacks().first { $0.id == pack.id })
        let model = StickerEditorModel(pack: pack, stickerID: pack.pack.stickers[0].id, studio: studio)
        await model.load()
        #expect(model.document.layers.last?.text != nil)
        #expect(model.tool == .text && model.selectedLayer?.text != nil && model.hasBlankSubject)
        #expect(try await StickerRenderer().render(model.document, frame: 0, assets: model.assets).hasVisiblePixels)
        #expect(await model.save() != nil && model.errorMessage == nil)
    }

    @Test func packNamesDoNotRepeat() {
        #expect(NewPackSheet.freeTitle([]) == "マイスタンプ")
        #expect(NewPackSheet.freeTitle(["マイスタンプ", "マイスタンプ2"]) == "マイスタンプ3")
    }

    /// どの機能も、下のツールの列か、レイヤーの列から開ける。
    @Test func everyToolIsReachable() {
        #expect(Set(StudioTool.allCases.flatMap(\.members)) == Set(EditorTool.allCases))
        for content in [.subject, .drawing([]), .adjustment, .text(TextStyle()), .shape(ShapeStyle())] as [StickerLayer.Content] {
            let layer = StickerLayer(content: content)
            #expect(EditorTool.home(for: layer).supports(layer))
        }
    }

    /// 選んだものに合わせてツールが切り替わり、使えないツールを開いたときは主役の画像が対象になる。
    @Test func toolFollowsTheSelection() async throws {
        let (model, _, _) = try await open()
        model.addText()
        let text = try #require(model.selectedLayerID)
        #expect(model.tool == .text)
        model.open(.layers)
        #expect(model.tool == .layers && model.selectedLayerID == text)
        model.open(.adjust)
        #expect(model.tool == .outline && model.selectedLayerID == text)
        model.open(.decorate)
        #expect(model.tool == .text && model.selectedLayerID == text)
        #expect(model.members(of: .decorate) == [.elements, .text])
        model.open(.cutout)
        #expect(model.tool == .background && model.selectedLayerID == nil)
        model.selectedLayerID = text
        #expect(model.tool == .text)
        model.selectedLayerID = nil
        #expect(model.tool == .canvas)
        #expect(model.members(of: .cutout) == [.background, .eraser, .crop] && !model.members(of: .layers).contains(.mask)) // 対象がない設定は出さない。
        model.use(.draw)
        model.selectedLayerID = text
        #expect(model.tool == .text)
        model.selectedLayerID = nil
        model.select(.eraser)
        model.open(.motion)
        model.open(.cutout)
        #expect(model.tool == .eraser)
        model.open(.decorate)
        #expect(model.tool == .elements)
    }

    @Test func arrangingLayers() async throws {
        let (model, _, _) = try await open()
        await model.add(.shape(.rectangle))
        let id = try #require(model.selectedLayerID)
        func bounds() throws -> CGRect {
            let quad = try #require(LayerBounds.quad(model.activeLayer, model.document, frame: model.currentFrame)), xs = quad.map(\.x), ys = quad.map(\.y)
            return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        }
        model.edgeBinding(vertical: false).wrappedValue = 100
        model.positionBinding(\.x).wrappedValue = 0.3
        model.commit()
        #expect(try abs(bounds().width - 100) < 0.5 && abs(bounds().midX - 153.6) < 0.5)
        await model.alignSelected(x: 1, y: -1)
        #expect(try abs(bounds().maxX - 512) < 0.5 && abs(bounds().minY) < 0.5)
        // 3つのグループを等間隔に並べる。
        for _ in 0..<2 { model.duplicateLayer(id); model.groupWithBelow(try #require(model.selectedLayerID)) }
        let members = model.transformTargets(id)
        #expect(members.count == 3)
        for (member, x) in zip(members, [0.1, 0.2, 0.9]) { model.edit { $0.updateLayer(member) { $0.position.x = x } } }
        model.distributeGroup(\.x)
        #expect(zip(members, [0.1, 0.5, 0.9]).allSatisfy { abs(model.center(of: $0).x - $1) < 0.001 })
    }

    /// 結合しても見た目は変わらず、取り消すと元のレイヤーに戻る。
    @Test func mergeDownKeepsTheLook() async throws {
        let (model, _, _) = try await open()
        #expect(!model.canMergeDown(StickerLayer.subjectID))
        model.edit { $0.canvas.margin = 0.1 }
        await model.add(.shape(.star))
        #expect(!model.canMergeDown(try #require(model.selectedLayerID))) // 主役の画像には混ぜない。
        model.edit { $0.updateLayer(model.selectedLayerID!) { $0.position = CGPoint(x: 0.3, y: 0.3); $0.blend = .multiply } }
        model.addText()
        let top = try #require(model.selectedLayerID), before = try await StickerRenderer().render(model.document, frame: 0, assets: model.assets)
        await model.mergeDown(top)
        #expect(model.errorMessage == nil && model.document.layers.count == 2 && model.document.layers[1].blend == .multiply)
        let after = try await StickerRenderer().render(model.document, frame: 0, assets: model.assets)
        #expect(StudioFixtures.difference(before, after) < 0.02)
        model.undo()
        #expect(model.document.layers.count == 3)
    }

    @Test(arguments: DrawingStroke.Brush.allCases) func brushes(_ brush: DrawingStroke.Brush) throws {
        let stroke = DrawingStroke(color: RGBAColor(red: 1, green: 0, blue: 0), width: 0.1, points: [CGPoint(x: 0.2, y: 0.5), CGPoint(x: 0.8, y: 0.5)], brush: brush)
        let raster = try Raster(size: CGSize(width: 100, height: 100)) { LayerArtist.draw([stroke], in: $0, canvas: CGSize(width: 100, height: 100)) }
        let bounds = try #require(raster.visibleBounds)
        #expect(bounds.contains(CGPoint(x: 50, y: 50)))
        #expect(brush == .neon ? bounds.height > 14 : bounds.height < 13) // ネオンだけ、光が線の外に広がる。
        #expect(try JSONDecoder().decode(DrawingStroke.self, from: JSONEncoder().encode(stroke)) == stroke)
    }

    @Test func addingSelectsTheNewObject() async throws {
        let (model, _, _) = try await open()
        #expect(model.activeLayer.isSubject && model.selectedLayerID == nil)
        model.select(.elements)
        model.startText()
        let text = model.activeLayer
        #expect(model.tool == .text && model.isEnteringText && text.text != nil)
        // 主役の画像を選んでから足しても、ほかのものの後ろに隠れない。
        model.choose(StickerLayer.subjectID)
        await model.add(.shape(.star))
        #expect(model.document.layers.last?.shape != nil && model.document.layers.count == 3)
        // ツールを開いたまま別のものを選ぶと、変更を残して切り替わる。
        model.shapePage = .outline
        model.outline.wrappedValue.isEnabled = true
        model.choose(text.id)
        #expect(model.tool == .text && model.activeLayer.id == text.id && model.document.layers.last?.outline.isEnabled == true)
        model.startDrawing()
        #expect(model.tool == .draw && model.selectedLayerID == nil)
        model.select(.elements)
        model.choose(StickerLayer.subjectID)
        #expect(model.tool == .canvas)
    }

    /// 縁取りのリセットで、影は消えない。
    @Test func resettingTheOutlineKeepsTheShadow() async throws {
        let (model, _, _) = try await open()
        model.select(.outline)
        model.edit { $0.outline.isEnabled = true; $0.shadow.isEnabled = true }
        model.edgePart = .outline
        model.resetTool()
        #expect(!model.document.outline.isEnabled && model.document.shadow.isEnabled && !model.canReset)
        model.edgePart = .shadow
        #expect(model.canReset)
        model.addText()
        model.textPage = .size
        #expect(!model.canReset)
        model.changeText { $0.size = 0.5; $0.isBold.toggle() }
        let isBold = model.selectedLayer?.text?.isBold
        model.resetTool()
        #expect(!model.canReset && model.selectedLayer?.text?.isBold == isBold)
    }

    @Test func undoAndRedo() async throws {
        let (model, _, _) = try await open()
        #expect(!model.canUndo && !model.hasUnsavedChanges)
        model.select(.adjust)
        for value in [0.1, 0.2, 0.3] { model.change { $0.adjustments.brightness = value } } // ひと続きの操作は1回で戻る
        model.commit()
        model.change { $0.adjustments.contrast = 0.5 }
        model.undo()
        #expect(model.document.adjustments.brightness == 0.3 && model.document.adjustments.contrast == 0)
        model.redo()
        #expect(model.document.adjustments.contrast == 0.5 && !model.canRedo)
        while model.canUndo { model.undo() }
        #expect(model.document.adjustments == .init() && model.tool == .adjust && !model.hasUnsavedChanges)
    }

    @Test func draftIsWrittenAndSaveClearsIt() async throws {
        let (model, studio, pack) = try await open()
        model.edit { $0.outline.isEnabled = true }
        await model.saveDraft()
        #expect(studio.draftIDs(in: pack) == [model.stickerID])
        let reopened = StickerEditorModel(pack: pack, stickerID: model.stickerID, studio: studio)
        await reopened.load()
        #expect(reopened.document.outline.isEnabled && reopened.hasUnsavedChanges)
        let saved = try #require(await reopened.save())
        #expect(studio.draftIDs(in: saved).isEmpty && !reopened.hasUnsavedChanges)
    }

    @Test func manualBackgroundAndFrames() async throws {
        let (model, _, _) = try await open(animated: true)
        #expect(model.document.frames.count == 4)
        model.select(.background)
        await model.applyLasso((0..<20).map { CGPoint(x: 0.5 + 0.3 * cos(Double($0) * .pi / 10), y: 0.5 + 0.3 * sin(Double($0) * .pi / 10)) })
        #expect(model.document.frames.allSatisfy { $0.background.isEnabled && $0.background.masks.count == 1 })
        model.openHome()
        model.appliesToAllFrames = false
        model.frameIndex = 2
        model.editCrop { $0.flipHorizontally() }
        #expect(model.document.frames.map(\.crop.flipsHorizontally) == [false, false, true, false])
        model.duplicateFrame(model.frame.id)
        #expect(model.document.frames.count == 5 && model.frameIndex == 3)
        model.moveFrames(from: [3], to: 0)
        #expect(model.frameIndex == 0 && model.document.frames[0].crop.flipsHorizontally)
        model.removeFrames(Set(model.document.frames.prefix(4).map(\.id)))
        #expect(model.document.frames.count == 1 && model.frameIndex == 0)
        model.removeFrames([model.frame.id])
        #expect(model.document.frames.count == 1 && model.errorMessage != nil)
    }

    /// 揃えた結果を、実際に描いた絵の見えている範囲で確かめる。
    @Test func alignment() async throws {
        let (model, _, _) = try await open()
        model.edit { $0.canvas.scale = 0.5; $0.canvas.margin = 0.05 }
        await model.align(x: -1, y: 1)
        let bounds = try #require(try await StickerRenderer().render(model.document, frame: 0, assets: model.assets).visibleBounds)
        #expect(abs(bounds.minX - 25.6) < 2 && abs(bounds.maxY - (512 - 25.6)) < 2, "\(bounds)")
        await model.align(x: 0, y: 0)
        #expect(abs(model.document.canvas.offset.x) < 0.003 && abs(model.document.canvas.offset.y) < 0.003)
    }

    /// 写真の一部だけを残した画像でも、残した絵そのものが端や中央に揃う。
    @Test(arguments: [(-1, -1), (1, 1), (0, 0)]) func alignmentUsesVisibleContent(_ side: (x: Int, y: Int)) async throws {
        let (model, _, _) = try await open()
        model.select(.background)
        await model.applyLasso((0..<40).map { CGPoint(x: 0.35 + 0.1 * cos(Double($0) * .pi / 20), y: 0.6 + 0.1 * sin(Double($0) * .pi / 20)) })
        model.openHome()
        model.edit { $0.canvas.scale = 2.4; $0.canvas.rotation = 15; $0.outline.isEnabled = true; $0.outline.width = 0.02 }
        await model.align(x: side.x, y: side.y)
        let bounds = try #require(try await StickerRenderer().render(model.document, frame: 0, assets: model.assets).visibleBounds)
        let (horizontal, vertical) = switch side.x {
        case 0: (bounds.midX - 256, bounds.midY - 256)
        case ..<0: (bounds.minX, bounds.minY)
        default: (512 - bounds.maxX, 512 - bounds.maxY)
        }
        #expect(abs(horizontal) < 6 && abs(vertical) < 6, "\(bounds)")
        model.undo()
        #expect(model.document.canvas.offset == .zero)
    }

    @Test func fitToContentFillsTheCanvas() async throws {
        let (model, _, _) = try await open()
        model.select(.background)
        await model.applyLasso((0..<40).map { CGPoint(x: 0.35 + 0.15 * cos(Double($0) * .pi / 20), y: 0.6 + 0.15 * sin(Double($0) * .pi / 20)) })
        model.openHome()
        model.edit { $0.canvas.margin = 0.05; $0.outline.isEnabled = true; $0.outline.width = 0.02; $0.canvas.rotation = 20 }
        await model.fitToContent()
        #expect(model.document.canvas.scale > 2)
        let raster = try await StickerRenderer().render(model.document, frame: 0, assets: model.assets)
        let bounds = try #require(raster.visibleBounds)
        // 円なので、上下左右の余白がすべて5%（25.6ピクセル）になる。
        for value in [bounds.minX, bounds.minY, 512 - bounds.maxX, 512 - bounds.maxY] { #expect(abs(value - 25.6) < 5, "\(bounds)") }
        model.undo()
        #expect(model.document.canvas.scale == 1)
    }

    @Test func cropMathKeepsRatioAndBounds() {
        let rect = CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4), whole = CGRect(x: -1e-9, y: -1e-9, width: 1 + 2e-9, height: 1 + 2e-9)
        for handle in CropMath.Handle.all + [.move] {
            for ratio in [nil, 1.0, 16.0 / 9] as [Double?] {
                for delta in [CGPoint(x: 0.9, y: 0.7), CGPoint(x: -0.9, y: -0.3), CGPoint(x: 0.05, y: -0.08)] {
                    let start = ratio.map { CropMath.fit(rect, ratio: $0) } ?? rect
                    let result = CropMath.drag(start, handle, by: delta, ratio: ratio)
                    #expect(whole.contains(result) && result.width > 0.02 && result.height > 0.02, "\(handle) \(String(describing: ratio)) \(delta) \(result)")
                    if let ratio { #expect(abs(result.width / result.height - ratio) < 1e-6) }
                }
            }
        }
        #expect(whole.contains(CropMath.scale(rect, by: 9)) && CropMath.scale(rect, by: 0.001).width >= CropMath.minimum)
    }

    @Test func packCheckExplainsProblems() async throws {
        func sticker(_ duration: Double) -> Sticker {
            Sticker(id: UUID().uuidString, originalFile: "", stillFile: nil, soundFile: nil, thumbnailFile: "", originalFormat: .png, isAnimated: duration > 0,
                    width: 512, height: 512, fileSize: 1, frameCount: 1, duration: duration, metadata: [:])
        }
        var pack = try await open().2.pack
        pack.stickers = []
        #expect(PackCheck(.iMessage, pack: pack).exportableCount == 0 && PackCheck(.whatsApp, pack: pack).issues.count == 1)
        pack.stickers = [sticker(0), sticker(0), sticker(1), sticker(2), sticker(3), sticker(11)]
        let check = PackCheck(.whatsApp, pack: pack)
        #expect(check.exportableCount == 3 && check.issues.count == 2, "\(check.issues)")
        #expect(PackCheck(.iMessage, pack: pack).exportableCount == 6 && PackCheck(.iMessage, pack: pack).issues.isEmpty)
        pack.stickers = (0..<31).map { _ in sticker(0) }
        #expect(PackCheck(.whatsApp, pack: pack).issues.count == 1)
    }
}
