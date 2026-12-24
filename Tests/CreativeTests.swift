import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import UniversalStickerManager

/// レイヤー・切り抜きの境界・色・変形・テンプレートのテスト。
@Suite struct DocumentTests {
    /// すべての値を初期値から変えて保存し、読み直しても同じになるか。読み込みへの書き忘れを見つける。
    @Test func everyFieldSurvivesARoundTrip() throws {
        var frame = EditFrame(asset: "a.png", width: 10, height: 20, contentHash: "h")
        frame.crop.aspect = .square
        frame.background.method = .color
        frame.background.masks = [.init(file: "m.png", isSelected: false, kind: .person)]
        frame.background.touches = [CutoutTouch(points: [CGPoint(x: 0.1, y: 0.2)], keeps: false)]
        frame.eraserStrokes = [EraserStroke(mode: .refine, width: 0.1, points: [CGPoint(x: 0.1, y: 0.2)])]
        frame.retouches = [RetouchStroke(kind: .clone, width: 0.1, points: [CGPoint(x: 0.1, y: 0.2)])]
        var text = TextStyle(text: "あ", fontName: "Futura-Bold")
        (text.alignment, text.plate, text.warp, text.background, text.endColor, text.rim) = (.trailing, .burst, .wave, .white, .black, .white)
        text.pictures = [InlinePicture(data: Data([1, 2]), name: "犬")]
        var shape = ShapeStyle(kind: .badge)
        (shape.endColor, shape.points) = (.white, [CGPoint(x: 0.3, y: 0.4)])
        var layers: [StickerLayer] = [.subject]
        for content in [.image(frame), .text(text), .shape(shape), .drawing([DrawingStroke(color: .black, width: 0.1, points: [.zero])]), .adjustment] as [StickerLayer.Content] {
            var layer = StickerLayer(name: "名前", content: content)
            (layer.blend, layer.groupID, layer.frameID, layer.corners, layer.filter.kind) = (.screen, UUID(), frame.id, [.zero, .zero, .zero, .zero], .neon)
            layer.mask = LayerMask(file: "l.png", strokes: frame.eraserStrokes)
            layer.lettering = text
            layers.append(layer)
        }
        var document = StickerEditDocument(name: "n", frames: [frame], layers: layers)
        (document.canvas.corners, document.filter.kind, document.sample) = ([.zero, .zero, .zero, .zero], .sepia, .photo)

        func changed(_ value: Any) -> Any {
            switch value {
            case let list as [Any]: return list.map(changed)
            case let object as [String: Any]: return Dictionary(uniqueKeysWithValues: object.map { ($0, $0 == "version" ? $1 : changed($1)) })
            case let number as NSNumber: return CFGetTypeID(number) == CFBooleanGetTypeID() ? NSNumber(value: !number.boolValue) : NSNumber(value: number.doubleValue + 1)
            default: return value
            }
        }
        let original = changed(try JSONSerialization.jsonObject(with: JSONEncoder().encode(document))) as! [String: Any]
        let decoded = try JSONDecoder().decode(StickerEditDocument.self, from: JSONSerialization.data(withJSONObject: original))
        let again = try JSONSerialization.jsonObject(with: JSONEncoder().encode(decoded)) as! [String: Any]
        #expect(NSDictionary(dictionary: original).isEqual(to: again))
    }

    /// 版1のレシピは、文字を含めてそのまま開ける。
    @Test func opensVersionOne() throws {
        let json = """
        {"version":1,"name":"旧","frames":[{"id":"\(UUID())","asset":"a.png","assetIndex":0,"width":100,"height":80,"contentHash":"h","delay":0.2,
        "crop":{"rect":[[0,0],[1,1]],"quarterTurns":1,"flipsHorizontally":true,"flipsVertically":false,"angle":5,"aspect":"free"},
        "background":{"isEnabled":true,"method":"subject","masks":[{"file":"m.png","isSelected":true}],"expansion":0.01,"feather":0},
        "eraserStrokes":[{"mode":"erase","width":0.1,"points":[[0.1,0.2]]}]}],
        "outline":{"isEnabled":true,"color":{"red":1,"green":1,"blue":1,"alpha":1},"width":0.03,"softness":0},
        "textLayers":[{"id":"\(UUID())","text":"やあ","position":[0.5,0.8],"fontName":"","size":0.2,"color":{"red":1,"green":0,"blue":0,"alpha":1},"isBold":true,"isItalic":false,
        "rotation":10,"alignment":"center","outline":{"isEnabled":true,"color":{"red":1,"green":1,"blue":1,"alpha":1},"width":0.02,"softness":0},
        "shadow":{"isEnabled":false,"color":{"red":0,"green":0,"blue":0,"alpha":1},"opacity":0.3,"blur":0.02,"distance":0.01,"angle":90}}],
        "adjustments":{"brightness":0.1,"contrast":0,"saturation":0,"temperature":0,"tint":0,"exposure":0,"sharpness":0,"blur":0,"opacity":1},
        "canvas":{"width":512,"height":512,"scale":1.2,"rotation":0,"offset":[0,0],"margin":0},"animation":{"speed":1,"loopCount":0}}
        """
        let document = try JSONDecoder().decode(StickerEditDocument.self, from: Data(json.utf8))
        #expect(document.version == StickerEditDocument.currentVersion && document.layers.count == 2 && document.layers[0].isSubject)
        #expect(document.layers[1].text?.text == "やあ" && document.layers[1].text?.size == 0.2 && document.layers[1].rotation == 10 && document.layers[1].outline.width == 0.02)
        #expect(document.adjustments.brightness == 0.1 && document.canvas.scale == 1.2 && document.frames[0].crop.quarterTurns == 1)
        #expect(document.frames[0].background.hair == 0, "以前の切り抜きの見た目は変えない")
    }
}

