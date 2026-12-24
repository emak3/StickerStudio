import Foundation

enum ExportPlatform: String, Codable, CaseIterable, Identifiable, Sendable {
    case iMessage, whatsApp
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .iMessage: "iMessage"
        case .whatsApp: "WhatsApp"
        }
    }
}

struct ExportCapability: Codable, Hashable, Sendable {
    var platform: ExportPlatform
    var isSupported: Bool
    var reason: String?
    var convertedFormat: StickerImageFormat?
    /// 変換を実行するまではnil。
    var convertedSize: Int?
}

/// 書き出し先が課す制約。UIの説明と検証の両方がこの値を参照する。
struct ExporterCapabilities: Sendable {
    var staticFormats: [StickerImageFormat]
    var animatedFormats: [StickerImageFormat]
    var maxStaticBytes: Int
    var maxAnimatedBytes: Int
    /// 1パックに入れられる枚数。nilは制限なし。
    var stickersPerPack: ClosedRange<Int>?
    var allowsMixedPacks: Bool
}

struct PreparedSticker: Codable, Hashable, Sendable, Identifiable {
    var stickerID: String
    var isAnimated: Bool
    /// 変換済みファイル（書き出しディレクトリからの相対パス）。非対応ならnil。
    var file: String?
    var format: StickerImageFormat?
    var size: Int
    /// 非対応の理由、または変換時に行った調整の説明。
    var note: String?

    var id: String { stickerID }
    var isSupported: Bool { file != nil }
}

/// 書き出し先に渡す1単位。WhatsAppは枚数制限により複数に分かれることがある。
struct ExportPart: Codable, Hashable, Sendable, Identifiable {
    var index: Int
    var title: String
    var identifier: String
    var isAnimated: Bool
    var stickerIDs: [String]
    var id: Int { index }
}

/// 変換結果。元データとは別のディレクトリに保存する。
struct PreparedExport: Codable, Hashable, Sendable {
    /// 変換ロジックを変えたら上げる。古い変換結果は自動で作り直される。
    static let currentVersion = 1

    var version = PreparedExport.currentVersion
    var platform: ExportPlatform
    var packID: UUID
    var packTitle: String
    var author: String
    var packImportedAt: Date
    var optionsKey: String
    var trayFile: String?
    var stickers: [PreparedSticker]
    var parts: [ExportPart]

    var supportedCount: Int { stickers.count(where: \.isSupported) }
    var unsupported: [PreparedSticker] { stickers.filter { !$0.isSupported } }
    var totalSize: Int { stickers.reduce(0) { $0 + $1.size } }

    func stickers(in part: ExportPart) -> [PreparedSticker] {
        let byID = Dictionary(stickers.map { ($0.stickerID, $0) }, uniquingKeysWith: { a, _ in a })
        return part.stickerIDs.compactMap { byID[$0] }
    }
}
