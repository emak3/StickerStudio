import Foundation

struct StickerSource: Codable, Hashable, Sendable {
    enum Platform: String, Codable, Sendable {
        case lineImported = "line" // 以前の版が保存した値をそのまま読めるようにする。
        case signal
        case userCreated, fileImported

        /// 取得元のサービスの名前。自作のパックにはない。
        var serviceName: String? {
            switch self {
            case .lineImported: "LINE"
            case .signal: "Signal"
            case .userCreated, .fileImported: nil
            }
        }
    }
    var platform: Platform
    /// サービスの中でパックを表すID。自作のパックではパック自身のID。
    var productID: String
    /// Signalの共有リンクに含まれる、画像を読むための鍵。
    var packKey: String?

    /// スタジオで編集できるか。読み込んだパックは元のまま残し、編集は自作のパックに写してから行う。
    var isEditable: Bool { platform.serviceName == nil }

    /// ほかの人に渡せる、取得元のリンク。特定できなければnil。
    var shareURL: URL? {
        switch platform {
        case .lineImported: LINEURLParser.isValidID(productID) ? URL(string: "https://store.line.me/stickershop/product/\(productID)/ja") : nil
        case .signal: SignalPackLink(packID: productID, packKey: packKey ?? "")?.url
        case .userCreated, .fileImported: nil
        }
    }
}

struct StickerPack: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var title: String
    var author: String
    /// 配信元。LINEの商品情報には発行者の項目がないため、通常はnil。
    var publisher: String?
    var thumbnailFile: String
    var stickers: [Sticker]
    var source: StickerSource
    var importedAt: Date
    /// 取得元の商品情報を無加工で保存したファイル。
    var originalMetadataFile: String
    var originalMetadata: [String: String]
    /// パックのディレクトリ全体の容量。
    var totalSize: Int
    var exportCapabilities: [ExportCapability]
    /// パックの説明。
    var summary: String?
    /// 中身を最後に変更した日時。読み込んだだけのパックはnil。
    var modifiedAt: Date?

    /// 内容が変わるたびに新しくなる日時。変換結果が古くないかを確かめるために使う。
    var contentDate: Date { modifiedAt ?? importedAt }

    var animatedCount: Int { stickers.count(where: \.isAnimated) }
    var staticCount: Int { stickers.count - animatedCount }

    func capability(for platform: ExportPlatform) -> ExportCapability? {
        exportCapabilities.first { $0.platform == platform }
    }
}

/// パックと、その実ファイルが置かれたディレクトリの組。
/// インポート前（ステージング）とライブラリ内の両方を同じUIで扱うために使う。
struct LocatedPack: Identifiable, Hashable, Sendable {
    var pack: StickerPack
    var directory: URL

    var id: UUID { pack.id }
    var thumbnailURL: URL { directory.appending(path: pack.thumbnailFile) }
    func originalURL(_ sticker: Sticker) -> URL { directory.appending(path: sticker.originalFile) }
    func thumbnailURL(_ sticker: Sticker) -> URL { directory.appending(path: sticker.thumbnailFile) }
}