@Suite struct MattingTests {
    /// 正しい透明度が分かっている「毛」を描き、粗いマスクからどこまで戻せるかを測る。
    @Test(arguments: [0, 1, 2]) func recoversHairAndColor(_ scene: Int) throws {
        let side = 256, front = [SIMD4<Float>(0.15, 0.1, 0.08, 1), SIMD4(0.9, 0.78, 0.5, 1), SIMD4(0.15, 0.1, 0.08, 1)][scene]
        let shape = try MaskImage(width: side, height: side) { context in
            context.setFillColor(gray: 1, alpha: 1)
            context.setStrokeColor(gray: 1, alpha: 1)
            context.fillEllipse(in: CGRect(x: 68, y: 68, width: 120, height: 120))
            context.setLineWidth(1.4)
            for i in 0..<90 {
                let angle = CGFloat(i) / 90 * 2 * .pi, bend = angle + 0.12
                context.move(to: CGPoint(x: 128 + cos(angle) * 56, y: 128 + sin(angle) * 56))
                context.addLine(to: CGPoint(x: 128 + cos(bend) * 73, y: 128 + sin(bend) * 73))
            }
            context.strokePath()
        }
        let truth = shape.values
        let coarse = try MaskImage(width: side, height: side) { context in // 毛先のない、白か黒だけのマスク。
            context.setShouldAntialias(false)
            context.setFillColor(gray: 1, alpha: 1)
            context.fillEllipse(in: CGRect(x: 63, y: 63, width: 130, height: 130))
        }.values
        let colors = (0..<side * side).map { i -> SIMD4<Float> in
            let (x, y) = (Float(i % side), Float(i / side))
            let back: SIMD4<Float> = switch scene {
            case 0: SIMD4(0.9, 0.93, 0.96, 1)
            case 1: SIMD4(0.2, 0.55, 0.25, 1)
            default: SIMD4(0.7 + 0.12 * sin(x / 9), 0.75 + 0.1 * cos(y / 7), 0.8, 1)
            }
            return back + (front - back) * truth[i]
        }
        let clock = ContinuousClock.now
        let result = Matting.refine(colors, mask: coarse, width: side, height: side, reach: 14)
        let error = { (alpha: [Float]) in zip(alpha, truth).reduce(Float(0)) { $0 + abs($1.0 - $1.1) } }
        print("CREATIVE matting", scene, "before", error(coarse), "after", error(result.alpha), ContinuousClock.now - clock)
        #expect(error(result.alpha) < error(coarse) * 0.6)
        // 縁の色から、背景の色が抜けているか。
        let edge = truth.indices.filter { truth[$0] > 0.3 && truth[$0] < 0.8 && result.alpha[$0] > 0.1 }
        let tint = { (c: [SIMD4<Float>]) in edge.reduce(Float(0)) { let d = c[$1] - front; return $0 + abs(d.x) + abs(d.y) + abs(d.z) } }
        #expect(tint(result.foreground) < tint(colors) * 0.6)
        #expect(result.alpha[128 * side + 128] == 1 && result.alpha[4 * side + 4] == 0)
    }

    @Test func manualBrushesAndInvert() async throws {
        let (document, assets) = try CreativeFixtures.document(StudioFixtures.disc())
        var base = document
        let file = "mask.png"
        try MaskImage(width: 200, height: 200) { $0.setFillColor(gray: 1, alpha: 1); $0.fillEllipse(in: CGRect(x: 50, y: 50, width: 100, height: 100)) }.png().write(to: assets.appending(path: file))
        base.frames[0].background.masks = [.init(file: file)]
        base.frames[0].background.isEnabled = true
        let render = { (d: StickerEditDocument) in try await StickerRenderer().render(d, frame: 0, assets: assets) }
        let cut = try await render(base)
        #expect(cut.pixel(100, 100)[3] == 255 && cut.isClear(10, 10))
        var inverted = base
        inverted.frames[0].background.isInverted = true
        let hole = try await render(inverted)
        #expect(hole.isClear(100, 100) && hole.pixel(10, 10)[3] == 255)
        var soft = base
        soft.frames[0].eraserStrokes = [EraserStroke(mode: .erase, width: 0.2, points: [CGPoint(x: 0.5, y: 0.5)], hardness: 1, opacity: 0.5)]
        #expect(abs(try await render(soft).pixel(100, 100)[3] - 128) < 12)
        soft.frames[0].eraserStrokes[0].opacity = 1
        soft.frames[0].eraserStrokes[0].hardness = 0
        let faded = try await render(soft)
        #expect(faded.pixel(100, 100)[3] < 40 && (30...225).contains(faded.pixel(110, 100)[3]))
        var feathered = base
        feathered.frames[0].eraserStrokes = [EraserStroke(mode: .feather, width: 0.2, points: [CGPoint(x: 0.25, y: 0.5)])]
        let gentle = try await render(feathered)
        #expect(gentle.pixel(53, 100)[3] < cut.pixel(53, 100)[3], "なぞった縁だけがぼける")
        #expect(gentle.pixel(147, 100) == cut.pixel(147, 100))
    }
}

