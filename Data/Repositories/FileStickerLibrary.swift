import Foundation

/// ファイルシステム上のライブラリ。
///
/// パックごとに独立したディレクトリと `pack.json` を持つので、1つが壊れても他に影響しない。
/// 取り込みはステージング領域で完成させてから名前の変更だけで反映するため、
/// 途中で中断しても不完全なパックは残らない。
actor FileStickerLibrary: StickerLibraryRepository {
    private let layout: StorageLayout
    private let evaluate: @Sendable (StickerPack) -> [ExportCapability]
    private let files = FileManager.default
    private var isPrepared = false
    private let startedAt = Date()
    private var lastReport = IntegrityReport()

    init(layout: StorageLayout, evaluate: @escaping @Sendable (StickerPack) -> [ExportCapability]) {
        self.layout = layout
        self.evaluate = evaluate
    }

    private func prepare() throws {
        guard !isPrepared else { return }
        try layout.createDirectories()
        // 前回の起動中に中断されたインポートの残骸を消す。
        // 共有シートから起動した直後は、すでに今回のインポートが始まっていることがあるので残す。
        for url in contents(layout.staging) {
            let created = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate
            if let created, created < startedAt { try? files.removeItem(at: url) }
        }
        isPrepared = true
    }

    private func contents(_ url: URL) -> [URL] {
        (try? files.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
    }

    // MARK: パック

    func loadPacks() throws -> [LocatedPack] {
        try prepare()
        var report = IntegrityReport()
        var packs: [LocatedPack] = []
        // 読めないときに、空のライブラリとして扱わない。
        for directory in try files.contentsOfDirectory(at: layout.packs, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
            guard let id = UUID(uuidString: directory.lastPathComponent) else { continue }
            report.checkedPacks += 1
            if let (pack, recovered) = readPack(id, in: directory) {
                if recovered { report.recovered.append(pack.title) }
                packs.append(LocatedPack(pack: pack, directory: directory))
            } else {
                report.damaged.append(directory.lastPathComponent)
            }
        }
        lastReport = report
        let order = (try? JSONFile.read([UUID].self, from: layout.orderFile)) ?? []
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return packs.sorted {
            let (a, b) = (rank[$0.id] ?? -1, rank[$1.id] ?? -1) // 未登録（新規）は先頭。
            return a == b ? $0.pack.importedAt > $1.pack.importedAt : a < b
        }
    }

    /// 管理情報 → バックアップ → 元画像からの再構築、の順に読み取りを試す。
    private func readPack(_ id: UUID, in directory: URL) -> (StickerPack, recovered: Bool)? {
        let main = directory.appending(path: PackBuilder.packFile)
        if let pack = try? JSONFile.read(StickerPack.self, from: main), pack.id == id { return (pack, false) }
        if let pack = try? JSONFile.read(StickerPack.self, from: directory.appending(path: PackBuilder.packBackupFile)), pack.id == id {
            try? JSONFile.write(pack, to: main)
            return (pack, true)
        }
        return rebuild(id, in: directory).map { ($0, true) }
    }

    private func rebuild(_ id: UUID, in directory: URL) -> StickerPack? {
        if var pack = StudioRepository.rebuild(id, in: directory) {
            pack.exportCapabilities = evaluate(pack)
            try? write(pack, in: directory)
            return pack
        }
        guard let data = try? Data(contentsOf: directory.appending(path: PackBuilder.metadataFile)), let info = productInfo(data) else { return nil }
        let created = (try? directory.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .now
        guard var pack = try? PackBuilder.build(in: directory, info: info, id: id, importedAt: created) else { return nil }
        pack.originalMetadata["skippedCount"] = nil // 選ばなかったスタンプと区別できない。
        pack.exportCapabilities = evaluate(pack)
        try? write(pack, in: directory)
        return pack
    }

    /// 保存してある取得元の情報を、サービスごとの形に合わせて読む。
    private func productInfo(_ data: Data) -> ProductInfo? {
        struct LINEHeader: Decodable { var packageId: Int64 }
        let decoder = JSONDecoder()
        if let header = try? decoder.decode(LINEHeader.self, from: data) {
            return try? ProductInfoParser().parse(data, expectedID: String(header.packageId))
        }
        return (try? decoder.decode(SignalPackRecord.self, from: data))?.productInfo(rawData: data)
    }

    private func write(_ pack: StickerPack, in directory: URL) throws {
        try JSONFile.write(pack, to: directory.appending(path: PackBuilder.packFile))
        try JSONFile.write(pack, to: directory.appending(path: PackBuilder.packBackupFile))
    }

    func savedStickers(for source: StickerSource) -> Set<String> {
        guard let existing = try? loadPacks().first(where: { $0.pack.source == source }) else { return [] }
        return readableStickers(in: existing)
    }

    private func readableStickers(in located: LocatedPack) -> Set<String> {
        Set(located.pack.stickers.filter { (try? ImageInspector.inspect(located.originalURL($0))) != nil }.map(\.id))
    }

    func commit(_ staged: LocatedPack, selecting ids: Set<String>) throws -> LocatedPack {
        try prepare()
        if let existing = try loadPacks().first(where: { $0.pack.source == staged.pack.source }) { return try add(ids, of: staged, to: existing) }
        var pack = staged.pack
        pack.stickers = pack.stickers.filter { ids.contains($0.id) }
        guard let first = pack.stickers.first else { throw PackBuildError.noUsableStickers }
        for sticker in staged.pack.stickers where !ids.contains(sticker.id) {
            for file in sticker.files { try files.removeIfExists(staged.directory.appending(path: file)) }
        }
        if !files.fileExists(atPath: staged.directory.appending(path: pack.thumbnailFile).path) { pack.thumbnailFile = first.thumbnailFile }
        pack.importedAt = .now
        pack.totalSize = files.directorySize(staged.directory)
        pack.exportCapabilities = evaluate(pack)
        try write(pack, in: staged.directory)
        let destination = layout.pack(pack.id)
        try files.moveItem(at: staged.directory, to: destination)
        return LocatedPack(pack: pack, directory: destination)
    }

    /// 保存済みのパックの写しに、足りないスタンプだけを加えてから入れ替える。
    private func add(_ ids: Set<String>, of staged: LocatedPack, to existing: LocatedPack) throws -> LocatedPack {
        defer { try? files.removeItem(at: staged.directory) }
        let kept = readableStickers(in: existing)
        let added = staged.pack.stickers.filter { ids.contains($0.id) && !kept.contains($0.id) }
        guard !added.isEmpty else { return existing }

        let directory = layout.staging.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        do {
            try files.copyItem(at: existing.directory, to: directory)
            for file in added.flatMap(\.files) {
                try files.removeIfExists(directory.appending(path: file))
                try files.copyItem(at: staged.directory.appending(path: file), to: directory.appending(path: file))
            }
            var pack = existing.pack
            let replaced = Set(added.map(\.id)), current = pack.stickers.filter { !replaced.contains($0.id) }
            let rank = Dictionary(staged.pack.stickers.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
            // 取得元と同じ順に並べる。取得元からなくなったものは、最後に残す。
            pack.stickers = (current + added).enumerated().sorted { (rank[$0.element.id] ?? .max, $0.offset) < (rank[$1.element.id] ?? .max, $1.offset) }.map(\.element)
            pack.originalMetadata["skippedCount"] = staged.pack.originalMetadata["skippedCount"]
            pack.modifiedAt = .now
            pack.totalSize = files.directorySize(directory)
            pack.exportCapabilities = evaluate(pack)
            try write(pack, in: directory)
            _ = try files.replaceItemAt(existing.directory, withItemAt: directory)
            return LocatedPack(pack: pack, directory: existing.directory)
        } catch {
            try? files.removeItem(at: directory)
            throw error
        }
    }

    func create(_ pack: StickerPack) throws -> LocatedPack {
        try prepare()
        let directory = layout.pack(pack.id)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        var pack = pack
        pack.exportCapabilities = evaluate(pack)
        try write(pack, in: directory)
        return LocatedPack(pack: pack, directory: directory)
    }

    func update(_ id: UUID, _ change: @Sendable (inout StickerPack) throws -> Void) throws -> LocatedPack {
        let directory = layout.pack(id)
        guard var (pack, _) = readPack(id, in: directory) else { throw StudioError.packMissing }
        try change(&pack)
        pack.modifiedAt = .now
        pack.totalSize = files.directorySize(directory)
        pack.exportCapabilities = evaluate(pack)
        try write(pack, in: directory)
        return LocatedPack(pack: pack, directory: directory)
    }

    func delete(_ id: UUID) throws {
        try files.removeIfExists(layout.iMessagePack(id))
        for platform in ExportPlatform.allCases {
            try files.removeIfExists(layout.prepared.appending(path: "\(platform.rawValue)/\(id.uuidString)"))
        }
        try files.removeIfExists(layout.pack(id))
    }

    func saveOrder(_ ids: [UUID]) throws {
        try prepare()
        try JSONFile.write(ids, to: layout.orderFile)
        try IMessageCatalog(layout: layout).saveOrder(ids)
    }

    // MARK: 履歴

    func history() -> [HistoryEntry] {
        (try? JSONFile.read([HistoryEntry].self, from: layout.historyFile)) ?? []
    }

    func record(_ entry: HistoryEntry) {
        try? prepare()
        try? JSONFile.write(Array(([entry] + history()).prefix(300)), to: layout.historyFile)
    }

    func clearHistory() { try? files.removeIfExists(layout.historyFile) }

    // MARK: 容量

    func storageUsage() -> StorageUsage {
        var usage = StorageUsage()
        for directory in contents(layout.packs) {
            let size = files.directorySize(directory)
            usage.originals += size
            if let id = UUID(uuidString: directory.lastPathComponent) { usage.perPack[id] = size }
        }
        usage.iMessage = files.directorySize(layout.iMessage)
        usage.cache = files.directorySize(layout.prepared)
        return usage
    }

    /// 作り直せる変換結果だけを消す。元画像とiMessageに公開中のスタンプには触れない。
    func clearCache() throws {
        for url in contents(layout.prepared) { try files.removeItem(at: url) }
    }

    /// 管理情報だけでなく、参照先の画像が実在し、読めることまで確かめる。
    func verifyIntegrity() throws -> IntegrityReport {
        let packs = try loadPacks()
        var report = lastReport
        for located in packs {
            let broken = located.pack.stickers.contains { (try? ImageInspector.inspect(located.originalURL($0))) == nil }
            if broken { report.damaged.append(located.pack.title); continue }
            let missingThumbnails = located.pack.stickers.contains { !files.fileExists(atPath: located.thumbnailURL($0).path) }
            if missingThumbnails, located.pack.source.isEditable {
                for sticker in located.pack.stickers {
                    StudioRepository.restoreThumbnail(URL(filePath: sticker.originalFile).lastPathComponent, in: located.directory)
                }
                report.recovered.append(located.pack.title)
            } else if missingThumbnails, let pack = rebuild(located.id, in: located.directory) { report.recovered.append(pack.title) }
        }
        // 元のパックが消えているのに残っている公開データを片付ける。
        let ids = Set(packs.map(\.id))
        for directory in contents(layout.iMessage) {
            if let id = UUID(uuidString: directory.lastPathComponent), !ids.contains(id),
               !files.fileExists(atPath: layout.pack(id).path) { try? files.removeItem(at: directory) }
        }
        return report
    }
}
