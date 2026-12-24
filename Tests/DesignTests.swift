import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import UniversalStickerManager

/// 画面の並べ方、テンプレート、パックの色合いのテスト。
@Suite struct LayoutTests {
    @Test func mosaicFramesDoNotOverlap() {
        for count in 0...9 {
            let frames = MosaicLayout.frames(count: count, width: 380, spacing: 12)
            #expect(frames.count == count)
            for (index, frame) in frames.enumerated() {
                #expect(frame.minX >= 0 && frame.maxX <= 380.01)
                for other in frames.dropFirst(index + 1) { #expect(frame.insetBy(dx: 0.1, dy: 0.1).intersects(other) == false) }
            }
        }
        #expect(MosaicLayout.frames(count: 1, width: 380, spacing: 12)[0].width > 240)
    }

    @Test func movesItems() {
        let items = [1, 2, 3, 4]
        #expect(items.moving([4], before: 1) == [4, 1, 2, 3])
        #expect(items.moving([1], before: nil) == [2, 3, 4, 1])
        #expect(items.moving([1, 3], before: 4) == [2, 1, 3, 4])
        #expect(items.moving([2], before: 2) == items)
        #expect(items.shifting(2, by: 1) == [1, 3, 2, 4])
        #expect(items.shifting(1, by: -1) == items)
        #expect(items.shifting(4, by: 1) == items)
        #expect(items.shifting(9, by: 1) == items)
    }

    @Test func packToneFollowsTheImage() throws {
        func tone(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) throws -> Double? {
            let raster = try Raster(size: CGSize(width: 64, height: 64)) {
                $0.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1))
                $0.fill(CGRect(x: 8, y: 8, width: 48, height: 48))
            }
            return PackTone.measure(try StudioFixtures.write(raster, type: .png)).hue
        }
        #expect(abs(try #require(try tone(0.1, 0.8, 0.1)) - 1.0 / 3) < 0.05)
        #expect(abs(try #require(try tone(0.1, 0.2, 0.9)) - 0.65) < 0.06)
        #expect(try tone(0.5, 0.5, 0.5) == nil)
        #expect(PackTone.measure(URL(filePath: "/nonexistent.png")).hue == nil)
    }
}

@MainActor @Suite struct TemplateTests {
    /// 1つずつ別のテストにすると、同時に動いてメモリを使い切る。8組に分け、組の中では順に描く。
    @Test(arguments: 0..<8) func everyTemplateRenders(_ part: Int) async throws {
        for (index, template) in StickerTemplate.all.enumerated() where index % 8 == part { try await render(template) }
    }

    private func render(_ template: StickerTemplate) async throws {
        let url = try StudioFixtures.write(template.art.raster(), type: .png)
        var document = StickerEditDocument(frames: [EditFrame(asset: url.lastPathComponent, width: SampleArt.side, height: SampleArt.side, contentHash: "")])
        let renderer = StickerRenderer(), assets = url.deletingLastPathComponent()
        let before = try await renderer.render(document, frame: 0, assets: assets)
        template.apply(to: &document)
        let after = try await renderer.render(document, frame: 0, assets: assets)
        #expect(after.width == document.canvas.width && after.height == document.canvas.height, "\(template.id)")
        #expect(after.pixels != before.pixels, "\(template.id)")
        #expect(after.isClear(1, 1), "見本の背景の色は、スタンプに含めない")
        #expect(document.frames[0].asset == url.lastPathComponent)
        // 文字や図形が、どのコマでも端で切れない。光の薄い裾は、切れても目立たない。
        for index in document.frames.indices {
            let image = index == 0 ? after : try await renderer.render(document, frame: index, assets: assets), last = image.width - 1
            let cut = (0...last).filter { max(image.pixel($0, 0)[3], image.pixel($0, last)[3], image.pixel(0, $0)[3], image.pixel(last, $0)[3]) > 24 }.count
            #expect(cut == 0, "\(template.id) \(index + 1)コマ目")
        }
    }

