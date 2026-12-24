import Foundation

/// 保存先のディレクトリ構成。元データ・変換結果・一時ファイルを混ぜない。
///
///     StickerLibrary/
///       Packs/<UUID>/      元データ（ユーザーが削除するまで保持）。自作パックは編集データも含む
///       iMessage/<UUID>/   iMessage拡張に公開中の変換結果
///       Prepared/          未公開の変換結果（いつでも作り直せるキャッシュ）
///       Staging/           インポート途中の一時領域
///       Inbox/             共有シートから受け取ったURL
struct StorageLayout: Sendable {
    let root: URL

    init(root: URL) { self.root = root }

    /// App Groupが使えない署名でも本体は動くよう、非共有の保存先にフォールバックする。
    static let shared: StorageLayout = {
        let base = AppGroup.current.container
            ?? URL.applicationSupportDirectory
        return StorageLayout(root: base.appending(path: "StickerLibrary", directoryHint: .isDirectory))
    }()

    var packs: URL { root.appending(path: "Packs", directoryHint: .isDirectory) }
    var iMessage: URL { root.appending(path: "iMessage", directoryHint: .isDirectory) }
    var prepared: URL { root.appending(path: "Prepared", directoryHint: .isDirectory) }
    var staging: URL { root.appending(path: "Staging", directoryHint: .isDirectory) }
    var inbox: URL { root.appending(path: "Inbox", directoryHint: .isDirectory) }
    /// ポーズに使う顔。
    var faces: URL { root.appending(path: "Faces", directoryHint: .isDirectory) }
    var orderFile: URL { root.appending(path: "order.json") }
    var historyFile: URL { root.appending(path: "history.json") }

    func pack(_ id: UUID) -> URL { packs.appending(path: id.uuidString, directoryHint: .isDirectory) }
    func iMessagePack(_ id: UUID) -> URL { iMessage.appending(path: id.uuidString, directoryHint: .isDirectory) }

    func createDirectories() throws {
        for url in [packs, iMessage, prepared, staging, inbox] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        // 作り直せるものは、iCloudやパソコンへのバックアップに含めない。
        for var url in [prepared, staging] {
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        }
    }
}
