import Foundation

struct LINEStickerRepository: StickerSourceRepository {
    let client: any LINEStickerFetching
    let layout: StorageLayout
    var parser = ProductInfoParser()
    var extractor = ZIPExtractor()

    func resolve(_ text: String) async throws -> StickerSource {
        switch try LINEURLParser.parse(text) {
        case .product(let id): StickerSource(platform: .lineImported, productID: id)
        case .needsResolution(let url): StickerSource(platform: .lineImported, productID: try await client.resolveProductID(from: url))
        }
    }

    func productInfo(for source: StickerSource) async throws -> ProductInfo {
        try parser.parse(await client.productInfoData(id: source.productID), expectedID: source.productID)
    }

    func stagePack(for info: ProductInfo, progress: @escaping ProgressHandler) async throws -> LocatedPack {
        // ダウンロードを全体の8割、展開と検査を残りとして表示する。
        let download: ProgressHandler = { progress($0.map { $0 * 0.8 }) }
        let animated = info.kind == .animation || info.kind == .popup
        let archive: URL
        do {
            archive = try await client.archive(id: info.source.productID, animated: animated, progress: download)
        } catch NetworkError.notFound where animated {
            archive = try await client.archive(id: info.source.productID, animated: false, progress: download)
        }
        defer { try? FileManager.default.removeItem(at: archive) }

        let id = UUID()
        let extracted = layout.staging.appending(path: "\(id.uuidString)-zip", directoryHint: .isDirectory)
        let directory = layout.staging.appending(path: id.uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: extracted) }
        do {
            try FileManager.default.createDirectory(at: extracted, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try extractor.extract(archive, to: extracted)
            try PackBuilder.collect(from: extracted, info: info, into: directory)
            let pack = try PackBuilder.build(in: directory, info: info, id: id, importedAt: .now) { value in
                progress(value.map { 0.8 + $0 * 0.2 })
            }
            return LocatedPack(pack: pack, directory: directory)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    func discard(_ staged: LocatedPack) async {
        try? FileManager.default.removeItem(at: staged.directory)
    }
}
