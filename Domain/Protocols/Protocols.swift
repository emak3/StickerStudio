import Foundation

typealias ProgressHandler = @Sendable (Double?) -> Void

/// 共有URLの解決からパックの取得までを担う取得元。サービスごとに用意し、`StickerSourceRouter` が選ぶ。
protocol StickerSourceRepository: Sendable {
    func resolve(_ text: String) async throws -> StickerSource
    func productInfo(for source: StickerSource) async throws -> ProductInfo
    /// パックを取得・検証し、ライブラリに入れる前のステージング領域に展開する。
    func stagePack(for info: ProductInfo, progress: @escaping ProgressHandler) async throws -> LocatedPack
    func discard(_ staged: LocatedPack) async
}

protocol StickerLibraryRepository: Sendable {
    func loadPacks() async throws -> [LocatedPack]
    /// ステージング済みのパックから、選んだスタンプだけをアトミックに取り込む。
    /// 同じ取得元のパックがあれば、保存済みのスタンプはそのまま残し、足りないものだけを加える。
    func commit(_ staged: LocatedPack, selecting ids: Set<String>) async throws -> LocatedPack
    /// 同じ取得元のパックに、すでに正しく保存されているスタンプ。
    func savedStickers(for source: StickerSource) async -> Set<String>
    /// 中身のない新しいパックを作る。
    func create(_ pack: StickerPack) async throws -> LocatedPack
    /// 読み込みから書き込みまでを一度に行い、続けて呼んでも前の変更が失われないようにする。
    func update(_ id: UUID, _ change: @Sendable (inout StickerPack) throws -> Void) async throws -> LocatedPack
    func delete(_ id: UUID) async throws
    func saveOrder(_ ids: [UUID]) async throws
    func history() async -> [HistoryEntry]
    func record(_ entry: HistoryEntry) async
    func clearHistory() async
    func storageUsage() async -> StorageUsage
    func clearCache() async throws
    func verifyIntegrity() async -> IntegrityReport
}

struct StorageUsage: Sendable, Equatable {
    var originals = 0
    var iMessage = 0
    var cache = 0
    var perPack: [UUID: Int] = [:]
    var total: Int { originals + iMessage + cache }
}

struct IntegrityReport: Sendable, Equatable {
    var checkedPacks = 0
    var recovered: [String] = []
    var damaged: [String] = []
}

/// 書き出し先ごとの仕様を閉じ込める。変換結果は常に元データと別の場所に置く。
protocol StickerExporter: Sendable {
    var platform: ExportPlatform { get }
    func supportedFormats() -> [StickerImageFormat]
    func capabilities() -> ExporterCapabilities
    /// 変換せず、メタデータだけで分かる範囲の可否を返す。
    func validate(pack: StickerPack) -> ExportCapability
    /// 全スタンプを変換し、結果を `output` に書き出す。
    func export(pack: LocatedPack, to output: URL, options: ExportOptions,
                progress: @escaping ProgressHandler) async throws -> PreparedExport
}

struct ExportOptions: Sendable, Hashable {
    /// WhatsApp用の画像の上下左右に付ける透明な余白（512px四方に対するピクセル数）。
    var whatsAppMargin = WhatsAppMargin.defaultPreset.pixels(custom: 0)

    func key(for platform: ExportPlatform) -> String {
        switch platform {
        case .iMessage: "default"
        case .whatsApp: "margin-\(whatsAppMargin)"
        }
    }
}
