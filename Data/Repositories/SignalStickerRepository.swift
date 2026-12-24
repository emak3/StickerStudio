import Foundation

/// パックと一緒に保存する、取得元の情報。管理情報が壊れたときの復旧にも使う。
struct SignalPackRecord: Codable {
    struct Item: Codable { var id: Int; var emoji: String }
    var signalPackID: String
    var signalPackKey: String
    var title: String
    var author: String
    var coverID: Int?
    var stickers: [Item]

    func productInfo(rawData: Data) -> ProductInfo {
        ProductInfo(source: StickerSource(platform: .signal, productID: signalPackID, packKey: signalPackKey), title: title, author: author,
                    kind: .unknown, resourceType: "SIGNAL", hasSound: false, items: stickers.map { .init(id: String($0.id), emoji: $0.emoji.isEmpty ? nil : String($0.emoji.prefix(8))) }, rawData: rawData)
    }
}

struct SignalStickerRepository: StickerSourceRepository {
    private static let maxConcurrentDownloads = 6
    let client: any SignalStickerFetching
    let layout: StorageLayout

    func resolve(_ text: String) async throws -> StickerSource {
        guard case .signal(let link) = try StickerLink.parse(text) else { throw StickerLinkError.unsupported }
        return StickerSource(platform: .signal, productID: link.packID, packKey: link.packKey)
    }

    func productInfo(for source: StickerSource) async throws -> ProductInfo {
        let cipher = try SignalStickerCipher(packKey: source.packKey ?? "")
        let manifest = try SignalManifest(cipher.open(await client.manifest(packID: source.productID)))
        let title = String(manifest.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        let author = String(manifest.author.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        let record = SignalPackRecord(signalPackID: source.productID, signalPackKey: source.packKey ?? "",
                                      title: title.isEmpty ? "名前のないパック" : title, author: author.isEmpty ? "作者不明" : author,
                                      coverID: manifest.cover?.id, stickers: manifest.stickers.map { .init(id: $0.id, emoji: $0.emoji) })
        return record.productInfo(rawData: try JSONEncoder().encode(record))
    }

    func stagePack(for info: ProductInfo, progress: @escaping ProgressHandler) async throws -> LocatedPack {
        let record = try JSONDecoder().decode(SignalPackRecord.self, from: info.rawData)
        let cipher = try SignalStickerCipher(packKey: record.signalPackKey)
        let id = UUID(), directory = layout.staging.appending(path: id.uuidString, directoryHint: .isDirectory)
        do {
            try PackBuilder.prepare(directory, info: info)
            // 表紙だけの画像は、スタンプの一覧に含まれない。
            let ids = record.stickers.map(\.id), cover = record.coverID.flatMap { ids.contains($0) ? nil : $0 }
            var downloads = (ids.map { ($0, "originals/\($0)") } + (cover.map { [($0, "cover")] } ?? [])).makeIterator()
            let total = Double(record.stickers.count + (cover == nil ? 0 : 1))
            try await withThrowingTaskGroup(of: Void.self) { group in
                func addNext() {
                    guard let (sticker, path) = downloads.next() else { return }
                    group.addTask { try await save(sticker, packID: record.signalPackID, cipher: cipher, to: directory.appending(path: path)) }
                }
                for _ in 0..<Self.maxConcurrentDownloads { addNext() }
                var finished = 0.0
                while try await group.next() != nil {
                    finished += 1
                    progress(finished / total * 0.8) // 残りは画像の検査と縮小。
                    addNext()
                }
            }
            let pack = try PackBuilder.build(in: directory, info: info, id: id, importedAt: .now) { value in progress(value.map { 0.8 + $0 * 0.2 }) }
            return LocatedPack(pack: pack, directory: directory)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    /// 1つだけ読めないときは飛ばして残りを続ける。飛ばした数は `PackBuilder` が数える。通信が切れたときは全体を止める。
    private func save(_ sticker: Int, packID: String, cipher: SignalStickerCipher, to path: URL) async throws {
        do {
            let image = try cipher.open(await client.sticker(sticker, packID: packID))
            try image.write(to: path.appendingPathExtension(ImageInspector.inspect(image).format.fileExtension), options: .atomic)
        } catch NetworkError.notFound {} catch NetworkError.tooLarge {} catch is SignalStickerError {} catch is ImageError {}
    }

    func discard(_ staged: LocatedPack) async { try? FileManager.default.removeItem(at: staged.directory) }
}
