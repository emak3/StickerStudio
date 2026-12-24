import CoreGraphics
import CryptoKit
import Foundation

/// 1つの自作スタンプに関するファイルの場所。
struct StudioFiles: Sendable {
    static let folder = "studio"
    let directory: URL

    init(pack: URL, stickerID: String) {
        directory = pack.appending(path: "\(Self.folder)/\(stickerID)", directoryHint: .isDirectory)
    }

    var assets: URL { directory.appending(path: "assets", directoryHint: .isDirectory) }
    var document: URL { directory.appending(path: "document.json") }
    var draft: URL { directory.appending(path: "draft.json") }
}

enum StudioError: LocalizedError {
    case packMissing, documentMissing, notEnoughFrames, tooManyFrames

    var errorDescription: String? {
        switch self {
        case .packMissing: "パックが見つかりません。削除された可能性があります。"
        case .documentMissing: "編集データを読み込めませんでした。"
        case .notEnoughFrames: "アニメーションには2枚以上の画像が必要です。"
        case .tooManyFrames: "1つのアニメーションに入れられるのは\(StickerEditDocument.maxFrames)コマまでです。"
        }
    }
}

/// スタンプ1つ分の、元になる画像と見た目。
struct StudioJob: Sendable {
    enum Source: Sendable, Hashable {
        case file(URL)
        /// 登録した顔。`folder` に写真とマスクがある。
        case head(PoseHead, folder: URL)
    }
    let source: Source
    var template: StickerTemplate?
    var clothes = StickerPalette.Clothes.blue
    var name: String { if case .file(let url) = source { url.lastPathComponent } else { template?.name ?? "" } }
}

struct StudioImportResult: Sendable {
    struct Failure: Sendable, Hashable { var name: String; var reason: String }
    var addedIDs: [String] = []
    var added: Int { addedIDs.count }
    /// 被写体を切り抜けず、元の画像のまま追加した数。
    var uncut = 0
    /// すでに同じ画像がパックにあるため、追加しなかったファイル。
    var duplicates: [URL] = []
    var failures: [Failure] = []
}

/// スタジオで作ったスタンプ1つ。編集途中のものも含む。
struct StudioProject: Identifiable, Hashable, Sendable {
    let pack: LocatedPack
    let sticker: Sticker
    /// 最後に編集した日時。
    let date: Date
    var isDraft = false
    var id: String { sticker.id }
    var name: String { sticker.metadata["name"] ?? pack.pack.title }
}

