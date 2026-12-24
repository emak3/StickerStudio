import Foundation
import ZIPFoundation

enum ArchiveError: LocalizedError, Equatable {
    case unreadable, unsafePath, tooManyFiles, tooLarge

    var errorDescription: String? {
        switch self {
        case .unreadable: "スタンプのデータが壊れているため、展開できませんでした。"
        case .unsafePath: "アーカイブに不正なファイルパスが含まれているため、展開を中止しました。"
        case .tooManyFiles: "アーカイブのファイル数が多すぎるため、展開を中止しました。"
        case .tooLarge: "展開後のデータが大きすぎるため、展開を中止しました。"
        }
    }
}

/// 信頼できないZIPを展開する。
///
/// サイズはヘッダーの申告値ではなく、実際に書き出したバイト数で制限する。申告値は偽装できるため。
struct ZIPExtractor: Sendable {
    var maxEntries = 2_000
    var maxTotalBytes = 300 * 1_024 * 1_024
    var maxFileBytes = 20 * 1_024 * 1_024
    var allowedExtensions: Set<String> = ["png", "gif", "jpg", "jpeg", "meta", "m4a"]

    func extract(_ archiveURL: URL, to destination: URL) throws {
        let archive: Archive
        do { archive = try Archive(url: archiveURL, accessMode: .read) } catch { throw ArchiveError.unreadable }

        let base = destination.standardizedFileURL
        var count = 0, total = 0
        for entry in archive {
            try Task.checkCancellation()
            count += 1
            guard count <= maxEntries else { throw ArchiveError.tooManyFiles }
            guard entry.type != .symlink else { throw ArchiveError.unsafePath }

            let relative = try Self.validate(path: entry.path)
            guard entry.type == .file else { continue }
            let target = base.appending(path: relative).standardizedFileURL
            guard target.path.hasPrefix(base.path + "/") else { throw ArchiveError.unsafePath }
            guard allowedExtensions.contains(target.pathExtension.lowercased()),
                  !FileManager.default.fileExists(atPath: target.path) else { continue }

            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard FileManager.default.createFile(atPath: target.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
            let handle = try FileHandle(forWritingTo: target)
            defer { try? handle.close() }
            var written = 0
            do {
                _ = try archive.extract(entry) { chunk in
                    written += chunk.count
                    total += chunk.count
                    guard written <= maxFileBytes, total <= maxTotalBytes else { throw ArchiveError.tooLarge }
                    try handle.write(contentsOf: chunk)
                }
            } catch let error as ArchiveError {
                throw error
            } catch let error as CocoaError {
                throw error
            } catch {
                throw ArchiveError.unreadable
            }
        }
        guard count > 0 else { throw ArchiveError.unreadable }
    }

    static func validate(path: String) throws(ArchiveError) -> String {
        guard !path.isEmpty, path.utf8.count < 512, !path.hasPrefix("/"), !path.contains("\\"),
              !path.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) else { throw .unsafePath }
        let parts = path.split(separator: "/")
        guard !parts.isEmpty, !parts.contains(".."), !parts.contains(".") else { throw .unsafePath }
        return parts.joined(separator: "/")
    }
}
