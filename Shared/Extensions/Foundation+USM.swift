import Foundation

extension Error {
    var isCancellation: Bool {
        self is CancellationError || (self as? URLError)?.code == .cancelled
    }
}

extension Int {
    var formattedBytes: String { Int64(self).formatted(.byteCount(style: .file)) }
}

extension FileManager {
    /// ディレクトリ以下の通常ファイルの合計サイズ。
    func directorySize(_ url: URL) -> Int {
        guard let files = enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return 0 }
        var total = 0
        for case let file as URL in files {
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if values?.isRegularFile == true { total += values?.fileSize ?? 0 }
        }
        return total
    }

    func removeIfExists(_ url: URL) throws {
        if fileExists(atPath: url.path) { try removeItem(at: url) }
    }
}
