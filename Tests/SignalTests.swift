import CommonCrypto
import CryptoKit
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import UniversalStickerManager

/// Signalと同じ形式で暗号化した、テスト用のパック。
struct FakeSignalClient: SignalStickerFetching {
    static let packID = String(repeating: "0a", count: 16), packKey = String(repeating: "1b", count: 32)
    static let link = "https://signal.art/addstickers/#pack_id=\(packID)&pack_key=\(packKey)"
    var manifestFile: Data
    var files: [Int: Data] = [:]
    var failure: NetworkError?

    func manifest(packID: String) async throws -> Data { manifestFile }
    func sticker(_ id: Int, packID: String) async throws -> Data {
        if let failure { throw failure }
        guard let file = files[id] else { throw NetworkError.notFound }
        return file
    }

    /// 静止画のPNGとAPNGを交互に入れる。表紙は一覧にない画像にする。
    static func mixed(count: Int) throws -> FakeSignalClient {
        let (png, apng) = (try Fixtures.png(), try Fixtures.apng())
        var files = Dictionary(uniqueKeysWithValues: (0..<count).map { ($0, seal($0.isMultiple(of: 2) ? png : apng)) })
        files[count] = seal(png)
        return .init(manifestFile: seal(manifest(title: "テスト", author: "作者", cover: count, ids: Array(0..<count))), files: files)
    }

    static func manifest(title: String, author: String, cover: Int, ids: [Int]) -> Data {
        func field(_ number: UInt8, _ data: Data) -> Data { Data([number << 3 | 2, UInt8(data.count)]) + data }
        // idが0の項目は省略される。
        func entry(_ id: Int) -> Data { (id == 0 ? Data() : Data([8, UInt8(id)])) + field(2, Data("🙂".utf8)) }
        return field(1, Data(title.utf8)) + field(2, Data(author.utf8)) + field(3, entry(cover)) + ids.map { field(4, entry($0)) }.reduce(Data(), +)
    }

    static func seal(_ data: Data) -> Data {
        let keys = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(repeating: 0x1b, count: 32)), salt: Data(count: 32),
                                          info: Data("Sticker Pack".utf8), outputByteCount: 64).withUnsafeBytes { [UInt8]($0) }
        let iv = [UInt8](repeating: 7, count: 16), input = [UInt8](data)
        var output = [UInt8](repeating: 0, count: input.count + 16), written = 0
        CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding), Array(keys[..<32]), 32, iv, input, input.count, &output, output.count, &written)
        let signed = Data(iv) + Data(output[..<written])
        return signed + Data(HMAC<SHA256>.authenticationCode(for: signed, using: SymmetricKey(data: keys[32...])))
    }
}

@Suite struct StickerLinkTests {
    private let expected = SignalPackLink(packID: FakeSignalClient.packID, packKey: FakeSignalClient.packKey)!

    @Test func recognizesSignal() throws {
        let query = "pack_id=\(FakeSignalClient.packID)&pack_key=\(FakeSignalClient.packKey)"
        for text in [FakeSignalClient.link, "signal.art/addstickers/#\(query)", "sgnl://addstickers/?\(query)", "https://signal.art/addstickers#\(query)",
                     "このスタンプ使って \(FakeSignalClient.link)\nおすすめ", FakeSignalClient.link.uppercased().replacing("#PACK_ID", with: "#pack_id").replacing("PACK_KEY", with: "pack_key").replacing("/ADDSTICKERS", with: "/addstickers")] {
            #expect(try StickerLink.parse(text) == .signal(expected), "\(text)")
        }
        #expect(expected.url?.absoluteString == FakeSignalClient.link)
    }

    @Test func stillRecognizesLINE() throws {
        #expect(try StickerLink.parse("「テスト」 https://line.me/S/sticker/123456") == .line(.product(id: "123456")))
        #expect(throws: LINEURLError.unsupportedKind("LINE絵文字")) { try StickerLink.parse("https://store.line.me/emojishop/product/5ac1/ja") }
    }

    @Test func rejectsOthers() {
        #expect(throws: StickerLinkError.noURL) { try StickerLink.parse("こんにちは") }
        for text in ["https://example.com/a", "https://signal.art.evil.example/addstickers/#pack_id=1", "https://t.me/addstickers/abc", "https://e.kakao.com/t/abc"] {
            #expect(throws: StickerLinkError.unsupported) { try StickerLink.parse(text) }
        }
        for text in ["https://signal.art/addstickers/", "https://signal.art/addstickers/#pack_id=\(FakeSignalClient.packID)", String(FakeSignalClient.link.dropLast()),
                     "https://signal.art/other/#pack_id=\(FakeSignalClient.packID)&pack_key=\(FakeSignalClient.packKey)"] {
            #expect(throws: SignalLinkError.incomplete) { try StickerLink.parse(text) }
        }
    }
}

