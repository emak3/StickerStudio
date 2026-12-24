import Foundation

/// 途中で終了したときに残った、一時ファイルの片付け。
enum TemporaryFiles {
    static let downloadPrefix = "usm-", dropPrefix = "drop-"
    private static let launchedAt = Date.now

    /// 起動する前に作られたものだけを消す。起動と同時に始まった読み込みのファイルは残す。
    @concurrent static func removeLeftovers(in folder: URL = .temporaryDirectory, before date: Date? = nil) async {
        let limit = date ?? launchedAt, picked = ImagePicking.folder.lastPathComponent
        // 選んだ画像の置き場所は使い回すので、丸ごとは消さず、中の古いものだけを消す。
        for url in contents(of: folder) + contents(of: folder.appending(path: picked)) {
            let name = url.lastPathComponent, isPicked = url.deletingLastPathComponent().lastPathComponent == picked
            guard isPicked || name.hasPrefix(downloadPrefix) || name.hasPrefix(dropPrefix),
                  let created = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate, created < limit else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func contents(of folder: URL) -> [URL] { (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? [] }
}
