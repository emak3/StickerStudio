import Foundation
import Testing
@testable import UniversalStickerManager

@MainActor @Suite struct LibraryTests {
    @Test func importKeepsOriginalsAndSurvivesRelaunch() async throws {
        let stack = try TestStack(client: FakeLINEClient.animated(count: 3))
        let imported = try await stack.importPack()
        #expect(imported.pack.animatedCount == 3)
        #expect(imported.pack.stickers.allSatisfy { $0.frameCount == 6 && $0.stillFile != nil })

        let relaunched = FileStickerLibrary(layout: stack.layout) { _ in [] }
        let packs = try await relaunched.loadPacks()
        #expect(packs.map(\.pack) == [imported.pack])
        #expect(try Data(contentsOf: packs[0].originalURL(packs[0].pack.stickers[0])) == Fixtures.apng())
    }

    @Test func fallsBackToStillArchive() async throws {
        var client = try FakeLINEClient.still(count: 3)
        client.metadata = try Fixtures.metadata(stickers: 3, type: "ANIMATION")
        client.missingAnimatedArchive = true
        let pack = try await TestStack(client: client).importPack()
        #expect(pack.pack.animatedCount == 0)
        #expect(pack.pack.stickers.allSatisfy { $0.metadata["missingAnimation"] == "true" })
    }

    @Test func duplicateImportKeepsOnePack() async throws {
        let stack = try TestStack(client: FakeLINEClient.still(count: 3))
        let first = try await stack.importPack(), second = try await stack.importPack("https://store.line.me/stickershop/product/123456/ja")
        #expect(first.id == second.id)
        #expect(try await stack.library.loadPacks().count == 1)
    }

    @Test func skipsBrokenImages() async throws {
        var client = try FakeLINEClient.still(count: 4)
        client.files[1].1 = Data("broken".utf8)
        let pack = try await TestStack(client: client).importPack()
        #expect(pack.pack.stickers.map(\.id) == ["1", "3", "4"])
        #expect(pack.pack.originalMetadata["skippedCount"] == "1")
    }

