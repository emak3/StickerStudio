import Foundation

enum ConversionError: LocalizedError {
    case unsupported(String)
    var errorDescription: String? { if case .unsupported(let reason) = self { reason } else { nil } }
}

struct ConvertedAsset: Sendable {
    var data: Data
    var format: StickerImageFormat
    var note: String?
}

/// 並列数を抑えて全スタンプを変換する。1枚の失敗は理由付きの「非対応」として記録し、全体は止めない。
enum ConversionRunner {
    /// 512pxのアニメーションは展開すると1枚で数十MBになるため、並列数を増やしすぎない。
    static let concurrency = min(3, max(1, ProcessInfo.processInfo.activeProcessorCount - 1))

    static func run(pack: LocatedPack, output: URL, progress: @escaping ProgressHandler,
                    convert: @escaping @Sendable (Sticker, URL) throws -> ConvertedAsset) async throws -> [PreparedSticker] {
        let stickers = pack.pack.stickers
        return try await withThrowingTaskGroup(of: (Int, PreparedSticker).self) { group in
            var results = [PreparedSticker?](repeating: nil, count: stickers.count)
            var next = 0, done = 0
            func enqueue() {
                guard next < stickers.count else { return }
                let index = next, sticker = stickers[index], source = pack.originalURL(stickers[index])
                next += 1
                group.addTask {
                    try Task.checkCancellation()
                    var result = PreparedSticker(stickerID: sticker.id, isAnimated: sticker.isAnimated, size: 0)
                    do {
                        let asset = try autoreleasepool { try convert(sticker, source) }
                        let name = "\(sticker.id).\(asset.format.fileExtension)"
                        try asset.data.write(to: output.appending(path: name), options: .atomic)
                        result.file = name
                        result.format = asset.format
                        result.size = asset.data.count
                        result.note = asset.note
                    } catch let error where error.isCancellation {
                        throw error
                    } catch let error as CocoaError {
                        throw error // 空き容量不足などは、画像の問題とは区別して全体を止める。
                    } catch {
                        result.note = error.localizedDescription
                    }
                    return (index, result)
                }
            }
            for _ in 0..<concurrency { enqueue() }
            while let (index, result) = try await group.next() {
                results[index] = result
                done += 1
                progress(Double(done) / Double(stickers.count))
                enqueue()
            }
            return results.compactMap { $0 }
        }
    }
}