enum CreativeFixtures {
    static func document(_ raster: Raster, canvas: Int? = nil) throws -> (StickerEditDocument, URL) {
        let url = try StudioFixtures.write(raster, type: .png)
        var document = StickerEditDocument(frames: [EditFrame(asset: url.lastPathComponent, width: raster.width, height: raster.height, contentHash: "")])
        (document.canvas.width, document.canvas.height) = (canvas ?? raster.width, canvas ?? raster.height)
        return (document, url.deletingLastPathComponent())
    }

    static func flat(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, alpha: CGFloat = 1, side: Int = 64) throws -> Raster {
        try Raster(size: CGSize(width: side, height: side)) { $0.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)); $0.fill(CGRect(x: 0, y: 0, width: side, height: side)) }
    }

    static func shape(_ color: RGBAColor, kind: ShapeStyle.Kind = .rectangle, size: Double = 0.5) -> StickerLayer {
        StickerLayer(content: .shape(ShapeStyle(kind: kind, width: size, height: size, fill: color, cornerRadius: 0)))
    }
}

@Suite struct ColorTests {
    private func render(_ raster: Raster, _ change: (inout AdjustmentSettings) -> Void) async throws -> [Int] {
        var (document, assets) = try CreativeFixtures.document(raster)
        change(&document.adjustments)
        return try await StickerRenderer().render(document, frame: 0, assets: assets).pixel(32, 32)
    }

    @Test func advancedAdjustmentsMoveTheRightWay() async throws {
        let gray = try CreativeFixtures.flat(0.5, 0.5, 0.5), dark = try CreativeFixtures.flat(0.15, 0.15, 0.15), light = try CreativeFixtures.flat(0.85, 0.85, 0.85)
        let red = try CreativeFixtures.flat(0.8, 0.2, 0.2), blue = try CreativeFixtures.flat(0.2, 0.2, 0.8)
        #expect(try await render(gray) { $0.curves.master = [.zero, CGPoint(x: 0.5, y: 0.7), CGPoint(x: 1, y: 1)] }[0] > 165)
        let onlyRed = try await render(gray) { $0.curves.red = [.zero, CGPoint(x: 0.5, y: 0.7), CGPoint(x: 1, y: 1)] }
        #expect(onlyRed[0] > 165 && abs(onlyRed[1] - 128) < 4)
        #expect(try await render(gray) { $0.levels.black = 0.4 }[0] < 60)
        #expect(try await render(gray) { $0.levels.gamma = 2 }[0] > 165)
        #expect(try await render(dark) { $0.shadows = 1 }[0] > 45)
        #expect(abs(try await render(light) { $0.shadows = 1 }[0] - 217) < 8, "シャドウは明るい部分をほとんど変えない")
        #expect(try await render(light) { $0.highlights = -1 }[0] < 205)
        let turned = try await render(red) { $0.hues[HueBand.red.rawValue].saturation = -1 }
        #expect(abs(turned[0] - turned[1]) < 12)
        let kept = try await render(blue) { $0.hues[HueBand.red.rawValue].saturation = -1 }
        #expect(abs(kept[2] - 204) < 6, "ほかの色は変えない")
        #expect(try await render(gray) { $0.balance.midtones.red = 1 }[0] > 135)
        #expect(try await render(red) { $0.selective[ColorRange.red.rawValue].cyan = 1 }[0] < 190)
        let mapped = try await render(dark) { $0.gradientMap = GradientMap(isEnabled: true, dark: RGBAColor(red: 0, green: 0, blue: 1), light: .white) }
        #expect(mapped[2] > 200 && mapped[0] < 90)
    }

    /// 半透明の画素の色が、透明度の分だけ暗く計算されないか。透明な部分に色が付かないか。
    @Test func keepsTransparency() async throws {
        let half = try CreativeFixtures.flat(0.5, 0.5, 0.5, alpha: 0.5), clear = try Raster(size: CGSize(width: 64, height: 64)) { _ in }
        let curve: (inout AdjustmentSettings) -> Void = { $0.curves.master = [.zero, CGPoint(x: 0.5, y: 0.7), CGPoint(x: 1, y: 1)] }
        let result = try await render(half, curve)
        #expect(abs(result[3] - 128) < 3 && abs(result[0] - 90) < 7) // 0.7 × 0.5
        for change in [curve, { $0.grain = 1 }, { $0.vignette = 1 }, { $0.clarity = 1 }, { $0.gradientMap.isEnabled = true }] as [(inout AdjustmentSettings) -> Void] {
            #expect(try await render(clear, change)[3] == 0)
        }
    }

    @Test(arguments: FilterSettings.Kind.allCases) func everyFilterChangesTheImage(_ kind: FilterSettings.Kind) async throws {
        var (document, assets) = try CreativeFixtures.document(SampleArt.cat.raster(), canvas: 256)
        let before = try await StickerRenderer().render(document, frame: 0, assets: assets)
        document.filter.kind = kind
        let after = try await StickerRenderer().render(document, frame: 0, assets: assets)
        #expect((after.pixels == before.pixels) == (kind == .none))
        #expect(after.isClear(1, 1))
    }