    /// 共有シートからの起動では、ライブラリの初回読み込みより先に展開が終わることがある。
    @Test func firstLoadKeepsImportInProgress() async throws {
        let stack = try TestStack(client: FakeLINEClient.still(count: 3))
        let stale = stack.layout.staging.appending(path: "stale")
        try FileManager.default.createDirectory(at: stale, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.creationDate: Date(timeIntervalSinceNow: -3_600)], ofItemAtPath: stale.path)
        let staged = try await stack.useCase.stage(stack.useCase.fetchInfo(from: "https://line.me/S/sticker/123456")) { _ in }
        #expect(try await stack.library.loadPacks().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: stale.path))
        #expect(try await stack.useCase.commit(staged).pack.stickers.count == 3)
    }

    @Test func failedImportLeavesNothingBehind() async throws {
        var client = try FakeLINEClient.still(count: 1)
        client.files[0].1 = Data("broken".utf8)
        let stack = try TestStack(client: client)
        _ = try await stack.library.loadPacks()
        await #expect(throws: PackBuildError.self) { try await stack.importPack() }
        #expect(try FileManager.default.contentsOfDirectory(atPath: stack.layout.staging.path).isEmpty)
        #expect(await stack.library.history().first?.outcome == .failure)
    }

    @Test func recoversFromCorruption() async throws {
        let stack = try TestStack(client: FakeLINEClient.animated(count: 3))
        let pack = try await stack.importPack()
        let (main, backup) = (pack.directory.appending(path: "pack.json"), pack.directory.appending(path: "pack.backup.json"))

        try Data("{".utf8).write(to: main)
        #expect(try await stack.library.loadPacks().first?.pack == pack.pack)

        try Data("{".utf8).write(to: main)
        try Data("{".utf8).write(to: backup)
        let rebuilt = try #require(try await stack.library.loadPacks().first)
        #expect(rebuilt.id == pack.id && rebuilt.pack.stickers == pack.pack.stickers)
    }

    @Test func orderAndDeletion() async throws {
        let stack = try TestStack(client: FakeLINEClient.still(count: 3))
        let first = try await stack.importPack()
        var other = try FakeLINEClient.still(count: 3)
        other.metadata = try Fixtures.metadata(id: 777, stickers: 3)
        let second = try await TestStack(client: other, layout: stack.layout).importPack("https://line.me/S/sticker/777")
        try await stack.library.saveOrder([first.id, second.id])
        #expect(try await stack.library.loadPacks().map(\.id) == [first.id, second.id])
        let store = LibraryStore(repository: stack.library, exportManager: stack.manager)
        await store.reload()
        await store.setOrder([second.id, first.id])
        #expect(store.packs.map(\.id) == [second.id, first.id])
        #expect(try await stack.library.loadPacks().map(\.id) == [second.id, first.id])
        try await stack.library.delete(first.id)
        #expect(try await stack.library.loadPacks().map(\.id) == [second.id])
        #expect(!FileManager.default.fileExists(atPath: first.directory.path))
    }

    @Test func iMessagePublishing() async throws {
        let stack = try TestStack(client: FakeLINEClient.animated(count: 3))
        let pack = try await stack.importPack()
        let catalog = IMessageCatalog(layout: stack.layout)
        #expect(catalog.packs().isEmpty)

        let export = try await stack.manager.exportToiMessage(pack)
        #expect(export.supportedCount == 3)
        let published = try #require(catalog.packs().first)
        #expect(published.entries.count == 3 && published.entries.allSatisfy(\.isAnimated))
        #expect(published.entries.allSatisfy { FileManager.default.fileExists(atPath: catalog.url(for: $0, in: published).path) })

        // キャッシュを消しても公開中のスタンプは残り、再度の追加も失敗しない。
        try await stack.library.clearCache()
        _ = try await stack.manager.exportToiMessage(pack)
        #expect(catalog.packs().count == 1)

        try await stack.manager.removeFromiMessage(pack.id)
        #expect(catalog.packs().isEmpty)
        _ = try await stack.manager.exportToiMessage(pack)
        try await stack.library.delete(pack.id)
        #expect(catalog.packs().isEmpty)
    }

    @Test func iMessageNeedsSharedContainer() async throws {
        let stack = try TestStack(client: FakeLINEClient.still(count: 3), isShared: false)
        let pack = try await stack.importPack()
        await #expect(throws: ExportError.self) { try await stack.manager.exportToiMessage(pack) }
    }

    @Test func whatsAppPayloadMatchesOfficialStructure() async throws {
        let stack = try TestStack(client: FakeLINEClient.animated(count: 32))
        let pack = try await stack.importPack()
        let options = ExportOptions()
        let export = try await stack.manager.optimizeAssets(pack, for: .whatsApp, options: options) { _ in }
        #expect(export.parts.map(\.stickerIDs.count) == [16, 16])
        try await stack.manager.exportToWhatsApp(pack, part: export.parts[1], options: options)

        let json = try #require(try JSONSerialization.jsonObject(with: stack.handoff.payloads[0]) as? [String: Any])
        #expect(json["name"] as? String == "\(pack.pack.title) (2/2)")
        #expect(json["animated_sticker_pack"] as? Bool == true)
        #expect((json["identifier"] as? String)?.wholeMatch(of: /[A-Za-z0-9_\-. ]{1,127}/) != nil)
        let tray = try #require((json["tray_image"] as? String).flatMap { Data(base64Encoded: $0) })
        let trayInfo = try ImageInspector.inspect(tray)
        #expect(trayInfo.format == .png && trayInfo.width == 96 && trayInfo.height == 96 && tray.count <= 51_200)
        let stickers = try #require(json["stickers"] as? [[String: Any]])
        #expect(stickers.count == 16)
        for sticker in stickers {
            let data = try #require((sticker["image_data"] as? String).flatMap { Data(base64Encoded: $0) })
            let info = try ImageInspector.inspect(data)
            #expect(info.format == .webp && info.isAnimated && data.count <= 512_000)
        }
    }

    @Test func whatsAppFailureIsReportedAndRecorded() async throws {
        let stack = try TestStack(client: FakeLINEClient.still(count: 3))
        let pack = try await stack.importPack()
        let export = try await stack.manager.optimizeAssets(pack, for: .whatsApp, options: .init()) { _ in }
        stack.handoff.error = WhatsAppHandoffError.notInstalled
        await #expect(throws: WhatsAppHandoffError.notInstalled) {
            try await stack.manager.exportToWhatsApp(pack, part: export.parts[0], options: .init())
        }
        #expect(await stack.library.history().first?.outcome == .failure)
    }

    @Test func whatsAppNeedsThreeStickers() async throws {
        let pack = try await TestStack(client: FakeLINEClient.still(count: 2)).importPack()
        #expect(pack.pack.capability(for: .whatsApp)?.isSupported == false)
        #expect(pack.pack.capability(for: .iMessage)?.isSupported == true)
    }

    @Test func inboxDeliversOnce() throws {
        let inbox = SharedInbox(layout: StorageLayout(root: try Fixtures.temporaryDirectory()))
        try inbox.put("https://line.me/S/sticker/1")
        #expect(inbox.take() == "https://line.me/S/sticker/1")
        #expect(inbox.take() == nil)
    }

    /// アプリを開く前に続けて共有しても、どれも失わない。
    @Test func inboxKeepsEveryLinkInOrder() throws {
        let layout = StorageLayout(root: try Fixtures.temporaryDirectory()), inbox = SharedInbox(layout: layout)
        for id in [1, 2, 1, 3] { try inbox.put("https://line.me/S/sticker/\(id)") }
        #expect((0..<4).map { _ in inbox.take() } == ["https://line.me/S/sticker/2", "https://line.me/S/sticker/1", "https://line.me/S/sticker/3", nil])
        // 以前の版が1件だけ保存したものも読める。
        try JSONFile.write(SharedInbox.Item(text: "old", receivedAt: .now), to: layout.inbox.appending(path: "pending.json"))
        #expect(inbox.take() == "old")
        try Data("broken".utf8).write(to: layout.inbox.appending(path: "pending.json"))
        #expect(inbox.take() == nil)
    }

    /// 共有シートが預けるのと、本体が取り出すのが重なっても、リンクを失わない。
    @Test func inboxLosesNothingWhenUsedAtOnce() async throws {
        for _ in 0..<40 {
            let inbox = SharedInbox(layout: StorageLayout(root: try Fixtures.temporaryDirectory()))
            for index in 0..<5 { try inbox.put("first\(index)") }
            async let puts: Void = Task.detached { for index in 0..<5 { try inbox.put("next\(index)") } }.value
            async let takes = Task.detached { (0..<5).compactMap { _ in inbox.take() } }.value
            try await puts
            var all = await takes
            while let link = inbox.take() { all.append(link) }
            #expect(all.count == 10 && Set(all).count == 10)
        }
    }

    /// フォルダを読めないときは、空のライブラリとして扱わずに知らせる。iMessageに追加済みのデータも消さない。
    @Test func unreadableLibraryIsNotEmpty() async throws {
        let layout = StorageLayout(root: try Fixtures.temporaryDirectory()), id = UUID(), files = FileManager.default
        try layout.createDirectories()
        try files.createDirectory(at: layout.pack(id), withIntermediateDirectories: true)
        try files.createDirectory(at: layout.iMessagePack(id), withIntermediateDirectories: true)
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: layout.packs.path)
        defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: layout.packs.path) }
        let library = FileStickerLibrary(layout: layout) { _ in [] }
        await #expect(throws: (any Error).self) { try await library.loadPacks() }
        await #expect(throws: (any Error).self) { try await library.verifyIntegrity() }
        #expect(files.fileExists(atPath: layout.iMessagePack(id).path))
    }

    /// 作り直せるものだけをバックアップから外し、スタンプは含めたままにする。
    @Test func onlyRebuildableFilesAreLeftOutOfBackups() throws {
        let layout = StorageLayout(root: try Fixtures.temporaryDirectory())
        try layout.createDirectories()
        let isExcluded = { (url: URL) in try URL(filePath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true }
        #expect(try isExcluded(layout.prepared) && isExcluded(layout.staging))
        #expect(try !isExcluded(layout.packs) && !isExcluded(layout.iMessage) && !isExcluded(layout.root))
    }

    @Test func removesOnlyOldLeftovers() async throws {
        let folder = try Fixtures.temporaryDirectory(), names = ["usm-a", "drop-b", "other"]
        for name in names { try Data([1]).write(to: folder.appending(path: name)) }
        await TemporaryFiles.removeLeftovers(in: folder, before: .distantPast)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 3)
        await TemporaryFiles.removeLeftovers(in: folder, before: .distantFuture)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["other"])
        // 前に使った置き場所が残っていても、起動の直後に選んだ画像は消さない。
        let picked = folder.appending(path: ImagePicking.folder.lastPathComponent)
        try FileManager.default.createDirectory(at: picked.appending(path: "old"), withIntermediateDirectories: true)
        try await Task.sleep(for: .milliseconds(50))
        let launch = Date.now
        try await Task.sleep(for: .milliseconds(50))
        try FileManager.default.createDirectory(at: picked.appending(path: "new"), withIntermediateDirectories: true)
        await TemporaryFiles.removeLeftovers(in: folder, before: launch)
        #expect(try FileManager.default.contentsOfDirectory(atPath: picked.path) == ["new"])
    }

    @Test func networkErrorsHideInternals() {
        for error in [NetworkError.http(500), .http(429), .http(418), .unexpectedContentType("text/html"), .emptyResponse, .other("NSURLErrorDomain")] {
            let text = error.localizedDescription
            #expect(!text.contains("HTTP") && !text.contains("html") && !text.contains("NSURL") && !text.contains("4") && !text.contains("5"))
        }
    }
}

