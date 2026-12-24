import Foundation
import ImageIO
import Messages
import Testing
import ZIPFoundation
@testable import UniversalStickerManager

@Suite struct ZIPExtractorTests {
    @Test func extractsAllowedFilesOnly() throws {
        let output = try Fixtures.temporaryDirectory()
        try ZIPExtractor().extract(Fixtures.zip([("animation@2x/1@2x.png", Data("a".utf8)), ("run.sh", Data("b".utf8))]), to: output)
        #expect(FileManager.default.fileExists(atPath: output.appending(path: "animation@2x/1@2x.png").path))
        #expect(!FileManager.default.fileExists(atPath: output.appending(path: "run.sh").path))
    }

    @Test(arguments: ["../evil.png", "a/../../evil.png", "/etc/evil.png", "a\\..\\evil.png"])
    func rejectsTraversal(_ path: String) throws {
        let archive = try Fixtures.zip([(path, Data("x".utf8))])
        let output = try Fixtures.temporaryDirectory()
        #expect(throws: ArchiveError.unsafePath) { try ZIPExtractor().extract(archive, to: output) }
    }

    @Test func enforcesLimits() throws {
        let archive = try Fixtures.zip([("1.png", Data(count: 5_000)), ("2.png", Data(count: 5_000))])
        let output = try Fixtures.temporaryDirectory()
        #expect(throws: ArchiveError.tooManyFiles) { try ZIPExtractor(maxEntries: 1).extract(archive, to: output) }
        #expect(throws: ArchiveError.tooLarge) { try ZIPExtractor(maxTotalBytes: 8_000).extract(archive, to: Fixtures.temporaryDirectory()) }
        #expect(throws: ArchiveError.tooLarge) { try ZIPExtractor(maxFileBytes: 1_000).extract(archive, to: Fixtures.temporaryDirectory()) }
    }

    @Test func rejectsGarbage() throws {
        let file = try Fixtures.temporaryDirectory().appending(path: "x.zip")
        try Data("not a zip".utf8).write(to: file)
        #expect(throws: ArchiveError.unreadable) { try ZIPExtractor().extract(file, to: Fixtures.temporaryDirectory()) }
    }
}

@Suite struct ImageTests {
    private func write(_ data: Data, _ name: String = "a.png") throws -> URL {
        let url = try Fixtures.temporaryDirectory().appending(path: name)
        try data.write(to: url)
        return url
    }