    /// 版をずらしても、同じ色が続くところの色は変わらない。
    @Test(arguments: [FilterSettings.Kind.misprint, .glitch]) func shiftedPlatesKeepFlatColor(_ kind: FilterSettings.Kind) async throws {
        var (document, assets) = try CreativeFixtures.document(CreativeFixtures.flat(0.8, 0.5, 0.2, side: 100))
        document.filter.kind = kind
        let center = try await StickerRenderer().render(document, frame: 0, assets: assets).pixel(50, 50)
        #expect(abs(center[0] - 204) < 6 && abs(center[1] - 128) < 6 && abs(center[2] - 51) < 6 && center[3] == 255)
    }
}

@Suite struct LayerTests {
    @Test func blendClipMaskOpacityAndOrder() async throws {
        var (document, assets) = try CreativeFixtures.document(CreativeFixtures.flat(0.5, 0.5, 0.5, side: 100))
        document.canvas.scale = 0.6 // 20〜80だけに主役がある
        let render = { (d: StickerEditDocument) in try await StickerRenderer().render(d, frame: 0, assets: assets) }
        let red = RGBAColor(red: 1, green: 0, blue: 0)
        document.layers = [.subject, CreativeFixtures.shape(red, size: 0.9)]
        #expect(try await render(document).pixel(50, 50) == [255, 0, 0, 255])
        document.layers[1].blend = .multiply
        let multiplied = try await render(document).pixel(50, 50)
        #expect(abs(multiplied[0] - 128) < 4 && multiplied[1] < 4)
        document.layers[1].blend = .add
        #expect(try await render(document).pixel(50, 50)[0] == 255)
        document.layers[1].blend = .normal
        document.layers[1].opacity = 0.5
        #expect(abs(try await render(document).pixel(50, 50)[1] - 64) < 4)
        document.layers[1].opacity = 1
        document.layers[1].isClipped = true
        let clipped = try await render(document)
        #expect(clipped.pixel(50, 50)[0] == 255 && clipped.isClear(10, 50), "下の形からはみ出さない")
        document.layers[1].isClipped = false
        document.layers[1].mask = LayerMask(isFilled: false, strokes: [EraserStroke(mode: .restore, width: 0.2, points: [CGPoint(x: 0.3, y: 0.5)])])
        let masked = try await render(document)
        #expect(masked.pixel(30, 50)[0] == 255 && masked.pixel(70, 50)[0] < 140)
        document.layers[1].mask = nil
        document.layers.swapAt(0, 1)
        #expect(try await render(document).pixel(50, 50)[1] > 120, "主役を手前に置ける")
        document.layers[0].isVisible = false
        #expect(try await render(document).isClear(10, 50))
    }

    /// 一部だけの補正は、範囲の外を変えない。
    @Test func partialAdjustment() async throws {
        var (document, assets) = try CreativeFixtures.document(CreativeFixtures.flat(0.5, 0.5, 0.5, side: 100))
        var layer = StickerLayer(content: .adjustment)
        layer.adjustments.brightness = 0.6
        layer.mask = LayerMask(isFilled: false, strokes: [EraserStroke(mode: .restore, width: 0.3, points: [CGPoint(x: 0.25, y: 0.5)])])
        document.layers.append(layer)
        let result = try await StickerRenderer().render(document, frame: 0, assets: assets)
        #expect(result.pixel(25, 50)[0] > 150 && abs(result.pixel(80, 50)[0] - 128) < 3 && result.pixel(80, 50)[3] == 255)
    }

    @Test func imageLayerWithOwnCropAndCutout() async throws {
        var (document, assets) = try CreativeFixtures.document(CreativeFixtures.flat(0, 0, 1, side: 100))
        let name = "layer.png"
        try ImageEncoder.png(StudioFixtures.quadrants(100, 100)).write(to: assets.appending(path: name))
        var image = EditFrame(asset: name, width: 100, height: 100, contentHash: "")
        image.crop.rect = CGRect(x: 0, y: 0, width: 0.5, height: 0.5) // 赤い左上だけ
        document.layers.append(StickerLayer(content: .image(image), scale: 0.5))
        let result = try await StickerRenderer().render(document, frame: 0, assets: assets)
        #expect(result.pixel(50, 50)[0] > 250 && result.pixel(10, 10)[2] == 255)
        #expect(document.referencedFiles.contains(name))
    }