/// 自作パックの作成と編集。
///
/// 画像と編集レシピはこのアクターが管理し、`pack.json` は必ず `StickerLibraryRepository` を通して更新する。
actor StudioRepository {
    private let library: any StickerLibraryRepository
    let renderer = StickerRenderer()
    private let files = FileManager.default

    init(library: any StickerLibraryRepository) { self.library = library }

    // MARK: パック

    func createPack(title: String, author: String, source: StickerSource.Platform = .userCreated) async throws -> LocatedPack {
        let id = UUID()
        return try await library.create(StickerPack(
            id: id, title: title, author: author, publisher: nil, thumbnailFile: "", stickers: [],
            source: StickerSource(platform: source, productID: id.uuidString), importedAt: .now,
            originalMetadataFile: "", originalMetadata: [:], totalSize: 0, exportCapabilities: [], summary: nil, modifiedAt: nil))
    }

    func updateMetadata(_ id: UUID, title: String, author: String, summary: String) async throws -> LocatedPack {
        try await library.update(id) { pack in
            pack.title = title
            pack.author = author
            pack.summary = summary.isEmpty ? nil : summary
        }
    }

    func reorder(_ id: UUID, stickerIDs: [String]) async throws -> LocatedPack {
        try await library.update(id) { pack in
            let rank = Dictionary(stickerIDs.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            pack.stickers.sort { rank[$0.id, default: .max] < rank[$1.id, default: .max] }
            Self.refreshIcon(&pack)
        }
    }

    func setIcon(_ pack: LocatedPack, stickerID: String) async throws -> LocatedPack {
        let old = pack.pack.originalMetadata["customIcon"]
        let result = try await library.update(pack.id) { pack in
            pack.originalMetadata["customIcon"] = nil
            pack.originalMetadata["iconStickerID"] = stickerID
            Self.refreshIcon(&pack)
        }
        if let old { try? files.removeItem(at: pack.directory.appending(path: old)) }
        return result
    }

    func setIcon(_ pack: LocatedPack, image url: URL) async throws -> LocatedPack {
        let info = try AssetLoader.inspect(url)
        let frame = EditFrame(asset: url.lastPathComponent, width: info.width, height: info.height, contentHash: "")
        let image = try await renderer.sourceImage(frame, assets: url.deletingLastPathComponent())
        let name = "icon-\(Self.token()).png", old = pack.pack.originalMetadata["customIcon"]
        try ImageEncoder.png(Raster(image, width: 240, height: 240)).write(to: pack.directory.appending(path: name), options: .atomic)
        let result = try await library.update(pack.id) { pack in
            pack.originalMetadata["customIcon"] = name
            Self.refreshIcon(&pack)
        }
        if let old { try? files.removeItem(at: pack.directory.appending(path: old)) }
        return result
    }

    /// アイコンに選んだスタンプが編集・削除されても、必ず存在する画像を指すようにする。
    static func refreshIcon(_ pack: inout StickerPack) {
        if let custom = pack.originalMetadata["customIcon"] { pack.thumbnailFile = custom; return }
        let chosen = pack.originalMetadata["iconStickerID"].flatMap { id in pack.stickers.first { $0.id == id } }
        pack.thumbnailFile = (chosen ?? pack.stickers.first)?.thumbnailFile ?? ""
    }

    // MARK: スタンプの追加

    /// 画像を1枚ずつスタンプにする。1枚の失敗で全体を止めない。
    func addImages(_ urls: [URL], to pack: LocatedPack, allowsDuplicates: Bool = false, template: StickerTemplate? = nil, cutsOut: Bool = false, isSample: Bool = false,
                   progress: @Sendable (Double) -> Void = { _ in }) async throws -> StudioImportResult {
        try await add(urls.map { StudioJob(source: .file($0), template: template) }, to: pack, allowsDuplicates: allowsDuplicates, cutsOut: cutsOut, isSample: isSample, progress: progress)
    }

    /// 画像ごとに見た目を変えて、まとめてスタンプにする。
    func add(_ jobs: [StudioJob], to pack: LocatedPack, allowsDuplicates: Bool = false, cutsOut: Bool = false, isSample: Bool = false,
             progress: @Sendable (Double) -> Void = { _ in }) async throws -> StudioImportResult {
        var result = StudioImportResult()
        var known = hashes(in: pack)
        for (index, job) in jobs.enumerated() {
            try Task.checkCancellation()
            let template = job.template
            do {
                guard case .file(let url) = job.source else {
                    result.addedIDs.append(try await addPose(job, to: pack))
                    progress(Double(index + 1) / Double(jobs.count))
                    continue
                }
                let info = try AssetLoader.inspect(url), hash = try Self.hash(url)
                if !allowsDuplicates, known.contains(hash) { result.duplicates.append(url); continue }
                let id = UUID().uuidString, store = StudioFiles(pack: pack.directory, stickerID: id)
                do {
                    var document = StickerEditDocument(frames: try importAsset(url, info: info, hash: hash, into: store))
                    document.animation.loopCount = info.loopCount
                    if isSample, let template { document.sample = template.cutsOutSubject ? .cutout : .photo }
                    if try await !apply(template, cutsOut: cutsOut, to: &document, store: store) { result.uncut += 1 }
                    _ = try await save(document, stickerID: id, in: pack)
                } catch {
                    try? files.removeItem(at: store.directory)
                    throw error
                }
                known.insert(hash)
                result.addedIDs.append(id)
            } catch where error.isCancellation {
                throw error
            } catch {
                result.failures.append(.init(name: job.name, reason: error.localizedDescription))
            }
            progress(Double(index + 1) / Double(jobs.count))
        }
        return result
    }

    /// 登録した顔を、ポーズに乗せたスタンプにする。写真とマスクも写すので、あとから切り抜きを直せる。
    private func addPose(_ job: StudioJob, to pack: LocatedPack) async throws -> String {
        guard case .head(var head, let folder) = job.source, let template = job.template else { throw StudioError.documentMissing }
        let id = UUID().uuidString, store = StudioFiles(pack: pack.directory, stickerID: id)
        do {
            try files.createDirectory(at: store.assets, withIntermediateDirectories: true)
            func copy(_ file: String, _ name: String) throws -> String {
                let name = "\(name).\((file as NSString).pathExtension)"
                try files.copyItem(at: folder.appending(path: file), to: store.assets.appending(path: name))
                return name
            }
            head.frame.id = UUID()
            head.frame.asset = try copy(head.frame.asset, Self.token())
            for index in head.frame.background.masks.indices { head.frame.background.masks[index].file = try copy(head.frame.background.masks[index].file, "mask-\(Self.token())") }
            var document = StickerEditDocument(frames: [head.frame])
            template.apply(to: &document, head: head, clothes: job.clothes)
            _ = try await save(document, stickerID: id, in: pack)
            return id
        } catch {
            try? files.removeItem(at: store.directory)
            throw error
        }
    }

    /// 複数の画像を1つのアニメーションにまとめる。
    /// - Parameters:
    ///   - delay: 1コマの長さ。nilなら、画像に決まっている長さを使う。
    ///   - tracksSubject: 同じ被写体を追いかけて、背景を取り除くか。
    /// - Returns: 被写体が見つからず、背景を残したときは `isUncut` がtrue。
    func addAnimation(_ urls: [URL], to pack: LocatedPack, delay: Double? = nil, tracksSubject: Bool = false, progress: @Sendable (Double) -> Void = { _ in }) async throws -> (id: String, isUncut: Bool) {
        let id = UUID().uuidString, store = StudioFiles(pack: pack.directory, stickerID: id)
        do {
            var frames = try urls.flatMap { try importAsset($0, info: AssetLoader.inspect($0), hash: Self.hash($0), into: store) }
            guard frames.count > 1 else { throw StudioError.notEnoughFrames }
            guard frames.count <= StickerEditDocument.maxFrames else { throw StudioError.tooManyFrames }
            if let delay { for index in frames.indices { frames[index].delay = delay } }
            var document = StickerEditDocument(frames: frames), isUncut = false
            if tracksSubject {
                var masks: [MaskImage?] = [], last: MaskImage?
                for (index, frame) in frames.enumerated() {
                    try Task.checkCancellation()
                    let image = try await renderer.sourceImage(frame, assets: store.assets)
                    var found: [DetectedSubject] = []
                    do { found = try await SubjectDetector.detect(in: image) } catch is SubjectDetectionError {}
                    let mask = SubjectTracker.choose(found, after: last)
                    masks.append(mask)
                    last = mask ?? last
                    progress(Double(index + 1) / Double(frames.count) * 0.8)
                }
                if let steady = SubjectTracker.steady(masks) {
                    for (index, mask) in steady.enumerated() {
                        document.frames[index].background.masks = [.init(file: try write(mask, to: store), kind: .automatic)]
                        document.frames[index].background.isEnabled = true
                        document.frames[index].background.useRecommendedEdges()
                    }
                    document.canvas.fit(try await renderer.placement(of: document, assets: store.assets))
                } else { isUncut = true }
            }
            _ = try await save(document, stickerID: id, in: pack) { progress((tracksSubject ? 0.8 : 0) + $0 * (tracksSubject ? 0.2 : 1)) }
            return (id, isUncut)
        } catch {
            try? files.removeItem(at: store.directory)
            throw error
        }
    }

    /// 被写体を切り抜き、テンプレートの見た目にする。
    /// - Returns: 切り抜きを求められたのに、被写体が見つからなかったらfalse。
    private func apply(_ template: StickerTemplate?, cutsOut: Bool, to document: inout StickerEditDocument, store: StudioFiles) async throws -> Bool {
        var cut = 0
        if cutsOut {
            for index in document.frames.indices {
                try Task.checkCancellation()
                do {
                    let masks = try await SubjectDetector.detect(in: try await renderer.sourceImage(document.frames[index], assets: store.assets))
                    document.frames[index].background.masks = try masks.map { .init(file: try write($0.mask, to: store), kind: $0.kind) }
                    document.frames[index].background.isEnabled = true
                    document.frames[index].background.useRecommendedEdges()
                    cut += 1
                } catch is SubjectDetectionError {}
            }
        }
        if let template {
            template.style(&document)
            // 切り抜くと絵が小さく残るので、縁取りの幅を決めてから枠に合わせる。
            if cut > 0 { document.canvas.fit(try await renderer.placement(of: document, assets: store.assets)) }
            template.arrange(&document.canvas)
        } else if cut > 0 {
            document.canvas.fit(try await renderer.placement(of: document, assets: store.assets))
        }
        return !cutsOut || cut == document.frames.count
    }

    /// 編集中のスタンプにコマを足す。レシピに反映するのは呼び出し側。
    func importFrames(_ urls: [URL], stickerID: String, in pack: LocatedPack) throws -> [EditFrame] {
        let store = StudioFiles(pack: pack.directory, stickerID: stickerID)
        return try urls.flatMap { try importAsset($0, info: AssetLoader.inspect($0), hash: Self.hash($0), into: store) }
    }

    /// 元画像だけを差し替える。縁取りや文字などの設定は引き継ぎ、画像に合わせて描いた切り抜きは初期化する。
    func replaceImage(_ stickerID: String, with url: URL, in pack: LocatedPack) async throws -> LocatedPack {
        let store = StudioFiles(pack: pack.directory, stickerID: stickerID)
        var (document, _) = try load(stickerID, in: pack)
        let info = try AssetLoader.inspect(url)
        document.frames = try importAsset(url, info: info, hash: Self.hash(url), into: store)
        document.animation.loopCount = info.loopCount
        document.sample = nil
        for index in document.layers.indices { document.layers[index].frameID = nil }
        return try await save(document, stickerID: stickerID, in: pack)
    }

    /// 編集中のスタンプに画像のレイヤーを足すための素材。動く画像は、最初のコマだけを使う。
    func importLayer(_ url: URL, stickerID: String, in pack: LocatedPack) throws -> EditFrame {
        try importAsset(url, info: AssetLoader.inspect(url), hash: Self.hash(url), into: StudioFiles(pack: pack.directory, stickerID: stickerID))[0]
    }

    /// 選んだスタンプに、同じテンプレートの見た目を付ける。1つの失敗で全体を止めない。
    func apply(_ template: StickerTemplate, to stickerIDs: [String], in pack: LocatedPack, progress: @Sendable (Double) -> Void = { _ in }) async throws -> (pack: LocatedPack, failed: Int) {
        var (current, failed) = (pack, 0)
        for (index, id) in stickerIDs.enumerated() {
            try Task.checkCancellation()
            do {
                let document = try await renderer.restyled(load(id, in: current).document, with: template, assets: StudioFiles(pack: current.directory, stickerID: id).assets)
                current = try await save(document, stickerID: id, in: current)
            } catch where error.isCancellation { throw error } catch { failed += 1 }
            progress(Double(index + 1) / Double(stickerIDs.count))
        }
        return (current, failed)
    }

    /// テンプレートを使ったときの見え方。nilなら今の見え方。
    func preview(_ template: StickerTemplate?, stickerID: String, in pack: LocatedPack) async throws -> CGImage {
        var document = try load(stickerID, in: pack).document
        let assets = StudioFiles(pack: pack.directory, stickerID: stickerID).assets
        if let template { document = try await renderer.restyled(document, with: template, assets: assets) }
        return try await renderer.render(document, frame: 0, assets: assets).cgImage()
    }

    private func importAsset(_ url: URL, info: StudioAssetInfo, hash: String, into store: StudioFiles) throws -> [EditFrame] {
        try files.createDirectory(at: store.assets, withIntermediateDirectories: true)
        let name = "\(Self.token()).\(info.fileExtension)"
        try files.copyItem(at: url, to: store.assets.appending(path: name))
        let frame = EditFrame(asset: name, width: info.width, height: info.height, contentHash: hash)
        guard info.delays.count > 1 else { return [frame] }
        return info.delays.enumerated().map { index, delay in
            var frame = frame
            frame.id = UUID()
            frame.assetIndex = index
            frame.delay = delay
            return frame
        }
    }

    private func hashes(in pack: LocatedPack) -> Set<String> {
        Set(pack.pack.stickers.flatMap { sticker in (try? load(sticker.id, in: pack).document.frames.map(\.contentHash)) ?? [] })
    }

    static func hash(_ url: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: url, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
    }

    private static func token() -> String { String(UUID().uuidString.prefix(8)).lowercased() }

    // MARK: 編集レシピ

    /// 編集途中のレシピがあればそれを、なければ保存済みのレシピを返す。
    func load(_ stickerID: String, in pack: LocatedPack) throws -> (document: StickerEditDocument, isDraft: Bool) {
        let store = StudioFiles(pack: pack.directory, stickerID: stickerID)
        if let draft = try? JSONFile.read(StickerEditDocument.self, from: store.draft), !draft.frames.isEmpty { return (draft, true) }
        guard let document = try? JSONFile.read(StickerEditDocument.self, from: store.document), !document.frames.isEmpty
        else { throw StudioError.documentMissing }
        return (document, false)
    }

    func savedDocument(_ stickerID: String, in pack: LocatedPack) -> StickerEditDocument? {
        try? JSONFile.read(StickerEditDocument.self, from: StudioFiles(pack: pack.directory, stickerID: stickerID).document)
    }

    func saveDraft(_ document: StickerEditDocument, stickerID: String, in pack: LocatedPack) throws {
        var document = document
        document.lastModified = .now
        try JSONFile.write(document, to: StudioFiles(pack: pack.directory, stickerID: stickerID).draft)
    }

    func discardDraft(_ stickerID: String, in pack: LocatedPack) throws {
        let store = StudioFiles(pack: pack.directory, stickerID: stickerID)
        try files.removeIfExists(store.draft)
        if let document = savedDocument(stickerID, in: pack) { removeUnusedAssets(store, keeping: document) }
    }

    /// 編集途中のまま閉じたスタンプ。
    nonisolated func draftIDs(in pack: LocatedPack) -> Set<String> {
        Set(pack.pack.stickers.map(\.id).filter {
            FileManager.default.fileExists(atPath: StudioFiles(pack: pack.directory, stickerID: $0).draft.path)
        })
    }

    /// 自作のスタンプ。最近編集した順。
    nonisolated static func projects(in packs: [LocatedPack]) -> [StudioProject] {
        packs.flatMap { located in
            located.pack.stickers.compactMap { sticker in
                let store = StudioFiles(pack: located.directory, stickerID: sticker.id)
                let edited = { (url: URL) in (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate }
                let draft = edited(store.draft)
                return (draft ?? edited(store.document)).map { StudioProject(pack: located, sticker: sticker, date: $0, isDraft: draft != nil) }
            }
        }
        .sorted { $0.date > $1.date }
    }

    /// スタンプの名前を変える。空にすると名前を外す。画像は変わらない。
    func rename(_ stickerID: String, to name: String, in pack: LocatedPack) async throws -> LocatedPack {
        let store = StudioFiles(pack: pack.directory, stickerID: stickerID)
        for url in [store.document, store.draft] {
            guard var document = try? JSONFile.read(StickerEditDocument.self, from: url) else { continue }
            document.name = name
            try JSONFile.write(document, to: url)
        }
        return try await library.update(pack.id) { pack in
            guard let index = pack.stickers.firstIndex(where: { $0.id == stickerID }) else { return }
            pack.stickers[index].metadata["name"] = name.isEmpty ? nil : name
        }
    }

    func addMask(_ mask: MaskImage, stickerID: String, in pack: LocatedPack) throws -> String {
        try write(mask, to: StudioFiles(pack: pack.directory, stickerID: stickerID))
    }

    private func write(_ mask: MaskImage, to store: StudioFiles) throws -> String {
        try files.createDirectory(at: store.assets, withIntermediateDirectories: true)
        let name = "mask-\(Self.token()).png"
        try mask.png().write(to: store.assets.appending(path: name), options: .atomic)
        return name
    }

    // MARK: 保存

    /// 元画像からレンダリングし直して、スタンプとして保存する。
    @discardableResult
    func save(_ document: StickerEditDocument, stickerID: String, in pack: LocatedPack,
              progress: @Sendable (Double) -> Void = { _ in }) async throws -> LocatedPack {
        var document = document
        document.lastModified = .now
        let store = StudioFiles(pack: pack.directory, stickerID: stickerID)
        let output = try await renderer.export(document, assets: store.assets, progress: progress)
        let info = try ImageInspector.inspect(output.data)

        for folder in ["originals", "thumbnails"] {
            try files.createDirectory(at: pack.directory.appending(path: folder), withIntermediateDirectories: true)
        }
        let name = "\(stickerID)-\(Self.token()).png"
        let original = "originals/\(name)", thumbnail = "thumbnails/\(name)"
        try output.data.write(to: pack.directory.appending(path: original), options: .atomic)
        try output.thumbnail.write(to: pack.directory.appending(path: thumbnail), options: .atomic)
        try JSONFile.write(document, to: store.document)

        let sticker = Self.sticker(stickerID, document: document, info: info, original: original, thumbnail: thumbnail)
        let result: LocatedPack
        do {
            result = try await library.update(pack.id) { pack in
                if let index = pack.stickers.firstIndex(where: { $0.id == stickerID }) { pack.stickers[index] = sticker } else { pack.stickers.append(sticker) }
                Self.refreshIcon(&pack)
            }
        } catch {
            for file in [original, thumbnail] { try? files.removeItem(at: pack.directory.appending(path: file)) }
            throw error
        }
        try files.removeIfExists(store.draft)
        removeRenderings(of: stickerID, in: pack.directory, except: name)
        removeUnusedAssets(store, keeping: document)
        return result
    }

    static func sticker(_ id: String, document: StickerEditDocument, info: ImageInfo, original: String, thumbnail: String) -> Sticker {
        var metadata = ["loopCount": String(info.loopCount)]
        if !document.name.isEmpty { metadata["name"] = document.name }
        return Sticker(id: id, originalFile: original, stillFile: nil, soundFile: nil, thumbnailFile: thumbnail,
                       originalFormat: info.format, isAnimated: info.isAnimated, width: info.width, height: info.height,
                       fileSize: info.fileSize, frameCount: info.frameCount, duration: info.duration, metadata: metadata)
    }

    func duplicate(_ stickerID: String, in pack: LocatedPack) async throws -> LocatedPack {
        let id = UUID().uuidString
        let source = StudioFiles(pack: pack.directory, stickerID: stickerID), target = StudioFiles(pack: pack.directory, stickerID: id)
        let document = try load(stickerID, in: pack).document
        try files.copyItem(at: source.directory, to: target.directory)
        do {
            _ = try await save(document, stickerID: id, in: pack)
        } catch {
            try? files.removeItem(at: target.directory)
            throw error
        }
        return try await library.update(pack.id) { pack in // 元のスタンプのすぐ後ろに並べる。
            guard let from = pack.stickers.firstIndex(where: { $0.id == id }),
                  let after = pack.stickers.firstIndex(where: { $0.id == stickerID }) else { return }
            pack.stickers.insert(pack.stickers.remove(at: from), at: after + 1)
        }
    }

    func deleteStickers(_ ids: Set<String>, in pack: LocatedPack) async throws -> LocatedPack {
        let result = try await library.update(pack.id) { pack in
            pack.stickers.removeAll { ids.contains($0.id) }
            Self.refreshIcon(&pack)
        }
        for id in ids {
            try? files.removeItem(at: StudioFiles(pack: pack.directory, stickerID: id).directory)
            removeRenderings(of: id, in: pack.directory, except: nil)
        }
        return result
    }

    private func removeRenderings(of stickerID: String, in directory: URL, except name: String?) {
        for folder in ["originals", "thumbnails"] {
            let folder = directory.appending(path: folder)
            for file in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where file.hasPrefix("\(stickerID)-") && file != name {
                try? files.removeItem(at: folder.appending(path: file))
            }
        }
    }

    private func removeUnusedAssets(_ store: StudioFiles, keeping document: StickerEditDocument) {
        let used = document.referencedFiles
        for file in (try? files.contentsOfDirectory(atPath: store.assets.path)) ?? [] where !used.contains(file) {
            try? files.removeItem(at: store.assets.appending(path: file))
        }
    }

    // MARK: 復旧

    /// 管理情報が壊れたパックを、編集レシピと保存済みの画像から作り直す。
    static func rebuild(_ id: UUID, in directory: URL) -> StickerPack? {
        let files = FileManager.default, studio = directory.appending(path: StudioFiles.folder)
        guard let ids = try? files.contentsOfDirectory(atPath: studio.path) else { return nil }
        let originals = (try? files.contentsOfDirectory(atPath: directory.appending(path: "originals").path)) ?? []
        let entries: [(Date, Sticker)] = ids.compactMap { stickerID in
            let store = StudioFiles(pack: directory, stickerID: stickerID)
            guard let document = try? JSONFile.read(StickerEditDocument.self, from: store.document),
                  let name = originals.first(where: { $0.hasPrefix("\(stickerID)-") }),
                  let info = try? ImageInspector.inspect(directory.appending(path: "originals/\(name)")) else { return nil }
            restoreThumbnail(name, in: directory)
            let created = (try? store.directory.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .now
            return (created, sticker(stickerID, document: document, info: info, original: "originals/\(name)", thumbnail: "thumbnails/\(name)"))
        }
        guard !entries.isEmpty else { return nil }
        var pack = StickerPack(
            id: id, title: "復元したパック", author: "作者不明", publisher: nil, thumbnailFile: "", stickers: entries.sorted { $0.0 < $1.0 }.map(\.1),
            source: StickerSource(platform: .userCreated, productID: id.uuidString), importedAt: .now, originalMetadataFile: "",
            originalMetadata: [:], totalSize: files.directorySize(directory), exportCapabilities: [], summary: nil, modifiedAt: .now)
        refreshIcon(&pack)
        return pack
    }

    static func restoreThumbnail(_ name: String, in directory: URL) {
        let target = directory.appending(path: "thumbnails/\(name)")
        guard !FileManager.default.fileExists(atPath: target.path) else { return }
        try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? ImageEncoder.thumbnail(of: directory.appending(path: "originals/\(name)"), maxPixel: 240).write(to: target, options: .atomic)
    }
}
