import ImageIO
import ImagePlayground
import SwiftUI
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import UniversalStickerManager

/// ジェン文字を、画像としても、文章の中の絵としても使えるか。
@MainActor @Suite struct GenmojiTests {
    /// システムが渡すものと同じ形式の、赤い丸の中に青い四角がある絵。
    static func glyph(_ name: String = "赤い丸", id: String = "test", red: CGFloat = 1) throws -> NSAdaptiveImageGlyph {
        let data = NSMutableData(), sizes = [40, 64, 96, 160, 320]
        let target = try #require(CGImageDestinationCreateWithData(data, NSAdaptiveImageGlyph.contentType.identifier as CFString, sizes.count, nil))
        for side in sizes {
            let s = CGFloat(side)
            let picture = try Raster(size: CGSize(width: s, height: s)) { context in
                context.setFillColor(CGColor(red: red, green: 0, blue: 0, alpha: 1))
                context.fillEllipse(in: CGRect(x: 0, y: 0, width: s, height: s))
                context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
                context.fill(CGRect(x: s * 0.3, y: s * 0.3, width: s * 0.4, height: s * 0.4))
            }.cgImage()
            CGImageDestinationAddImage(target, picture, [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFDocumentName: id, kCGImagePropertyTIFFImageDescription: name]] as CFDictionary)
        }
        #expect(CGImageDestinationFinalize(target))
        return NSAdaptiveImageGlyph(imageContent: data as Data)
    }

    private static func style(_ letters: String = "あ＠い", _ change: (inout TextStyle) -> Void = { _ in }) throws -> TextStyle {
        let glyph = try glyph(), mark = try #require(TextStyle.mark(0))
        var style = TextStyle(text: letters.replacing("＠", with: String(mark)), pictures: [InlinePicture(data: glyph.imageContent, name: glyph.contentDescription)], size: 0.25)
        change(&style)
        return style
    }

    private static func render(_ style: TextStyle) async throws -> Raster {
        var (document, assets) = try CreativeFixtures.document(Raster(size: CGSize(width: 300, height: 300)) { _ in })
        document.layers = [.subject, StickerLayer(content: .text(style))]
        return try await StickerRenderer().render(document, frame: 0, assets: assets)
    }

    private static func count(_ raster: Raster, _ matches: (Int, Int, Int) -> Bool) -> Int {
        let pixels = raster.pixels
        var total = 0
        for index in stride(from: 0, to: pixels.count, by: 4) where pixels[index + 3] > 250 {
            if matches(Int(pixels[index]), Int(pixels[index + 1]), Int(pixels[index + 2])) { total += 1 }
        }
        return total
    }

    /// 並べ方や飾りを変えても、絵は元の色のまま文章の中に出る。
    @Test(arguments: ["flat", "arc", "bounce", "wave", "gradient", "rim", "depth"]) func drawsInsideText(_ kind: String) async throws {
        let raster = try await Self.render(Self.style { style in
            switch kind {
            case "arc": style.curve = 0.3
            case "bounce": style.warp = .bounce
            case "wave": style.warp = .wave
            case "gradient": (style.color, style.endColor) = (.white, RGBAColor(red: 0, green: 1, blue: 0))
            case "rim": style.rim = .white
            case "depth": style.depth = 0.2
            default: break
            }
        })
        #expect(Self.count(raster) { r, g, b in r > 200 && g < 60 && b < 60 } > 300)
        #expect(Self.count(raster) { r, g, b in b > 200 && r < 60 && g < 60 } > 60)
        if kind == "gradient" { #expect(Self.count(raster) { r, g, b in g > 200 && b < 200 && r < 200 } > 20) }
    }

    /// 色を下に向かって変えても、ふつうの絵文字も塗りつぶさない。
    @Test func gradientKeepsEmojiColors() async throws {
        let raster = try await Self.render(TextStyle(text: "🔴", size: 0.4, color: .white, endColor: RGBAColor(red: 0, green: 1, blue: 0)))
        #expect(Self.count(raster) { r, g, b in r > 180 && g < 110 && b < 110 } > 500)
    }

    @Test func eachPictureKeepsItsPlace() throws {
        let (a, b) = (try Self.glyph("犬", id: "a"), try Self.glyph("猫", id: "b", red: 0.5))
        let value = NSMutableAttributedString(string: "左")
        for glyph in [b, a, b] { value.append(NSAttributedString(adaptiveImageGlyph: glyph)) }
        value.append(NSAttributedString(string: "右\u{E000}\u{FFFC}"))
        let content = TextEntryField.content(of: value)
        let style = TextStyle(text: content.text, pictures: content.pictures)
        #expect(style.text.count == 5 && style.pictures.map(\.name) == ["猫", "犬"] && style.plainText == "左猫犬猫右")
        let again = TextEntryField.content(of: TextEntryField.attributed(style))
        #expect(again.text == style.text && again.pictures == style.pictures)
        #expect(try JSONDecoder().decode(TextStyle.self, from: JSONEncoder().encode(style)) == style)
        #expect(StickerLayer(content: .text(style)).title == "左猫犬猫右")
    }

    /// 飾りを変えても、絵は消えない。
    @Test func presetsKeepPictures() throws {
        let style = try Self.style()
        for preset in TextPreset.all {
            var layer = StickerLayer.text(style)
            preset.apply(to: &layer)
            #expect(layer.text?.pictures == style.pictures && layer.text?.text == style.text)
        }
    }

    /// 重ねる画像には、いちばん大きい絵を、背景が透明なまま使う。
    @Test func becomesATransparentImage() throws {
        let file = try ImagePicking.write(Self.glyph())
        defer { ImagePicking.discard([file]) }
        let info = try AssetLoader.inspect(file)
        #expect(info.width == 320 && info.height == 320)
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil)), raster = try Raster(#require(CGImageSourceCreateImageAtIndex(source, 0, nil)), width: 320, height: 320)
        #expect(raster.isClear(0, 0) && raster.pixel(160, 160)[2] > 200)
        #expect(throws: (any Error).self) { try ImagePicking.write(NSAdaptiveImageGlyph(imageContent: Data([1, 2, 3]))) }
    }

    /// キーボードから入れたジェン文字を、入力欄が受け取る。
    @Test func entryFieldAcceptsGenmoji() throws {
        let view = UITextView()
        view.supportsAdaptiveImageGlyph = true
        view.text = "やあ"
        let end = try #require(view.textRange(from: view.endOfDocument, to: view.endOfDocument))
        view.insert(try Self.glyph(), replacementRange: end)
        let content = TextEntryField.content(of: view.attributedText)
        #expect(content.text.count == 3 && content.pictures.map(\.name) == ["赤い丸"])
    }

    /// 押してすぐにシステムの画面が出て、作った絵を受け取れる。やめたときは何も受け取らない。
    @Test(.enabled(if: ImagePlaygroundViewController.isAvailable)) func opensTheSystemSheetAndReceives() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene), box = Box(), window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: PickerHost(box: box))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        for creates in [true, false] {
            box.urls = nil
            box.source = .genmoji
            let start = ContinuousClock.now
            #expect(await Self.wait { window.rootViewController?.presentedViewController != nil })
            let delay = ContinuousClock.now - start
            print("CREATIVE genmoji sheet opened in \(delay)")
            // 1回目は、アプリの起動やほかのテストと重なって遅れるので、2回目で判定する。
            if !creates { #expect(delay < .seconds(1.5)) }
            #expect(await Self.wait { window.rootViewController?.presentedViewController?.isBeingPresented == false })
            let screen = try #require(window.rootViewController?.presentedViewController?.children.first as? ImagePlaygroundViewController)
            if creates { try screen.delegate?.imagePlaygroundViewController?(screen, didCreate: Self.glyph()) } else { screen.delegate?.imagePlaygroundViewControllerDidCancel?(screen) }
            #expect(await Self.wait { window.rootViewController?.presentedViewController == nil })
            #expect(box.source == nil)
            if creates {
                #expect(await Self.wait { box.urls != nil })
                let url = try #require(box.urls?.first)
                #expect(try ImageInspector.inspect(url).width == 320)
                ImagePicking.discard([url])
            } else {
                try await Task.sleep(for: .milliseconds(500))
                #expect(box.urls == nil)
            }
        }
    }

    private static func wait(_ isDone: () -> Bool) async -> Bool {
        for _ in 0..<500 where !isDone() { try? await Task.sleep(for: .milliseconds(10)) }
        return isDone()
    }

    @Observable final class Box { var source: ImagePickSource?; var urls: [URL]? }

    private struct PickerHost: View {
        @Bindable var box: Box
        var body: some View { Color.white.imagePicker($box.source) { box.urls = $0 } }
    }
}