    @Test(arguments: ShapeStyle.Kind.allCases) func everyShapeDraws(_ kind: ShapeStyle.Kind) async throws {
        var (document, assets) = try CreativeFixtures.document(Raster(size: CGSize(width: 100, height: 100)) { _ in })
        var layer = CreativeFixtures.shape(.white, kind: kind, size: 0.8)
        if kind == .freeform, case .shape(var shape) = layer.content { shape.points = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0.1), CGPoint(x: 0.9, y: 1), CGPoint(x: 0.1, y: 0.9)]; layer.content = .shape(shape) }
        document.layers.append(layer)
        let result = try await StickerRenderer().render(document, frame: 0, assets: assets)
        #expect(result.pixel(50, 50)[3] == 255 && result.isClear(1, 1))
    }

    /// 内側の縁取りは文字の外に広がり、外側の縁取りとは別の色で残る。はずむ文字は、何度描いても同じ並びになる。
    @Test func rimAndBounceStayReadable() async throws {
        func draw(_ change: (inout TextStyle) -> Void) async throws -> Raster {
            let url = try StudioFixtures.write(StudioFixtures.quadrants(), type: .png)
            var style = TextStyle(text: "やった", size: 0.2, color: .white), document = StickerEditDocument(frames: [EditFrame(asset: url.lastPathComponent, width: 64, height: 64, contentHash: "")])
            change(&style)
            var layer = StickerLayer(content: .text(style))
            layer.outline = OutlineSettings(isEnabled: true, color: .hex(0x00FF00), width: 0.02)
            document.layers = [layer]
            return try await StickerRenderer().render(document, frame: 0, assets: url.deletingLastPathComponent())
        }
        func count(_ image: Raster, _ hex: UInt32) -> Int {
            stride(from: 0, to: image.pixels.count, by: 4).count { i in image.pixels[i + 3] == 255 && [16, 8, 0].enumerated().allSatisfy { abs(Int(image.pixels[i + $0.offset]) - Int(hex >> $0.element & 0xFF)) < 4 } }
        }
        let plain = try await draw { _ in }, rimmed = try await draw { $0.rim = .hex(0xFF0000) }
        #expect(count(plain, 0xFF0000) == 0 && count(rimmed, 0xFF0000) > 1_000 && count(rimmed, 0x00FF00) > 1_000 && count(rimmed, 0xFFFFFF) > 1_000)
        let bounced = try await draw { $0.warp = .bounce; $0.warpAmount = 1 }, again = try await draw { $0.warp = .bounce; $0.warpAmount = 1 }
        #expect(bounced.pixels == again.pixels && bounced.pixels != plain.pixels)
        #expect(Double(count(bounced, 0xFFFFFF)) > Double(count(plain, 0xFFFFFF)) * 0.8)
    }

    @Test(arguments: TextStyle.Warp.allCases) func textCurvesWarpsAndDepth(_ warp: TextStyle.Warp) async throws {
        var (document, assets) = try CreativeFixtures.document(Raster(size: CGSize(width: 300, height: 300)) { _ in })
        let area = { (style: TextStyle) async throws -> (Int, Data) in
            document.layers = [.subject, StickerLayer(content: .text(style))]
            let raster = try await StickerRenderer().render(document, frame: 0, assets: assets)
            return (stride(from: 3, to: raster.pixels.count, by: 4).count { raster.pixels[$0] > 128 }, raster.pixels)
        }
        let plain = try await area(TextStyle(text: "やったー🎉", size: 0.15))
        #expect(plain.0 > 300)
        let warped = try await area(TextStyle(text: "やったー🎉", size: 0.15, warp: warp))
        #expect(warped.0 > plain.0 / 2 && (warped.1 == plain.1) == (warp == .none))
        #expect(try await area(TextStyle(text: "やったー🎉", size: 0.15, warp: warp, depth: 0.2)).0 > warped.0)
        let arc = try await area(TextStyle(text: "やったー🎉", size: 0.15, curve: 0.5))
        #expect(arc.0 > plain.0 / 2 && arc.1 != plain.1)
    }

    /// 遠近の変形をしても、指の位置と元画像の位置が一致する。
    @Test func perspectiveMapsBothWays() async throws {
        var (document, assets) = try CreativeFixtures.document(StudioFixtures.quadrants(200, 200))
        document.canvas.corners = [CGPoint(x: 0.2, y: 0), CGPoint(x: -0.2, y: 0), .zero, .zero]
        let geometry = StickerGeometry(document, frame: document.frames[0])
        for p in [CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.9, y: 0.7)] {
            let back = geometry.sourcePoint(fromCanvas: geometry.canvasPoint(fromSource: p))
            #expect(hypot(back.x - p.x, back.y - p.y) < 1e-6)
        }
        #expect(abs(geometry.canvasPoint(fromSource: .zero).x - 40) < 0.01)
        let result = try await StickerRenderer().render(document, frame: 0, assets: assets)
        #expect(result.isClear(10, 5) && result.pixel(60, 10)[0] > 240 && result.pixel(5, 195)[2] > 240)
    }

    @Test func hitTestingRespectsOrderAndLock() throws {
        var (document, _) = try CreativeFixtures.document(CreativeFixtures.flat(1, 0, 0, side: 100))
        document.layers.append(CreativeFixtures.shape(.white, size: 0.3))
        let hit = { (d: StickerEditDocument, x: CGFloat) in LayerBounds.hit(CGPoint(x: x, y: 50), d, frame: d.frames[0], slack: 2) }
        #expect(hit(document, 50) == document.layers[1].id && hit(document, 5) == StickerLayer.subjectID)
        document.layers[1].isLocked = true
        #expect(hit(document, 50) == StickerLayer.subjectID)
    }
}

@Suite struct RetouchTests {
    private func apply(_ stroke: RetouchStroke, to raster: Raster) async throws -> Raster {
        var (document, assets) = try CreativeFixtures.document(raster)
        document.frames[0].retouches = [stroke]
        return try await StickerRenderer().render(document, frame: 0, assets: assets)
    }