@MainActor @Suite struct SignalImportTests {
    private let cipher = try! SignalStickerCipher(packKey: FakeSignalClient.packKey)

    @Test func opensOnlyUntouchedFiles() throws {
        let plain = Data("スタンプ".utf8), sealed = FakeSignalClient.seal(plain)
        #expect(try cipher.open(sealed) == plain)
        #expect(try cipher.open((Data([0]) + sealed).dropFirst()) == plain) // 添字が0から始まらないデータ。
        for index in [0, 20, sealed.count - 1] {
            var broken = sealed
            broken[index] ^= 1
            #expect(throws: SignalStickerError.self) { try cipher.open(broken) }
        }
        #expect(throws: SignalStickerError.self) { try cipher.open(sealed.dropLast(5)) }
        #expect(throws: SignalStickerError.self) { try cipher.open(Data()) }
        #expect(throws: SignalStickerError.self) { try SignalStickerCipher(packKey: String(repeating: "2c", count: 32)).open(sealed) }
    }

    @Test func rejectsBrokenManifests() throws {
        let data = FakeSignalClient.manifest(title: "a", author: "b", cover: 1, ids: [0, 1, 1])
        #expect(try SignalManifest(data).stickers.map(\.id) == [0, 1]) // 同じIDは1つにする。
        for length in 0..<4 { #expect(throws: SignalStickerError.self) { try SignalManifest(data.prefix(length)) } }
        #expect(throws: SignalStickerError.self) { try SignalManifest(data.dropLast()) }
        #expect(throws: SignalStickerError.self) { try SignalManifest(Data(repeating: 0xff, count: 40)) }
    }

    @Test func importsMixedPackWithCoverAndSurvivesCorruption() async throws {
        let stack = try TestStack(signal: FakeSignalClient.mixed(count: 6))
        let located = try await stack.importPack(FakeSignalClient.link), pack = located.pack
        #expect(pack.title == "テスト" && pack.author == "作者" && pack.stickers.map(\.id) == ["0", "1", "2", "3", "4", "5"])
        #expect(pack.animatedCount == 3 && pack.originalMetadata["skippedCount"] == nil)
        #expect(pack.source.shareURL?.absoluteString == FakeSignalClient.link && !pack.source.isEditable)
        #expect(located.coverURL.lastPathComponent == "cover.png" && FileManager.default.fileExists(atPath: located.thumbnailURL.path))
        #expect(try Data(contentsOf: located.originalURL(pack.stickers[1])) == Fixtures.apng()) // 元のファイルのまま。
        #expect(try FileManager.default.contentsOfDirectory(atPath: stack.layout.staging.path).isEmpty)

        #expect(try await FileStickerLibrary(layout: stack.layout) { _ in [] }.loadPacks().map(\.pack) == [pack])
        for name in ["pack.json", "pack.backup.json"] { try Data("{".utf8).write(to: located.directory.appending(path: name)) }
        let rebuilt = try #require(try await stack.library.loadPacks().first).pack
        #expect(rebuilt.id == pack.id && rebuilt.stickers == pack.stickers && rebuilt.source == pack.source && rebuilt.thumbnailFile == pack.thumbnailFile)
    }

    /// 透明なコマから始まるアニメーションでも、一覧に絵を出す。
    /// Signalの絵文字を、読み上げと検索に使う。
    @Test func emojiDescribesStickers() async throws {
        let stack = try TestStack(signal: FakeSignalClient.mixed(count: 4)), pack = try await stack.importPack(FakeSignalClient.link)
        #expect(pack.pack.stickers.map { pack.spokenName($0) } == ["スタンプ1、🙂", "スタンプ2、🙂、アニメーション", "スタンプ3、🙂", "スタンプ4、🙂、アニメーション"])
        #expect(LibraryQuery(text: "🙂").stickers([pack]).first?.stickers.count == 4)
        #expect(LibraryQuery(text: "🐻").stickers([pack]).isEmpty)
    }

    @Test func showsPictureWhenAnimationStartsBlank() async throws {
        let blank = try Raster(size: CGSize(width: 320, height: 270)) { _ in }
        let frames = [RasterFrame(raster: blank, delay: 0.1)] + (try (1..<5).map { RasterFrame(raster: try Fixtures.raster(320, 270, phase: $0), delay: 0.1) })
        var client = try FakeSignalClient.mixed(count: 2)
        client.files[1] = FakeSignalClient.seal(try ImageEncoder.apng(frames, loopCount: 0))
        let located = try await TestStack(signal: client).importPack(FakeSignalClient.link), sticker = located.pack.stickers[1]
        #expect(located.pack.stickers[0].stillFile == nil && sticker.stillFile != nil && sticker.isAnimated)
        #expect(ImageInspector.firstPicture(in: located.thumbnailURL(sticker)) == nil && ImageInspector.firstPicture(in: located.originalURL(sticker)) != nil)
        #expect(try ImageInspector.inspect(located.stillURL(sticker)).width == 320)
    }

    @Test func exportsToBothPlatforms() async throws {
        let stack = try TestStack(signal: FakeSignalClient.mixed(count: 6)), pack = try await stack.importPack(FakeSignalClient.link)
        for platform in ExportPlatform.allCases {
            let export = try await stack.manager.optimizeAssets(pack, for: platform, options: .init()) { _ in }
            #expect(export.supportedCount == 6 && export.unsupported.isEmpty)
        }
    }

    @Test func skipsUnreadableStickersButStopsWhenOffline() async throws {
        var client = try FakeSignalClient.mixed(count: 4)
        client.files[1] = nil
        client.files[2] = FakeSignalClient.seal(Data("画像ではない".utf8))
        let pack = try await TestStack(signal: client).importPack(FakeSignalClient.link).pack
        #expect(pack.stickers.map(\.id) == ["0", "3"] && pack.originalMetadata["skippedCount"] == "2")

        client.failure = .offline
        let stack = try TestStack(signal: client)
        await #expect(throws: NetworkError.offline) { try await stack.importPack(FakeSignalClient.link) }
        #expect(try await stack.library.loadPacks().isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: stack.layout.staging.path).isEmpty)
    }

    @Test func wrongKeyIsReported() async throws {
        let stack = try TestStack(signal: FakeSignalClient.mixed(count: 3))
        let link = "https://signal.art/addstickers/#pack_id=\(FakeSignalClient.packID)&pack_key=\(String(repeating: "2c", count: 32))"
        await #expect(throws: SignalStickerError.self) { try await stack.importPack(link) }
    }

    @Test func copiesToStudio() async throws {
        let stack = try TestStack(signal: FakeSignalClient.mixed(count: 2)), located = try await stack.importPack(FakeSignalClient.link)
        let studio = StudioRepository(library: stack.library), own = try await studio.createPack(title: "自作", author: "自分")
        let result = try await studio.addImages(located.pack.stickers.map { try ImagePicking.copy(located.originalURL($0)) }, to: own)
        #expect(result.added == 2 && result.failures.isEmpty)
        #expect(try await stack.library.loadPacks().first { $0.id == own.id }?.pack.animatedCount == 1)
        #expect(try await stack.library.loadPacks().first { $0.id == located.id }?.pack == located.pack)
    }
}

@MainActor @Suite struct ImportSelectionTests {
    private func stage(_ stack: TestStack) async throws -> LocatedPack {
        try await stack.useCase.stage(stack.useCase.fetchInfo(from: "https://line.me/S/sticker/123456")) { _ in }
    }