/// 実際のLINEサーバーを使う統合テスト。`TEST_RUNNER_USM_LIVE=1` を付けたときだけ実行する。
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["USM_LIVE"] == "1"))
struct LiveLINETests {
    @Test(arguments: [("1", 88, 0), ("8515", 24, 24), ("11537", 40, 40), ("8000", 8, 8), ("5000", 24, 24)])
    func fullPipeline(_ id: String, _ count: Int, _ animated: Int) async throws {
        let stack = try TestStack(client: LINEStickerClient(http: HTTPClient()))
        let pack = try await stack.importPack("https://line.me/S/sticker/\(id)")
        #expect(pack.pack.stickers.count == count && pack.pack.animatedCount == animated)
        for platform in ExportPlatform.allCases {
            let start = ContinuousClock.now
            let export = try await stack.manager.optimizeAssets(pack, for: platform, options: .init()) { _ in }
            print("LIVE", id, platform.rawValue, "ok", export.supportedCount, "ng", export.unsupported.count,
                  "noted", export.stickers.count { $0.note != nil }, "max", export.stickers.map(\.size).max() ?? 0,
                  "total", export.totalSize, "parts", export.parts.map(\.stickerIDs.count), ContinuousClock.now - start)
            #expect(export.unsupported.isEmpty)
        }
    }
}

