import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Testing
import UIKit
@testable import UniversalStickerManager

/// 押すだけで使えるもの（書体、文字の飾り、図形、素材、動き）。
@Suite struct EasyToolsTests {
    @Test(arguments: TextRenderer.bundled) func bundledFontIsInstalledWithLicense(_ choice: TextRenderer.FontChoice) throws {
        let font = try #require(UIFont(name: choice.name, size: 40))
        #expect(font.fontName == choice.name && TextRenderer.fonts.contains(choice))
        let file = "OFL-" + choice.name.replacing("-Regular", with: "")
        let license = try String(contentsOf: #require(Bundle.main.url(forResource: file, withExtension: "txt")), encoding: .utf8)
        #expect(license.contains("SIL OPEN FONT LICENSE"))
        // 名前の付いた文字は、代わりのフォントではなく、その書体で描く。
        let sample = choice.name.hasPrefix("Bangers") ? "ABC" : "あいう"
        var glyphs = [CGGlyph](repeating: 0, count: 3)
        #expect(CTFontGetGlyphsForCharacters(font as CTFont, Array(sample.utf16), &glyphs, 3))
    }

    /// 分類の境目として説明している「漢字まで使える」書体。
    @Test func firstTwelveFontsHaveKanji() throws {
        for choice in TextRenderer.bundled.prefix(12) {
            var glyphs = [CGGlyph](repeating: 0, count: 5)
            #expect(CTFontGetGlyphsForCharacters(try #require(UIFont(name: choice.name, size: 40)) as CTFont, Array("猫疲感謝草".utf16), &glyphs, 5), "\(choice.name)")
        }
    }

    @Test(arguments: TextPreset.all) func presetKeepsWordsAndDraws(_ preset: TextPreset) throws {
        var layer = StickerLayer.text(TextStyle(text: "感謝！", size: 0.2, alignment: .leading, lineSpacing: 0.3), at: CGPoint(x: 0.3, y: 0.4))
        layer.rotation = 12
        preset.apply(to: &layer)
        let text = try #require(layer.text)
        #expect(text.text == "感謝！" && text.size == 0.2 && text.alignment == .leading && text.lineSpacing == 0.3 && layer.rotation == 12 && layer.position == CGPoint(x: 0.3, y: 0.4))
        #expect(preset.matches(layer) && TextPreset.all.filter { $0.matches(layer) }.count == 1)
        #expect(text.fontName.isEmpty || UIFont(name: text.fontName, size: 12) != nil)
        let sample = try preset.sample(), raster = try Raster(sample, width: sample.width, height: sample.height)
        #expect(raster.isClear(1, 1) && raster.pixels.contains { $0 != 0 })
    }

    @Test func presetIDsAreUnique() { #expect(Set(TextPreset.all.map(\.id)).count == TextPreset.all.count) }

    @Test(arguments: ShapeStyle.Kind.allCases.filter { $0 != .freeform }) func shapeStaysInItsBox(_ kind: ShapeStyle.Kind) throws {
        let size = CGSize(width: 200, height: 160), box = LayerArtist.path(kind.initial, size: size).boundingBoxOfPath
        #expect(box.width > 120 && box.height > 100)
        #expect(CGRect(x: -101, y: -81, width: 202, height: 162).contains(box))
        let saved = try JSONDecoder().decode(ShapeStyle.self, from: JSONEncoder().encode(kind.initial))
        #expect(saved == kind.initial)
    }

    @Test(arguments: StudioAsset.all) func assetBecomesATransparentImage(_ asset: StudioAsset) throws {
        let file = try asset.file()
        defer { ImagePicking.discard([file]) }
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil)), image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let raster = try Raster(image, width: 128, height: 128)
        #expect(raster.isClear(0, 0) && raster.isClear(127, 127) && raster.pixels.contains { $0 == 255 })
        #expect(!asset.displayName.isEmpty)
    }

    /// 一覧、SVG、コードで描いた絵が、過不足なくそろっている。
    @Test func everyArtIsListed() throws {
        let all = SampleArt.allCases, files = (Bundle.main.urls(forResourcesWithExtension: "svg", subdirectory: nil) ?? []).map { $0.deletingPathExtension().lastPathComponent }
        #expect(all.count == 441 && Set(all).count == all.count && Set(all.map(\.displayName)).count == all.count)
        let parts = StickerPose.allCases.flatMap { [$0.back, $0.front, $0.slot.wear].compactMap(\.self) } + Set(StickerTemplate.all.map(\.art).filter { $0.rawValue.hasPrefix("ps-") })
        #expect(Set(files) == Set((all + parts).filter { DrawnArt(rawValue: $0.rawValue) == nil }.map { "art-\($0.rawValue)" }))
        for group in SampleArt.Group.allCases { #expect(SampleArt.all(in: group).count >= 20, "\(group)") }
    }

    /// 端に触れる絵は、縁取りが切れる。
    @Test func artStaysInsideItsMargin() throws {
        for art in SampleArt.allCases {
            let raster = try art.raster(side: 128)
            #expect(!(0..<128).contains { raster.pixel($0, 0)[3] > 0 || raster.pixel($0, 127)[3] > 0 || raster.pixel(0, $0)[3] > 0 || raster.pixel(127, $0)[3] > 0 }, "\(art.rawValue)")
        }
    }

    @Test func brokenSVGIsRejected() {
        for text in ["", "<svg/>", "<svg><path d=\"M0 0 X9\" fill=\"#000000\"/></svg>", "<svg><path d=\"M0 0 L9 9\" fill=\"red\"/></svg>", "<svg><image/></svg>"] {
            #expect(throws: (any Error).self) { try VectorArt(svg: Data(text.utf8)) }
        }
        #expect(throws: (any Error).self) { try SampleArt(rawValue: "nothing").raster() }
    }

    /// 前の版で保存した名前も、そのまま読める。
    @Test func artKeepsItsSavedName() throws {
        #expect(try JSONDecoder().decode([SampleArt].self, from: Data(#"["cat","santa"]"#.utf8)) == [.cat, "santa"])
        #expect(try String(decoding: JSONEncoder().encode([SampleArt.cat]), as: UTF8.self) == #"["cat"]"#)
    }

    /// はみ出して切れないよう、どのコマも元の大きさより拡大しない。
    @Test(arguments: MotionPreset.allCases) func motionIsSmoothBetweenFrames(_ preset: MotionPreset) {
        let count = MotionPreset.frameCount, frames = (0..<count).map { preset.motion($0, of: count, strength: 1) }
        for i in 0..<count {
            let (a, b) = (frames[i], frames[(i + 1) % count])
            #expect(hypot(b.x - a.x, b.y - a.y) < 0.12 && abs(b.scale - a.scale) < 0.2)
        }
        #expect(Set(frames).count > 3)
    }
}

extension TextRenderer.FontChoice: @retroactive CustomTestStringConvertible { public var testDescription: String { name } }