    private func encode(_ type: CFString, frames: Int) throws -> Data {
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, type, frames, nil)!
        for i in 0..<frames {
            CGImageDestinationAddImage(destination, try Fixtures.raster(320, 320, phase: i).cgImage(),
                                       [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.2]] as CFDictionary)
        }
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test func inspectsFormats() throws {
        #expect(try ImageInspector.inspect(Fixtures.png()).format == .png)
        let apng = try ImageInspector.inspect(Fixtures.apng(frames: 5, delay: 0.05, loops: 2))
        #expect(apng.format == .apng)
        #expect(apng.frameCount == 5)
        #expect(abs(apng.duration - 0.25) < 0.001)
        #expect(apng.loopCount == 2)
        let gif = try ImageInspector.inspect(encode("com.compuserve.gif" as CFString, frames: 3))
        #expect(gif.format == .gif && gif.frameCount == 3)
        #expect(try ImageInspector.inspect(encode("public.jpeg" as CFString, frames: 1)).format == .jpeg)
    }

    @Test func rejectsBrokenImages() throws {
        #expect(throws: (any Error).self) { try ImageInspector.inspect(Data("nope".utf8)) }
        #expect(throws: (any Error).self) { try ImageInspector.inspect(Fixtures.png().prefix(200)) }
        #expect(throws: ImageError.tooLarge) { try ImageInspector.inspect(Fixtures.png(5_000, 20)) }
    }

    /// 余白を足しても、全フレームの画素・間隔・ループ回数が変わらないこと。
    @Test func paddingIsLossless() throws {
        let original = try Fixtures.apng(251, 201, frames: 6, delay: 0.07, loops: 4)
        let padded = try #require(PNGCanvasPadder.pad(original, minWidth: 300, minHeight: 300))
        let (before, after) = (try ImageInspector.inspect(original), try ImageInspector.inspect(padded))
        #expect(after.width == 300 && after.height == 300)
        #expect(after.frameDelays == before.frameDelays)
        #expect(after.loopCount == before.loopCount)
        let (a, b) = (CGImageSourceCreateWithData(original as CFData, nil)!, CGImageSourceCreateWithData(padded as CFData, nil)!)
        for index in 0..<before.frameCount {
            let crop = try #require(CGImageSourceCreateImageAtIndex(b, index, nil)?.cropping(to: CGRect(x: 24, y: 49, width: 251, height: 201)))
            #expect(try Raster(crop, width: 251, height: 201) == Raster(CGImageSourceCreateImageAtIndex(a, index, nil)!, width: 251, height: 201))
        }
    }

    /// パレット形式（LINEの静止画の大半）を、1画素が1バイト未満の場合も含めて確かめる。
    @Test(arguments: [8, 4, 2, 1]) func padsPalettePNG(_ depth: Int) throws {
        let width = 13, height = 5
        var header = Data(count: 13)
        header.setBigEndian(UInt32(width), at: 0); header.setBigEndian(UInt32(height), at: 4)
        header[8] = UInt8(depth); header[9] = 3
        let rowBytes = (width * depth + 7) / 8
        let raw = Data((0..<height).flatMap { _ in [UInt8(0)] + [UInt8](repeating: 0, count: rowBytes) }) // 全画素が0番（赤）
        let deflated = try zlibStream(raw)
        let png = PNGChunk.serialize([.init(type: "IHDR", body: header), .init(type: "PLTE", body: Data([255, 0, 0])),
                                      .init(type: "IDAT", body: deflated), .init(type: "IEND", body: Data())])
        let padded = try #require(PNGCanvasPadder.pad(png, minWidth: 40, minHeight: 20))
        let raster = try Raster(CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(padded as CFData, nil)!, 0, nil)!, width: 40, height: 20)
        for y in 0..<20 {
            for x in 0..<40 {
                let inside = (8..<21).contains(x) && (7..<12).contains(y)
                #expect(raster.pixels[(y * 40 + x) * 4 + 3] == (inside ? 255 : 0), "(\(x), \(y))")
            }
        }
    }

    private func zlibStream(_ raw: Data) throws -> Data {
        // 非圧縮のdeflateブロックを使った最小のzlibストリーム。
        var (a, b) = (UInt32(1), UInt32(0))
        for byte in raw { a = (a + UInt32(byte)) % 65_521; b = (b + a) % 65_521 }
        let n = UInt16(raw.count)
        var checksum = Data(count: 4)
        checksum.setBigEndian(b << 16 | a, at: 0)
        return Data([0x78, 0x01, 0x01, UInt8(n & 255), UInt8(n >> 8), UInt8(~n & 255), UInt8(~n >> 8)]) + raw + checksum
    }

    @Test func iMessageKeepsConformingFileUntouched() throws {
        let data = try Fixtures.apng(320, 320)
        let result = try IMessageExporter.convert(write(data), isAnimated: true)
        #expect(result.data == data)
    }

    @Test(arguments: [(120, 100), (320, 270), (1_000, 700)]) func iMessageOutputIsAcceptedByMSSticker(_ width: Int, _ height: Int) throws {
        for animated in [false, true] {
            let source = try write(animated ? Fixtures.apng(width, height) : Fixtures.png(width, height))
            let result = try IMessageExporter.convert(source, isAnimated: animated)
            let info = try ImageInspector.inspect(result.data)
            #expect(info.isAnimated == animated)
            #expect((300...618).contains(info.width) && (300...618).contains(info.height) && result.data.count <= 500_000)
            if animated { #expect(info.frameCount == 6 && abs(info.duration - 0.6) < 0.01) }
            _ = try MSSticker(contentsOfFileURL: write(result.data), localizedDescription: "test")
        }
    }

    /// 画面で再生するコマは、元のコマ数と間隔と透明を保ち、表示の大きさより大きくしない。
    @Test func playbackFramesKeepTimingAndAlpha() throws {
        let url = try write(Fixtures.apng(320, 270, frames: 8, delay: 0.05)), frames = try #require(AnimationFrames.decode(url, side: 128))
        #expect(frames.images.count == 8 && abs(frames.duration - 0.4) < 0.01)
        #expect(frames.images.allSatisfy { $0.width == 128 && $0.height == 108 })
        #expect(try Raster(frames.images[0], width: 128, height: 108).pixels[3] == Raster(CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil)!, width: 128, height: 108).pixels[3])
        #expect(AnimationFrames.decode(url, side: 1_024)?.images.first?.width == 320) // 拡大しない。
        #expect(AnimationFrames.decode(url, side: 128, isCancelled: { true }) == nil)
    }

    @Test func whatsAppOutputMeetsLimits() throws {
        let still = try WhatsAppExporter.convert(write(Fixtures.png()), isAnimated: false, inset: 16)
        let stillInfo = try ImageInspector.inspect(still.data)
        #expect(stillInfo.format == .webp && stillInfo.width == 512 && stillInfo.height == 512 && still.data.count <= 102_400)

        let animated = try WhatsAppExporter.convert(write(Fixtures.apng(frames: 8, delay: 0.05)), isAnimated: true, inset: 16)
        let info = try ImageInspector.inspect(animated.data)
        #expect(info.frameCount == 8)
        #expect(abs(info.duration - 0.4) < 0.01)
        // 透過が維持されていること。
        let image = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(animated.data as CFData, nil)!, 0, nil)!
        #expect(try Raster(image, width: 512, height: 512).pixels[3] == 0)
    }

    /// 不透明な長方形を変換し、出力の全フレームで絵の位置を測る。
    @Test(arguments: [0, 32, 56, 88, 128], [false, true])
    func whatsAppMarginReachesOutput(_ margin: Int, _ animated: Bool) throws {
        func solid(_ phase: Int) throws -> Raster {
            var raster = try Fixtures.raster(320, 270)
            raster.pixels = Data((0..<320 * 270).flatMap { [UInt8(phase * 40), UInt8($0 % 320 / 2), 60, 255] })
            return raster
        }
        let source = animated
            ? try ImageEncoder.apng((0..<5).map { RasterFrame(raster: try solid($0), delay: 0.12) }, loopCount: 0)
            : try ImageEncoder.png(solid(0))
        let output = try WhatsAppExporter.convert(write(source), isAnimated: animated, inset: margin).data
        let info = try ImageInspector.inspect(output)
        #expect(info.width == 512 && info.height == 512 && info.frameCount == (animated ? 5 : 1))
        if animated { #expect(info.frameDelays.allSatisfy { abs($0 - 0.12) < 0.001 }) }
        let height = Int((Double(512 - margin * 2) * 270 / 320).rounded())
        for frame in try FrameDecoder.frames(of: write(output), info: info, width: 512, height: 512) {
            let opaque = (0..<512 * 512).filter { frame.raster.pixels[$0 * 4 + 3] > 128 }
            let columns = opaque.map { $0 % 512 }, rows = opaque.map { $0 / 512 }
            #expect(columns.min() == margin && columns.max() == 511 - margin)
            #expect(abs(rows.max()! - rows.min()! + 1 - height) <= 1)
            #expect(abs(rows.min()! - (511 - rows.max()!)) <= 1)
            #expect(frame.raster.pixels[3] == (margin == 0 ? frame.raster.pixels[3] : 0))
        }
    }

    @Test func whatsAppMarginDefaultsToNoneAndClampsCustom() {
        #expect(ExportOptions().whatsAppMargin == 0)
        #expect(WhatsAppMargin.custom.pixels(custom: 999) == 128)
    }

    @Test func whatsAppRejectsLongAnimation() throws {
        let url = try write(Fixtures.apng(frames: 6, delay: 2))
        #expect(throws: ConversionError.self) { try WhatsAppExporter.convert(url, isAnimated: true, inset: 0) }
    }

    @Test func whatsAppStartsWithVisibleFrame() throws {
        var blank = try Fixtures.raster(32, 32)
        blank.pixels = Data(count: blank.pixels.count)
        let frames = [RasterFrame(raster: blank, delay: 0.1)] + (try (1...2).map { RasterFrame(raster: try Fixtures.raster(32, 32, phase: $0), delay: 0.2) })
        let result = WhatsAppExporter.startingVisible(frames)
        #expect(result.map(\.delay) == [0.2, 0.2, 0.1])
        #expect(result[0].raster.hasVisiblePixels)
    }

    @Test func decimationKeepsDuration() throws {
        let frames = try (0..<7).map { RasterFrame(raster: try Fixtures.raster(32, 32, phase: $0), delay: 0.1) }
        let reduced = FrameDecoder.decimate(frames, keepingEvery: 3)
        #expect(reduced.count == 3)
        #expect(abs(reduced.reduce(0) { $0 + $1.delay } - 0.7) < 0.0001)
    }

    @Test(arguments: [(2, []), (3, [3]), (30, [30]), (31, [16, 15]), (40, [20, 20]), (62, [21, 21, 20])] as [(Int, [Int])])
    func whatsAppSplit(_ count: Int, _ expected: [Int]) {
        #expect(WhatsAppExporter.split((0..<count).map(String.init)).map(\.count) == expected)
    }
}

@Suite struct AppGroupTests {
    @Test func prefersIdentifierRewrittenByAltStore() {
        #expect(AppGroup.candidates(configured: "group.a", altStore: ["group.com.rileytestut.AltStore.X", "group.a.TEAM"], profile: []) == ["group.a.TEAM", "group.a"])
    }

    @Test func fallsBackToProfileGroups() {
        #expect(AppGroup.candidates(configured: "group.a", altStore: [], profile: ["group.z", "group.b", "group.*"]) == ["group.a", "group.b", "group.z"])
    }

    @Test func readsProvisioningProfile() {
        let plist = #"<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>Entitlements</key><dict><key>com.apple.security.application-groups</key><array><string>group.x</string></array></dict></dict></plist>"#
        #expect(AppGroup.groups(inProvisioningProfile: Data([0x30, 0x82]) + Data(plist.utf8) + Data([0, 1, 2])) == ["group.x"])
        #expect(AppGroup.groups(inProvisioningProfile: Data("junk".utf8)) == [])
    }
}