    @Test func healCloneAndRedEye() async throws {
        let spot = try Raster(size: CGSize(width: 200, height: 200)) { c in
            c.setFillColor(CGColor(srgbRed: 0.8, green: 0.7, blue: 0.6, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
            c.setFillColor(CGColor(srgbRed: 0.1, green: 0.1, blue: 0.1, alpha: 1)); c.fillEllipse(in: CGRect(x: 94, y: 94, width: 12, height: 12))
        }
        let healed = try await apply(RetouchStroke(kind: .heal, width: 0.14, points: [CGPoint(x: 0.5, y: 0.5)]), to: spot)
        #expect(healed.pixel(100, 100)[0] > 185 && healed.pixel(20, 20) == spot.pixel(20, 20))
        let cloned = try await apply(RetouchStroke(kind: .clone, width: 0.1, points: [CGPoint(x: 0.2, y: 0.5)], offset: CGPoint(x: 0.3, y: 0)), to: spot)
        #expect(cloned.pixel(40, 100)[0] < 60 && cloned.pixel(100, 100)[0] < 60)
        let eye = try await apply(RetouchStroke(kind: .redEye, width: 0.3, points: [CGPoint(x: 0.5, y: 0.5)]), to: CreativeFixtures.flat(0.9, 0.1, 0.1, side: 100))
        #expect(eye.pixel(50, 50)[0] < 90 && eye.pixel(5, 5)[0] > 220)
        let blurred = try await apply(RetouchStroke(kind: .blur, width: 0.3, points: [CGPoint(x: 0.5, y: 0.25)]), to: StudioFixtures.quadrants(200, 200))
        #expect((40...215).contains(blurred.pixel(100, 50)[0]))
    }
}

@Suite struct MotionTests {
    @Test(arguments: MotionPreset.allCases) func presetsLoopSmoothly(_ preset: MotionPreset) async throws {
        var (document, assets) = try CreativeFixtures.document(SampleArt.fish.raster(), canvas: 128)
        preset.apply(to: &document)
        #expect(document.frames.count == MotionPreset.frameCount && Set(document.frames.map(\.id)).count == MotionPreset.frameCount)
        let first = try await StickerRenderer().render(document, frame: 0, assets: assets), third = try await StickerRenderer().render(document, frame: 2, assets: assets)
        #expect(first.pixels != third.pixels)
        let (last, start) = (document.frames.last!.motion, document.frames[0].motion)
        #expect(abs(last.scale - start.scale) < 0.08 && abs(last.y - start.y) < 0.08) // 最後から最初へ、急に飛ばない
        preset.apply(to: &document)
        #expect(document.frames.count == MotionPreset.frameCount, "もう一度選んでも増えない")
    }

    @Test func gifAndAPNGKeepFramesTimingAndTransparency() async throws {
        var (document, assets) = try CreativeFixtures.document(SampleArt.fish.raster(), canvas: 128)
        MotionPreset.bounce.apply(to: &document)
        var frames: [RasterFrame] = []
        for index in document.frames.indices { frames.append(RasterFrame(raster: try await StickerRenderer().render(document, frame: index, assets: assets), delay: document.frames[index].delay)) }
        for (data, ext) in [(try ImageEncoder.gif(frames, loopCount: 2), "gif"), (try ImageEncoder.apng(frames, loopCount: 2), "png")] {
            let info = try AssetLoader.inspect(StudioFixtures.write(data, ext: ext))
            #expect(info.delays.count == 12 && info.delays.allSatisfy { abs($0 - 0.08) < 0.011 } && info.loopCount == 2)
            let source = try #require(CGImageSourceCreateWithData(data as CFData, nil)), image = try #require(CGImageSourceCreateImageAtIndex(source, 5, nil))
            let raster = try Raster(image, width: 128, height: 128)
            #expect(raster.isClear(1, 1) && raster.pixel(64, 64)[3] == 255)
        }
    }
}

@MainActor @Suite struct TemplateLibraryTests {
    @Test func savesSearchesAndKeepsPhotosOut() throws {
        let suite = "library-tests-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: suite)), file = try Fixtures.temporaryDirectory().appending(path: "t.json")
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = TemplateHistory(defaults: defaults, file: file)
        var document = StickerEditDocument(frames: [EditFrame(asset: "a.png", width: 10, height: 10, contentHash: "")])
        document.outline.isEnabled = true
        document.layers += [.text(TextStyle(text: "もしもしテスト")), StickerLayer(content: .image(document.frames[0]))]
        try history.add(StickerTemplate(name: "電話", from: document))
        let copy = try history.duplicate(#require(StickerTemplate.find("ok")))
        try history.rename(copy.id, to: "了解")
        history.toggleFavorite(copy.id)
        let restored = TemplateHistory(defaults: defaults, file: file)
        #expect(restored.custom.map(\.name) == ["了解", "電話"] && restored.favoriteTemplates.map(\.name) == ["了解"])
        #expect(restored.search("もしもしテスト", in: nil).map(\.name) == ["電話"] && restored.search("", in: .mine).count == 2 && restored.search("もしもしテスト", in: .neon).isEmpty)
        #expect(restored.custom[1].look.layers.allSatisfy { $0.image == nil })
        try restored.delete(copy.id)
        #expect(restored.favoriteTemplates.isEmpty && TemplateHistory(defaults: defaults, file: file).custom.count == 1)
    }

    @Test func everyCategoryHasTemplates() {
        for category in TemplateCategory.allCases where category != .mine { #expect(StickerTemplate.all.contains { $0.category == category }) }
    }

    /// 選び直しても大きさがずれず、足した画像は残る。
    @Test func reapplyingIsStable() async throws {
        var (document, assets) = try CreativeFixtures.document(SampleArt.cat.raster())
        document.layers.append(StickerLayer(content: .image(document.frames[0]), scale: 0.3))
        let renderer = StickerRenderer(), ok = try #require(StickerTemplate.find("ok"))
        let once = try await renderer.restyled(document, with: ok, assets: assets), twice = try await renderer.restyled(once, with: ok, assets: assets)
        #expect(once.canvas == twice.canvas && once.layers.count == twice.layers.count && twice.layers.count { $0.image != nil } == 1)
        #expect(Set(twice.layers.map(\.id)).count == twice.layers.count)
    }

    @Test func appliesToSeveralStickers() async throws {
        let stack = try TestStack(client: FakeLINEClient.still(count: 1)), studio = StudioRepository(library: stack.library)
        let pack = try await studio.createPack(title: "自作", author: "作者")
        _ = try await studio.addImages([StudioFixtures.write(StudioFixtures.disc(), type: .png), StudioFixtures.write(StudioFixtures.quadrants(), type: .png)], to: pack)
        let located = try #require(try await stack.library.loadPacks().first { $0.id == pack.id }), ids = located.pack.stickers.map(\.id)
        let result = try await studio.apply(#require(StickerTemplate.find("thanks")), to: ids + ["missing"], in: located)
        #expect(result.failed == 1)
        for id in ids { #expect(try await studio.load(id, in: result.pack).document.layers.contains { $0.text?.text == "ありがとう" }) }
    }
}

@MainActor @Suite struct LayerEditingTests {
    private func open() async throws -> StickerEditorModel {
        let stack = try TestStack(client: FakeLINEClient.still(count: 1)), studio = StudioRepository(library: stack.library)
        var pack = try await studio.createPack(title: "自作", author: "作者")
        _ = try await studio.addImages([StudioFixtures.write(StudioFixtures.disc(), type: .png)], to: pack)
        pack = try #require(try await stack.library.loadPacks().first { $0.id == pack.id })
        let model = StickerEditorModel(pack: pack, stickerID: pack.pack.stickers[0].id, studio: studio)
        await model.load()
        return model
    }

    /// 見本の絵のまま作ったスタンプを開く。
    private func openSample(_ template: StickerTemplate) async throws -> StickerEditorModel {
        let stack = try TestStack(client: FakeLINEClient.still(count: 1)), studio = StudioRepository(library: stack.library)
        var pack = try await studio.createPack(title: "自作", author: "作者")
        let art = try StudioAsset.art(template.art).file()
        defer { ImagePicking.discard([art]) }
        _ = try await studio.addImages([art], to: pack, template: template, isSample: true)
        pack = try #require(try await stack.library.loadPacks().first { $0.id == pack.id })
        let model = StickerEditorModel(pack: pack, stickerID: pack.pack.stickers[0].id, studio: studio)
        await model.load()
        return model
    }

    /// 透明な背景の、端に寄った小さな円。
    private func smallDisc() throws -> URL {
        try StudioFixtures.write(Raster(size: CGSize(width: 400, height: 300)) { context in
            context.setFillColor(CGColor(srgbRed: 0.1, green: 0.4, blue: 0.9, alpha: 1))
            context.fillEllipse(in: CGRect(x: 20, y: 30, width: 90, height: 90))
        }, type: .png)
    }

    /// 主役の絵の、キャンバスの上で見えている範囲。
    private func visible(_ model: StickerEditorModel) async throws -> CGRect {
        var document = model.document
        document.layers = [.subject]
        document.canvas.margin += document.outline.isEnabled ? document.outline.width : 0 // 縁取りを外しても、絵の大きさと位置は変えない。
        (document.outline.isEnabled, document.shadow.isEnabled) = (false, false)
        return try #require(try await model.renderer.render(document, frame: 0, assets: model.assets).visibleBounds)
    }

    /// 見本の絵を入れ替えると、同じ場所に収まり、言葉と縁取りは残る。1度の取り消しで戻る。
    @Test(arguments: ["thanks", "bounce"]) func swappingTheSampleKeepsTheTemplate(_ id: String) async throws {
        let model = try await openSample(#require(StickerTemplate.find(id))), before = model.document
        #expect(model.canSwap(.subject))
        let old = try await visible(model)
        model.pickSwap(StickerLayer.subjectID, from: .photos)
        await model.swapImage(with: try smallDisc())
        #expect(model.errorMessage == nil && model.cutoutFailure == nil)
        let new = try await visible(model)
        #expect(abs(new.midX - old.midX) < 8 && abs(new.midY - old.midY) < 8, "\(old) → \(new)")
        #expect(new.width < old.width + 8 && new.height < old.height + 8 && max(new.width / old.width, new.height / old.height) > 0.93, "\(old) → \(new)")
        let after = model.document
        #expect(after.layers == before.layers && after.outline == before.outline && after.shadow == before.shadow)
        #expect(after.frames.map(\.motion) == before.frames.map(\.motion) && after.frameDelays == before.frameDelays)
        #expect(after.sample == nil && after.frames.allSatisfy { $0.asset != before.frames[0].asset })
        model.undo()
        #expect(model.document.hasSameContent(as: before))
        model.redo()
        let saved = try #require(await model.save()), reopened = StickerEditorModel(pack: saved, stickerID: model.stickerID, studio: model.studio)
        await reopened.load()
        #expect(reopened.document.hasSameContent(as: after))
    }

    /// 背景のある写真は切り抜いて、同じ場所に収める。自動の切り抜きは、シミュレーターでは使えない。
    @Test func swappingAPhotoCutsOutTheSubject() async throws {
        let model = try await openSample(#require(StickerTemplate.find("thanks"))), old = try await visible(model), art = try SampleArt.dog.raster().cgImage()
        let photo = try StudioFixtures.write(Raster(size: CGSize(width: 1_200, height: 900)) { context in
            context.setFillColor(CGColor(srgbRed: 0.55, green: 0.75, blue: 0.6, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 1_200, height: 900))
            context.drawUpright(art, in: CGRect(x: 550, y: 250, width: 560, height: 560))
        }, type: .png)
        model.pickSwap(StickerLayer.subjectID, from: .photos)
        await model.swapImage(with: photo)
        #expect(model.errorMessage == nil && model.document.frames[0].width == 1_200)
        #if targetEnvironment(simulator)
        #expect((model.cutoutFailure == nil) == model.document.frames[0].background.isEnabled, "切り抜けなければ、そのことを伝える")
        #else
        #expect(model.cutoutFailure == nil && !model.document.frames[0].background.activeMasks.isEmpty)
        let new = try await visible(model)
        #expect(abs(new.midX - old.midX) < 10 && abs(new.midY - old.midY) < 10 && max(new.width / old.width, new.height / old.height) > 0.9, "\(old) → \(new)")
        #endif
    }

    /// 切り抜かないテンプレートでは、写真をそのまま同じ枠に入れる。
    @Test func swappingAPhotoTemplateKeepsThePhotoWhole() async throws {
        let model = try await openSample(#require(StickerTemplate.all.first { !$0.cutsOutSubject && $0.motion == nil })), canvas = model.document.canvas
        model.pickSwap(StickerLayer.subjectID, from: .files)
        await model.swapImage(with: try StudioFixtures.write(StudioFixtures.quadrants(), type: .png))
        #expect(model.errorMessage == nil && model.document.canvas == canvas && model.document.frames[0].width == 200 && model.document.frames[0].background.masks.isEmpty)
    }

    /// 重ねた画像を入れ替えても、主役とほかのレイヤーは変わらない。
    @Test func swappingALayerTouchesOnlyThatLayer() async throws {
        let model = try await open()
        await model.add(.art(.cat))
        let layer = try #require(model.selectedLayer), subject = model.document.frames
        #expect(model.canSwap(layer))
        await model.swapImage(with: try smallDisc())
        let new = try #require(model.selectedLayer)
        #expect(new.id == layer.id && new.position == layer.position && new.scale == layer.scale && new.image?.asset != layer.image?.asset && model.document.frames == subject)
        model.edit { $0.updateLayer(layer.id) { $0.isLocked = true } }
        #expect(try !model.canSwap(#require(model.selectedLayer)))
    }

    @Test func layersCanBeArrangedGroupedAndUndone() async throws {
        let model = try await open()
        await model.add(.shape(.heart)); let heart = try #require(model.selectedLayerID)
        model.addText("A"); let text = try #require(model.selectedLayerID)
        #expect(model.document.layers.map(\.id) == [StickerLayer.subjectID, heart, text])
        model.groupWithBelow(text)
        #expect(Set(model.transformTargets(text)) == [heart, text])
        model.ungroup(text)
        #expect(model.transformTargets(text) == [text])
        model.moveLayers(from: [0], to: 3) // 一覧のいちばん上から、いちばん下へ
        #expect(model.document.layers.map(\.id) == [text, StickerLayer.subjectID, heart])
        model.duplicateLayer(heart)
        #expect(model.document.layers.count == 4)
        model.edit { $0.updateLayer(heart) { $0.isLocked = true } }
        model.removeLayer(heart); model.removeLayer(StickerLayer.subjectID)
        #expect(model.document.layers.count == 4, "ロックしたものと主役は消さない")
        while model.canUndo { model.undo() }
        #expect(model.document.layers == [.subject] && !model.hasUnsavedChanges)
    }

    /// 画像のレイヤーを選ぶと、切り取りと切り抜きはそのレイヤーだけに効く。保存しても残る。
    @Test func imageLayerEditsStayOnThatLayer() async throws {
        let model = try await open()
        await model.add(.art(.cat))
        #expect(model.errorMessage == nil && model.imageLayerID != nil)
        model.editCrop { $0.rotateClockwise() }
        #expect(model.document.frames[0].crop.isIdentity && model.frame.crop.quarterTurns == 1)
        await model.applyLasso((0..<20).map { let a = Double($0) / 20 * 2 * .pi; return CGPoint(x: 0.5 + cos(a) * 0.4, y: 0.5 + sin(a) * 0.4) })
        #expect(model.frame.background.isEnabled && !model.document.frames[0].background.isEnabled)
        model.adjustments.wrappedValue.exposure = 0.3
        #expect(model.document.adjustments == .init() && model.selectedLayer?.adjustments.exposure == 0.3)
        await model.selectColorRange(at: CGPoint(x: 0.5, y: 0.5))
        #expect(model.mask?.file != nil)
        let saved = try #require(await model.save())
        let reopened = StickerEditorModel(pack: saved, stickerID: model.stickerID, studio: model.studio)
        await reopened.load()
        #expect(reopened.document.hasSameContent(as: model.document))
        for file in reopened.document.referencedFiles { #expect(FileManager.default.fileExists(atPath: reopened.assets.appending(path: file).path)) }
    }

    @Test func motionTemplateAndExport() async throws {
        let model = try await open()
        await model.apply(try #require(StickerTemplate.find("bounce")))
        #expect(model.document.isAnimated && model.hasMotion)
        #expect(try #require(await model.exportFile(.gif)).starts(with: Data("GIF8".utf8)))
        model.removeMotion()
        #expect(!model.document.isAnimated && !model.hasMotion)
        #expect(try #require(await model.exportFile(.png)).starts(with: [0x89, 0x50]))
    }
}
