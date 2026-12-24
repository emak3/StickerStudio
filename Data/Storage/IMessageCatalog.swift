import Foundation

/// 本体が書き、iMessage拡張が読む公開カタログ。
/// 拡張のメモリ上限が小さいため、変換済みファイルと最小限の情報だけを渡す。
struct IMessageCatalog: Sendable {
    struct Entry: Codable, Hashable, Sendable {
        var id: String
        var file: String
        var label: String
        var isAnimated: Bool
    }

    struct Pack: Codable, Hashable, Sendable, Identifiable {
        var id: UUID
        var title: String
        var thumbnail: String
        var entries: [Entry]
        var publishedAt: Date
    }

    static let manifestName = "manifest.json"

    let layout: StorageLayout

    private var orderURL: URL { layout.iMessage.appending(path: "order.json") }

    func packs() -> [Pack] {
        let directories = (try? FileManager.default.contentsOfDirectory(
            at: layout.iMessage, includingPropertiesForKeys: nil)) ?? []
        let packs = directories.compactMap {
            try? JSONFile.read(Pack.self, from: $0.appending(path: Self.manifestName))
        }
        let order = (try? JSONFile.read([UUID].self, from: orderURL)) ?? []
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return packs.sorted {
            let (a, b) = (rank[$0.id] ?? .max, rank[$1.id] ?? .max)
            return a == b ? $0.publishedAt > $1.publishedAt : a < b
        }
    }

    func url(for entry: Entry, in pack: Pack) -> URL {
        layout.iMessagePack(pack.id).appending(path: entry.file)
    }

    func thumbnailURL(for pack: Pack) -> URL {
        layout.iMessagePack(pack.id).appending(path: pack.thumbnail)
    }

    func isPublished(_ id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: layout.iMessagePack(id).appending(path: Self.manifestName).path)
    }

    func saveOrder(_ ids: [UUID]) throws { try JSONFile.write(ids, to: orderURL) }

    func unpublish(_ id: UUID) throws {
        let url = layout.iMessagePack(id)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}