    @Test func savesOnlyTheSelection() async throws {
        let stack = try TestStack(client: FakeLINEClient.animated(count: 4))
        let pack = try await stack.useCase.commit(stage(stack), selecting: ["2", "4"])
        #expect(pack.pack.stickers.map(\.id) == ["2", "4"] && pack.pack.thumbnailFile == "thumbnails/2.png")
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: pack.directory.appending(path: "originals").path)) == ["2.png", "4.png"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: stack.layout.staging.path).isEmpty)
        let empty = try TestStack(client: FakeLINEClient.still(count: 2)), staged = try await stage(empty)
        await #expect(throws: PackBuildError.self) { try await empty.useCase.commit(staged, selecting: []) }
    }

    /// 保存済みのスタンプには触れず、足りないものだけを、取得元と同じ順に加える。
    @Test func addsMissingStickersWithoutOverwriting() async throws {
        let stack = try TestStack(client: FakeLINEClient.still(count: 4))
        let first = try await stack.useCase.commit(stage(stack), selecting: ["2", "3"])
        let mark = try Fixtures.png(300, 300), kept = first.originalURL(first.pack.stickers[0])
        try mark.write(to: kept)
        let staged = try await stage(stack)
        #expect(await stack.useCase.savedStickers(for: staged) == ["2", "3"])
        let second = try await stack.useCase.commit(staged, selecting: ["1", "2"])
        #expect(second.id == first.id && second.pack.importedAt == first.pack.importedAt && second.pack.contentDate > first.pack.contentDate)
        #expect(second.pack.stickers.map(\.id) == ["1", "2", "3"])
        #expect(try Data(contentsOf: kept) == mark)
        #expect(try await stack.library.loadPacks().map(\.pack) == [second.pack])
        #expect(try FileManager.default.contentsOfDirectory(atPath: stack.layout.staging.path).isEmpty)
    }

    @Test func repairsBrokenStickers() async throws {
        let stack = try TestStack(client: FakeLINEClient.still(count: 3)), pack = try await stack.importPack()
        try Data("broken".utf8).write(to: pack.originalURL(pack.pack.stickers[1]))
        #expect(await stack.useCase.savedStickers(for: pack) == ["1", "3"])
        let repaired = try await stack.importPack()
        #expect(repaired.id == pack.id && repaired.pack.stickers.map(\.id) == ["1", "2", "3"])
        #expect(await stack.useCase.savedStickers(for: pack) == ["1", "2", "3"])
    }

    @Test func viewModelSelectsOnlyNewStickers() async throws {
        let stack = try TestStack(client: FakeLINEClient.still(count: 3))
        _ = try await stack.useCase.commit(stage(stack), selecting: ["1"])
        let model = ImportViewModel(useCase: stack.useCase, text: "https://line.me/S/sticker/123456")
        model.load()
        while model.staged == nil, model.errorMessage == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.saved == ["1"] && model.selection == ["2", "3"])
        model.selection = ["3"]
        #expect(await model.commit()?.pack.stickers.map(\.id) == ["1", "3"])
    }
}