@MainActor
@Suite struct WhatsAppExportModelTests {
    private func setUp(packs count: Int, stickers: Int = 3) async throws -> (TestStack, [LocatedPack], UserDefaults) {
        let layout = StorageLayout(root: try Fixtures.temporaryDirectory())
        let stack = try TestStack(client: FakeLINEClient.still(count: stickers), layout: layout)
        var packs: [LocatedPack] = []
        for index in 0..<count {
            var client = try FakeLINEClient.still(count: stickers)
            client.metadata = try Fixtures.metadata(id: 1_000 + index, stickers: stickers)
            packs.append(try await TestStack(client: client, layout: layout).importPack("https://line.me/S/sticker/\(1_000 + index)"))
        }
        return (stack, packs, try #require(UserDefaults(suiteName: "usm-tests-\(UUID().uuidString)")))
    }

    private func identifiers(_ stack: TestStack) throws -> [String] {
        try stack.handoff.payloads.map { try #require((JSONSerialization.jsonObject(with: $0) as? [String: Any])?["identifier"] as? String) }
    }

    /// 渡したあと、WhatsAppに移って戻るまでを再現する。
    private func sendAndReturn(_ model: WhatsAppExportModel, _ stack: TestStack) async throws {
        let item = try #require(model.next), sent = stack.handoff.payloads.count
        let task = Task { await model.send(item) }
        while stack.handoff.payloads.count == sent { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.next == nil) // 戻るまで次には進めない。
        await model.send(model.items[0]) // 直接呼んでも割り込めない。
        #expect(stack.handoff.payloads.count == sent + 1)
        model.didBecomeActive() // アプリを離れていなければ完了とみなさない。
        #expect(model.current == item)
        model.didEnterBackground()
        model.didBecomeActive()
        #expect(model.current == nil)
        await task.value
    }

    @Test func sendsPacksInReverseOrderOneAtATime() async throws {
        let (stack, packs, defaults) = try await setUp(packs: 3)
        let model = WhatsAppExportModel(packs: packs, manager: stack.manager, store: .init(defaults: defaults), departureTimeout: .milliseconds(200))
        await model.prepare(margin: 56)
        for _ in 0..<3 { try await sendAndReturn(model, stack) }
        #expect(model.next == nil)
        #expect(try identifiers(stack) == packs.reversed().map { "\(WhatsAppExporter.identifierPrefix($0.id))m56.1" })
        #expect(model.items.allSatisfy { model.records[$0.id] == .unconfirmed })
        #expect(await stack.library.history().filter { $0.kind == .exportPack }.map(\.detail).reversed().map { String($0.suffix(9)) }
                == ["3パック中1番目）", "3パック中2番目）", "3パック中3番目）"].map { String($0.suffix(9)) })
    }

    @Test func reversesPartsWithinOnePack() async throws {
        let (stack, packs, defaults) = try await setUp(packs: 1, stickers: 32)
        let model = WhatsAppExportModel(packs: packs, manager: stack.manager, store: .init(defaults: defaults))
        await model.prepare(margin: 0)
        #expect(model.items.map(\.part.index) == [0, 1] && model.sendOrder.map(\.part.index) == [1, 0])
    }

    @Test func continuesAfterFailure() async throws {
        let (stack, packs, defaults) = try await setUp(packs: 2)
        let model = WhatsAppExportModel(packs: packs, manager: stack.manager, store: .init(defaults: defaults), departureTimeout: .milliseconds(200))
        await model.prepare(margin: 32)
        let first = try #require(model.next)

        stack.handoff.error = WhatsAppHandoffError.notInstalled
        await model.send(first)
        #expect(model.next == first && model.alertMessage != nil && model.records[first.id] == nil)

        stack.handoff.error = WhatsAppHandoffError.openFailed
        await model.send(first)
        #expect(model.failures[first.id] != nil && model.records[first.id] == nil)

        stack.handoff.error = nil
        #expect(model.next?.located.id == packs[0].id)
        try await sendAndReturn(model, stack)
        #expect(model.next == nil)
    }

    @Test func homeListsOnlyPacksNotExportedAnywhere() async throws {
        let (stack, packs, defaults) = try await setUp(packs: 3)
        let store = LibraryStore(repository: stack.library, exportManager: stack.manager, whatsAppRecords: .init(defaults: defaults))
        _ = try await stack.manager.exportToiMessage(packs[0])
        WhatsAppPackRecords(defaults: defaults).set("\(WhatsAppExporter.identifierPrefix(packs[1].id))m0.1", .unconfirmed)
        await store.reload()
        #expect(store.publishedIDs == [packs[0].id] && store.whatsAppIDs == [packs[1].id])
        #expect(store.unexported.map(\.id) == [packs[2].id])
    }

    @Test func failsWhenWhatsAppDoesNotOpen() async throws {
        let (stack, packs, defaults) = try await setUp(packs: 1)
        let model = WhatsAppExportModel(packs: packs, manager: stack.manager, store: .init(defaults: defaults), departureTimeout: .milliseconds(20))
        await model.prepare(margin: 0)
        await model.send(try #require(model.next))
        #expect(model.current == nil && model.failures.count == 1)
    }

    @Test func remembersMarkedPacksAndOlderMargins() async throws {
        let (stack, packs, defaults) = try await setUp(packs: 1)
        defaults.set(["\(WhatsAppExporter.identifierPrefix(packs[0].id))1"], forKey: "whatsAppAddedPacks") // 以前の版の記録
        let model = WhatsAppExportModel(packs: packs, manager: stack.manager, store: .init(defaults: defaults))
        await model.prepare(margin: 56)
        #expect(model.hasOlderVersion && model.next != nil)
        model.setAdded(model.items[0], true)
        #expect(model.next == nil)
        #expect(WhatsAppPackRecords(defaults: defaults).all[model.items[0].id] == .added)
        await model.prepare(margin: 88)
        #expect(model.next != nil) // 余白を変えたら別のパックとして渡せる。
    }
}

@Suite struct StoreLinkTests {
    @Test func buildsStoreURLOnlyFromValidIDs() {
        #expect(StickerSource(platform: .lineImported, productID: "11537").shareURL?.absoluteString
                == "https://store.line.me/stickershop/product/11537/ja")
        for id in ["", "0", "abc", "12/../3"] { #expect(StickerSource(platform: .lineImported, productID: id).shareURL == nil) }
    }
}
