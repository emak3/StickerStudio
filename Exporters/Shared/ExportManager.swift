import Foundation

enum ExportError: LocalizedError {
    case nothingToExport, sharingUnavailable, sourceMissing

    var errorDescription: String? {
        switch self {
        case .nothingToExport: "書き出せるスタンプがありません。"
        case .sharingUnavailable: "App Groupを利用できない署名でインストールされているため、iMessageにスタンプを渡せません。「設定」の「iMessageとの共有」を確認してください。"
        case .sourceMissing: "パックが見つかりません。削除された可能性があります。"
        }
    }
}

/// 書き出しの窓口。変換結果の保管と再利用を受け持ち、形式ごとの判断は各Exporterに任せる。
actor ExportManager {
    private let exporters: [ExportPlatform: any StickerExporter]
    private let layout: StorageLayout
    private let library: any StickerLibraryRepository
    private let isShared: Bool
    private let handoff: any WhatsAppHandingOff
    private let files = FileManager.default

    init(exporters: [any StickerExporter], layout: StorageLayout, library: any StickerLibraryRepository,
         isShared: Bool, handoff: any WhatsAppHandingOff) {
        self.exporters = Dictionary(uniqueKeysWithValues: exporters.map { ($0.platform, $0) })
        self.layout = layout
        self.library = library
        self.isShared = isShared
        self.handoff = handoff
    }

    private static let recordName = "export.json"

    private func cacheDirectory(_ platform: ExportPlatform, _ id: UUID) -> URL {
        layout.prepared.appending(path: "\(platform.rawValue)/\(id.uuidString)", directoryHint: .isDirectory)
    }

    // MARK: 検証と変換

    nonisolated func capabilities(of platform: ExportPlatform) -> ExporterCapabilities? { exporters[platform]?.capabilities() }

    /// 変換せずに分かる可否。
    nonisolated func validateExport(_ pack: StickerPack, to platform: ExportPlatform) -> ExportCapability {
        guard let exporter = exporters[platform] else {
            return ExportCapability(platform: platform, isSupported: false, reason: "対応していない書き出し先です。")
        }
        return exporter.validate(pack: pack)
    }

    /// 変換を済ませ、枚数・容量・非対応の理由を確定させる。有効な変換結果があれば再利用する。
    func optimizeAssets(_ pack: LocatedPack, for platform: ExportPlatform, options: ExportOptions,
                        progress: @escaping ProgressHandler) async throws -> PreparedExport {
        if let (existing, _) = existingExport(pack, platform, options) { return existing }
        guard let exporter = exporters[platform] else { throw ExportError.nothingToExport }
        guard files.fileExists(atPath: pack.directory.path) else { throw ExportError.sourceMissing }

        let work = layout.staging.appending(path: "export-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: work) }
        let export = try await exporter.export(pack: pack, to: work, options: options, progress: progress)
        try JSONFile.write(export, to: work.appending(path: Self.recordName))

        let destination = cacheDirectory(platform, pack.id)
        try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.removeIfExists(destination)
        try files.moveItem(at: work, to: destination)
        return export
    }

    /// 変換済みの画像が置かれたディレクトリ。
    func preparedDirectory(_ pack: LocatedPack, for platform: ExportPlatform, options: ExportOptions) -> URL? {
        existingExport(pack, platform, options)?.1
    }

    func calculateExportSize(_ export: PreparedExport) -> Int { export.totalSize }

    private func existingExport(_ pack: LocatedPack, _ platform: ExportPlatform, _ options: ExportOptions) -> (PreparedExport, URL)? {
        var candidates = [cacheDirectory(platform, pack.id)]
        if platform == .iMessage { candidates.append(layout.iMessagePack(pack.id)) }
        for directory in candidates {
            guard let export = try? JSONFile.read(PreparedExport.self, from: directory.appending(path: Self.recordName)),
                  export.version == PreparedExport.currentVersion, export.packImportedAt == pack.pack.contentDate,
                  export.optionsKey == options.key(for: platform),
                  export.stickers.compactMap(\.file).allSatisfy({ files.fileExists(atPath: directory.appending(path: $0).path) })
            else { continue }
            return (export, directory)
        }
        return nil
    }

    // MARK: iMessage

    nonisolated func isPublishedToiMessage(_ id: UUID) -> Bool { IMessageCatalog(layout: layout).isPublished(id) }

    /// 変換結果をiMessage拡張が読む場所に公開する。再ビルドなしで、次に拡張を開いたときから使える。
    func exportToiMessage(_ pack: LocatedPack, options: ExportOptions = .init(),
                          progress: @escaping ProgressHandler = { _ in }) async throws -> PreparedExport {
        try await recording(pack.pack.title, .iMessage) {
            guard self.isShared else { throw ExportError.sharingUnavailable }
            let export = try await self.optimizeAssets(pack, for: .iMessage, options: options, progress: progress)
            guard export.supportedCount > 0 else { throw ExportError.nothingToExport }
            guard let (_, directory) = self.existingExport(pack, .iMessage, options) else { throw ExportError.sourceMissing }
            let destination = self.layout.iMessagePack(pack.id)
            if directory.standardizedFileURL.path == destination.standardizedFileURL.path {
                return (export, "\(export.supportedCount)個のスタンプ")
            }
            try JSONFile.write(self.generateExportMetadata(export, in: directory),
                               to: directory.appending(path: IMessageCatalog.manifestName))
            if self.files.fileExists(atPath: destination.path) {
                _ = try self.files.replaceItemAt(destination, withItemAt: directory)
            } else {
                try self.files.moveItem(at: directory, to: destination)
            }
            return (export, "\(export.supportedCount)個のスタンプ")
        }
    }

    /// 公開中のパックの内容が変わっていれば作り直す。
    func refreshiMessage(_ pack: LocatedPack) async throws {
        guard isPublishedToiMessage(pack.id) else { return }
        guard !pack.pack.stickers.isEmpty else { return try removeFromiMessage(pack.id) }
        if let (_, directory) = existingExport(pack, .iMessage, .init()),
           directory.standardizedFileURL.path == layout.iMessagePack(pack.id).standardizedFileURL.path { return }
        _ = try await exportToiMessage(pack)
    }

    func removeFromiMessage(_ id: UUID) throws { try IMessageCatalog(layout: layout).unpublish(id) }

    /// iMessage拡張に渡す目録。
    func generateExportMetadata(_ export: PreparedExport, in directory: URL) -> IMessageCatalog.Pack {
        IMessageCatalog.Pack(
            id: export.packID, title: export.packTitle, thumbnail: export.trayFile ?? "",
            entries: export.stickers.enumerated().compactMap { index, sticker in
                sticker.file.map { .init(id: sticker.stickerID, file: $0, label: "\(export.packTitle.prefix(120)) \(index + 1)",
                                         isAnimated: sticker.isAnimated) }
            },
            publishedAt: .now)
    }

    // MARK: WhatsApp

    /// 1パートをWhatsAppに渡す。追加の確定はユーザーがWhatsAppの画面で行う。
    ///
    /// `order` は続けて渡すときの順番。履歴に残す。
    func exportToWhatsApp(_ pack: LocatedPack, part: ExportPart, options: ExportOptions,
                          order: (position: Int, total: Int)? = nil) async throws {
        _ = try await recording(part.title, .whatsApp) {
            _ = try await self.optimizeAssets(pack, for: .whatsApp, options: options) { _ in }
            guard let (export, directory) = self.existingExport(pack, .whatsApp, options) else { throw ExportError.sourceMissing }
            let payload = try WhatsAppExporter.payload(for: part, of: export, in: directory)
            try await self.handoff.send(payload)
            let position = order.map { "（\($0.total)パック中\($0.position)番目）" } ?? ""
            return ((), "\(part.stickerIDs.count)個のスタンプをWhatsAppに渡しました\(position)")
        }
    }

    private func recording<T: Sendable>(_ title: String, _ platform: ExportPlatform,
                                        _ operation: () async throws -> (T, String)) async throws -> T {
        do {
            let (value, detail) = try await operation()
            await library.record(.init(kind: .exportPack, outcome: .success, platform: platform, title: title, detail: detail))
            return value
        } catch {
            if !error.isCancellation {
                await library.record(.init(kind: .exportPack, outcome: .failure, platform: platform, title: title,
                                           detail: error.localizedDescription))
            }
            throw error
        }
    }
}