/// 公開されている実際のパックで、取得から書き出しまでを確かめる。
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["USM_LIVE"] == "1"))
struct LiveSignalTests {
    @Test(arguments: [
        ("caf8b92fcadce4b7f33ad949f2d8754b", "decb0e6cdec7683ee2fe54a291aa1e50db19dbab4a063f0cb1610aeda146698c", 3, 0, StickerImageFormat.png),
        ("8c865ab7218386ceddbb563681634e22", "0394dfca57e10a34ea70cad834e343d90831c9f69164b03c813575c34873ef8d", 3, 0, .webp),
        ("842af30fbf4dc7a502dbe15385e6ceb6", "4a5d6a5de108dc4eb873d900bf31a70ac312046751475a6c42195dbf7b729d48", 3, 3, .apng),
        ("51a7993cf00bce85eebda5f03a10d0c3", "98f2b25d86a07886fd517037f05091a64dce5dcc7b7564ee2d934f849fe86419", 100, 0, .webp),
    ]) func fullPipeline(_ id: String, _ key: String, _ count: Int, _ animated: Int, _ format: StickerImageFormat) async throws {
        let stack = try TestStack(signal: SignalStickerClient(http: HTTPClient())), clock = ContinuousClock.now
        let located = try await stack.importPack("https://signal.art/addstickers/#pack_id=\(id)&pack_key=\(key)"), pack = located.pack
        let imported = ContinuousClock.now - clock
        #expect(pack.stickers.count == count && pack.animatedCount == animated && pack.stickers.allSatisfy { $0.originalFormat == format })
        #expect(!pack.title.isEmpty && !pack.author.isEmpty && FileManager.default.fileExists(atPath: located.coverURL.path))
        let transparent = try pack.stickers.count { sticker in
            let source = try #require(CGImageSourceCreateWithURL(located.originalURL(sticker) as CFURL, nil))
            return (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])?[kCGImagePropertyHasAlpha] as? Bool == true
        }
        print("LIVE signal", pack.title, pack.author, pack.stickers.count, format.rawValue, "alpha", transparent, "bytes", pack.stickers.map(\.fileSize).reduce(0, +), "import", imported, "peak MB", Self.peakMemory / 1_048_576)
        for platform in ExportPlatform.allCases {
            let export = try await stack.manager.optimizeAssets(located, for: platform, options: .init()) { _ in }
            print("LIVE signal", pack.title, platform.rawValue, "ok", export.supportedCount, "ng", export.unsupported.count, "parts", export.parts.map(\.stickerIDs.count))
            #expect(export.unsupported.isEmpty)
        }
    }

    /// プロセス全体の最大値。並行して動くほかのテストの分も含む。
    private static var peakMemory: Int64 {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return info.ledger_phys_footprint_peak
    }

    @Test func missingPackIsReported() async throws {
        let stack = try TestStack(signal: SignalStickerClient(http: HTTPClient()))
        await #expect(throws: NetworkError.notFound) { try await stack.importPack(FakeSignalClient.link) }
    }
}