    /// 一覧の書き間違いで、テンプレートが消えたり絵が欠けたりしない。
    @Test func everyListedRowBecomesATemplate() {
        let arts = Set(SampleArt.allCases)
        for ((category, rows), made) in zip(PhraseList.all, StickerTemplate.listed) { #expect(made.count == rows.split(separator: "\n").count, "\(category)") }
        #expect(StickerTemplate.all.allSatisfy { arts.contains($0.art) || $0.art.rawValue.hasPrefix("ps-sample") || $0.art.rawValue.hasPrefix("ps-model-") } && StickerTemplate.all.count == 938)
    }

    @Test func idsAreUnique() { #expect(Set(StickerTemplate.all.map(\.id)).count == StickerTemplate.all.count) }

    @Test func historyIsLimitedAndPersists() throws {
        let suite = "template-tests-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = TemplateHistory(defaults: defaults), ids = StickerTemplate.all.map(\.id)
        for id in ids { history.use(id) }
        history.use(ids[5])
        history.toggleFavorite(ids[1]); history.toggleFavorite(ids[2]); history.toggleFavorite(ids[1])
        let restored = TemplateHistory(defaults: defaults)
        #expect(restored.recent.count == TemplateHistory.recentLimit)
        #expect(restored.recent.first == ids[5])
        #expect(Set(restored.recent).count == restored.recent.count)
        #expect(restored.favoriteTemplates.map(\.id) == [ids[2]])
    }
}

/// ホームのカードと、言葉の差し替え。
@MainActor @Suite struct HomeCollectionTests {
    private func today(_ month: Int, _ day: Int, _ hour: Int) throws -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return StickerCollection.today(try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))), calendar: calendar)
    }

    @Test func followsSeasonAndTime() throws {
        let eve = try today(12, 24, 8)
        #expect(eve[0] == "xmas" && eve[1].hasPrefix("set-") && eve[2] == "morning")
        #expect(try today(12, 24, 9) == today(12, 24, 8))
        #expect(try today(6, 3, 23).first == "night")
        #expect(try today(6, 3, 8) != today(6, 4, 8))
        for month in 1...12 { for day in [1, 10, 14, 15, 25, 28] { for hour in 0..<24 { let ids = try today(month, day, hour); #expect(ids.count == 5 && Set(ids).count == 5 && ids.allSatisfy { StickerCollection.find($0) != nil }) } } }
    }

    @Test func everyCollectionIsComplete() {
        #expect(Set(StickerCollection.ids).count == StickerCollection.ids.count)
        for collection in StickerCollection.ids.compactMap(StickerCollection.find) {
            #expect(collection.stickers.count == 6 && collection.companions.count == 5, "\(collection.id)")
            #expect(!collection.companions.map(\.art).contains(collection.stickers[0].art) && collection.ink == .white, "\(collection.id)")
            #expect(Set(collection.stickers.map(\.id)).count == 6, "\(collection.id)")
        }
    }

    @Test(arguments: 0..<8) func anyWordsFit(_ part: Int) async throws {
        for (index, template) in StickerTemplate.all.filter(\.takesWords).enumerated() where index % 8 == part { try await fit(template) }
    }

    private func fit(_ template: StickerTemplate) async throws {
        let url = try StudioFixtures.write(template.art.raster(), type: .png), renderer = StickerRenderer()
        #expect(template.saying("") == template)
        for words in ["あ", "おつかれさまでした", "Happy Birthday to you"] {
            let changed = template.saying(words)
            #expect(changed.texts.map { $0.replacing("\n", with: "") }.contains(words) && changed.texts.count == template.texts.count && changed.look.layers.count == template.look.layers.count, "\(template.id) \(words)")
            var document = StickerEditDocument(frames: [EditFrame(asset: url.lastPathComponent, width: SampleArt.side, height: SampleArt.side, contentHash: "")])
            changed.apply(to: &document)
            for index in document.frames.indices {
                let image = try await renderer.render(document, frame: index, assets: url.deletingLastPathComponent()), last = image.width - 1
                #expect(!(0...last).contains { max(image.pixel($0, 0)[3], image.pixel($0, last)[3], image.pixel(0, $0)[3], image.pixel(last, $0)[3]) > 24 }, "\(template.id) \(words) \(index)")
            }
        }
    }
}

/// 言葉とポーズの24種類と、その素材。
@MainActor @Suite struct StickerSetTests {
    @Test func everySetIsComplete() {
        #expect(StickerSet.all.count == 10 && Set(StickerSet.all.map(\.id)).count == 10)
        for set in StickerSet.all {
            #expect(Set(set.rows.map(\.pose)).count == 24 && set.rows.count == 24, "\(set.id)")
            let collection = StickerCollection(set)
            #expect(collection.stickers.count == 24 && collection.stickers.allSatisfy { $0.pose != nil && $0.art.rawValue.hasPrefix("ps-sample") } && collection.ink == .white, "\(set.id)")
            #expect(collection.companions.count == 5 && !collection.companions.map(\.pose).contains(collection.stickers[0].pose), "\(set.id)")
        }
    }

    /// 体の絵がそろっていて、素材の一覧には出てこない。
    @Test(arguments: StickerPose.allCases) func everyPoseHasItsBody(_ pose: StickerPose) throws {
        #expect(PoseSlot.all[pose] != nil)
        for art in [pose.back, pose.front, pose.slot.wear].compactMap(\.self) {
            #expect(art.isPosePart && !SampleArt.allCases.contains(art))
            #expect(try art.raster(side: 64).pixels.contains { $0 != 0 }, "\(art.rawValue)")
        }
    }

    /// 服と手の色が、選んだとおりに変わる。
    @Test func bodyTakesTheChosenColors() throws {
        let palette = StickerPalette(clothes: .red, skin: .hex(0x8D5A3B))
        func has(_ hex: UInt32, _ raster: Raster) -> Bool {
            stride(from: 0, to: raster.pixels.count, by: 4).contains { i in raster.pixels[i + 3] == 255 && [16, 8, 0].enumerated().allSatisfy { abs(Int(raster.pixels[i + $0.offset]) - Int(hex >> $0.element & 0xFF)) < 3 } }
        }
        func body(_ palette: StickerPalette?) throws -> Raster { let draw = try StickerPose.hi.back.artist(palette); return try Raster(size: CGSize(width: 512, height: 512)) { draw($0) } }
        let plain = try body(nil), dyed = try body(palette)
        #expect(has(0x6FB4F1, plain) && has(0xFFE4D1, plain) && !has(StickerPalette.Clothes.red.hex, plain))
        #expect(has(StickerPalette.Clothes.red.hex, dyed) && has(0x8D5A3B, dyed) && !has(0x6FB4F1, dyed) && !has(0xFFE4D1, dyed))
    }

    /// 縦長でも横長でも、傾いた体でも、あごが首の位置に来る。目の小物は目に重なる。
    @Test(arguments: StickerPose.allCases, [CGSize(width: 300, height: 420), CGSize(width: 900, height: 400)]) func chinMeetsTheNeck(_ pose: StickerPose, _ size: CGSize) throws {
        let template = StickerTemplate.posed(pose, id: "", name: "", scale: 0.8, shift: -0.1)
        var frame = EditFrame(asset: "", width: 2_000, height: 1_500, contentHash: "")
        frame.crop.rect = CGRect(x: 0.2, y: 0.1, width: size.width / 2_000, height: size.height / 1_500)
        var document = StickerEditDocument(frames: [frame])
        let head = PoseHead(frame: frame, eyes: [CGPoint(x: 0.25, y: 0.2), CGPoint(x: 0.3, y: 0.2)], tone: .hex(0x123456))
        template.apply(to: &document, head: head, clothes: .green)
        let slot = pose.slot, turn = slot.angle * .pi / 180, geometry = StickerGeometry(document, frame: frame)
        let chin = geometry.canvasPoint(fromSource: CGPoint(x: frame.crop.rect.midX, y: frame.crop.rect.maxY))
        let neck = CGPoint(x: slot.x - PoseSlot.chin * slot.scale * sin(turn), y: slot.y + PoseSlot.chin * slot.scale * cos(turn))
        #expect(abs(chin.x - (256 + (neck.x - 256) * 0.8)) < 0.5 && abs(chin.y - (256 + (neck.y - 256) * 0.8 - 51.2)) < 0.5, "\(chin)")
        #expect(document.poseLayers.allSatisfy { $0.palette == StickerPalette(clothes: .green, skin: .hex(0x123456)) })
        if let wear = document.layers.first(where: { $0.art?.isWear == true }) {
            let left = geometry.canvasPoint(fromSource: head.eyes[0]), right = geometry.canvasPoint(fromSource: head.eyes[1])
            #expect(wear.isVisible && abs(wear.position.x * 512 - (left.x + right.x) / 2) < 0.5 && abs(wear.position.y * 512 - (left.y + right.y) / 2) < 0.5 && abs(wear.rotation - slot.angle) < 0.1)
            document.dress(PoseHead(frame: frame))
            #expect(document.layers.first { $0.id == wear.id }?.isVisible == false, "目の場所が分からなければ、重ねない")
        }
    }

    @Test func artLayerSurvivesSaving() throws {
        let layer = StickerLayer(content: .art("fx-hearts"), scale: 0.5)
        #expect(try JSONDecoder().decode(StickerLayer.self, from: JSONEncoder().encode(layer)) == layer)
    }

    @Test func paletteSurvivesSaving() throws {
        var layer = StickerLayer(content: .art(StickerPose.hi.back))
        layer.palette = StickerPalette(clothes: .pink, skin: .hex(0xAA8866))
        #expect(try JSONDecoder().decode(StickerLayer.self, from: JSONEncoder().encode(layer)) == layer)
    }
}

/// 写真から頭だけを切り抜く処理。
@Suite struct HeadFinderTests {
    /// 体の上に頭がある、人の形。
    private func person(_ side: Int = 400) throws -> MaskImage {
        try MaskImage(width: side, height: side) { context in
            context.setFillColor(gray: 1, alpha: 1)
            context.fillEllipse(in: CGRect(x: 140, y: 40, width: 120, height: 150))
            context.fill(CGRect(x: 175, y: 170, width: 50, height: 60))
            context.fill(CGRect(x: 80, y: 220, width: 240, height: 180))
        }
    }
    private func photo() throws -> CGImage {
        try Raster(size: CGSize(width: 400, height: 400)) { context in
            context.setFillColor(CGColor(srgbRed: 0.9, green: 0.7, blue: 0.5, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
        }.cgImage()
    }

    @Test func dropsTheBody() throws {
        let pose = HeadFinder.Pose(center: CGPoint(x: 200, y: 130), width: 96, height: 100, eyes: [CGPoint(x: 180, y: 120), CGPoint(x: 220, y: 120)])
        let head = try #require(HeadFinder.heads(in: photo(), poses: [pose], subjects: [person()]).first)
        let kept = { (x: Int, y: Int) in head.mask.pixels[y * 400 + x] > 128 }
        #expect(kept(200, 60) && kept(200, 130) && kept(200, 172), "髪の上から、あごまで残す")
        #expect(!kept(200, 215) && !kept(100, 300) && !kept(200, 300), "首から下は残さない")
        #expect(head.crop.angle == 0 && head.crop.rect.maxY < 0.5 && head.eyes == [CGPoint(x: 0.45, y: 0.3), CGPoint(x: 0.55, y: 0.3)])
        #expect(abs(head.tone.red - 0.94) < 0.06 && head.tone.red > head.tone.green && head.tone.green > head.tone.blue)
    }

    /// 傾いた顔は、まっすぐに直す。
    @Test func straightensATiltedHead() throws {
        let tilt = 0.4, center = CGPoint(x: 200, y: 200)
        let mask = try MaskImage(width: 400, height: 400) { context in
            context.setFillColor(gray: 1, alpha: 1)
            context.translateBy(x: center.x, y: center.y); context.rotate(by: tilt)
            context.fillEllipse(in: CGRect(x: -50, y: -90, width: 100, height: 180))
        }
        let crop = try #require(HeadFinder.crop(mask, tilt: tilt))
        #expect(abs(crop.angle + tilt * 180 / .pi) < 0.01)
        #expect(abs(crop.rect.width * 400 - 100) < 12 && abs(crop.rect.height * 400 - 180) < 12, "\(crop.rect)")
        #expect(HeadFinder.crop(mask, tilt: 0.02)?.angle == 0)
    }

    @Test func usesTheWholeSubjectWithoutAFace() throws {
        let mask = try person(), heads = try HeadFinder.heads(in: photo(), poses: [], subjects: [mask])
        #expect(heads.count == 1 && heads[0].mask == mask && heads[0].eyes.isEmpty)
        #expect(throws: SubjectDetectionError.self) { try HeadFinder.heads(in: photo(), poses: [], subjects: []) }
    }

    /// 隣の人は混ざらない。
    @Test func keepsNeighboursApart() throws {
        let people = try [CGRect(x: 60, y: 100, width: 120, height: 200), CGRect(x: 180, y: 100, width: 120, height: 200)].map { rect in
            try MaskImage(width: 400, height: 400) { $0.setFillColor(gray: 1, alpha: 1); $0.fillEllipse(in: rect) }
        }
        let poses = [120.0, 240].map { HeadFinder.Pose(center: CGPoint(x: $0, y: 200), width: 90, height: 100) }
        let heads = try HeadFinder.heads(in: photo(), poses: poses, subjects: people)
        #expect(heads.count == 2 && heads[0].crop.rect.maxX < 0.47 && heads[1].crop.rect.minX > 0.43)
    }

    @Test func measuresPetsByEyesAndNose() throws {
        let pose = try #require(HeadFinder.pet(eyes: (CGPoint(x: 100, y: 100), CGPoint(x: 140, y: 100)), nose: CGPoint(x: 120, y: 130), ears: [CGPoint(x: 70, y: 40), CGPoint(x: 170, y: 40)]))
        let region = pose.region
        for point in [CGPoint(x: 100, y: 100), CGPoint(x: 120, y: 130), CGPoint(x: 80, y: 50), CGPoint(x: 160, y: 50)] { #expect(region.contains(point), "\(point)") }
        #expect(!region.contains(CGPoint(x: 120, y: 200)) && pose.isPet && pose.eyes.count == 2)
        #expect(HeadFinder.pet(eyes: (.zero, .zero), nose: .zero, ears: []) == nil)
    }
}

/// 選べるアイコンは、ビルドに入っていて、見本もある。
@Suite @MainActor struct AppIconTests {
    @Test func everyIconIsBundled() throws {
        let icons = try #require(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let alternates = try #require(icons["CFBundleAlternateIcons"] as? [String: Any])
        #expect(Set(alternates.keys) == Set(AppIcon.allCases.compactMap(\.alternateName)))
        for icon in AppIcon.allCases { #expect(UIImage(named: icon.preview) != nil, "\(icon.preview)がない") }
        #expect(AppIcon.colors + AppIcon.designs == AppIcon.allCases)
    }
}
