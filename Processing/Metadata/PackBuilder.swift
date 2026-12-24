import Foundation

enum PackBuildError: LocalizedError {
    case noUsableStickers
    var errorDescription: String? { "読み込めるスタンプ画像がありませんでした。" }
}

/// 展開済みのファイルから共通のパックを組み立てる。
///
/// `collect` は必要なファイルをパックのディレクトリに集め、`build` はその内容だけを見て
/// `StickerPack` を作る。`build` は管理情報が壊れたときの復旧にもそのまま使う。
enum PackBuilder {
    static let metadataFile = "source.json"
    static let packFile = "pack.json"
    static let packBackupFile = "pack.backup.json"

    /// 画像を入れるフォルダを用意し、取得元の情報を保存する。
    static func prepare(_ directory: URL, info: ProductInfo) throws {
        for folder in ["originals", "stills", "sounds", "thumbnails"] {
            try FileManager.default.createDirectory(at: directory.appending(path: folder), withIntermediateDirectories: true)
        }
        try info.rawData.write(to: directory.appending(path: metadataFile), options: .atomic)
    }

    /// LINEのZIPを展開したフォルダから集める。
    static func collect(from extracted: URL, info: ProductInfo, into directory: URL) throws {
        let files = FileManager.default
        try prepare(directory, info: info)

        for item in info.items {
            let still = ["\(item.id)@2x.png", "\(item.id).png"]
            let animated = ["animation@2x/\(item.id)@2x.png", "animation/\(item.id)@2x.png", "animation/\(item.id).png"]
            let popup = ["popup@2x/\(item.id)@2x.png", "popup/\(item.id)@2x.png", "popup/\(item.id).png"]
            let ordered = switch info.kind {
            case .popup: popup + animated + still
            case .animation: animated + popup + still
            case .still, .customText, .unknown: still
            }
            if let original = firstExisting(ordered, in: extracted) {
                try files.copyItem(at: original, to: directory.appending(path: "originals/\(item.id).png"))
                if let image = firstExisting(still, in: extracted), image != original {
                    try files.copyItem(at: image, to: directory.appending(path: "stills/\(item.id).png"))
                }
            }
            if let sound = firstExisting(["sound/\(item.id).m4a"], in: extracted) {
                try files.copyItem(at: sound, to: directory.appending(path: "sounds/\(item.id).m4a"))
            }
        }
        if let tab = firstExisting(["tab_on@2x.png", "tab_on.png"], in: extracted) {
            try files.copyItem(at: tab, to: directory.appending(path: "tab.png"))
        }
    }

    static func build(in directory: URL, info: ProductInfo, id: UUID, importedAt: Date,
                      progress: ProgressHandler = { _ in }) throws -> StickerPack {
        var stickers: [Sticker] = []
        var skipped = 0
        for (index, item) in info.items.enumerated() {
            try Task.checkCancellation()
            autoreleasepool {
                if let sticker = try? makeSticker(item, info: info, in: directory) { stickers.append(sticker) } else { skipped += 1 }
            }
            progress(Double(index + 1) / Double(info.items.count))
        }
        guard let first = stickers.first else { throw PackBuildError.noUsableStickers }

        var metadata = ["resourceType": info.resourceType]
        if skipped > 0 { metadata["skippedCount"] = String(skipped) }
        if info.hasSound { metadata["hasSound"] = "true" }
        // スタンプに含まれない表紙がある場合。
        var thumbnail = first.thumbnailFile
        if let cover = image("cover", in: directory),
           let data = try? ImageEncoder.thumbnail(of: directory.appending(path: cover), maxPixel: 240) {
            thumbnail = "thumbnails/cover.png"
            try data.write(to: directory.appending(path: thumbnail), options: .atomic)
            metadata["coverFile"] = cover
        }
        return StickerPack(
            id: id, title: info.title, author: info.author, publisher: nil,
            thumbnailFile: thumbnail, stickers: stickers, source: info.source, importedAt: importedAt,
            originalMetadataFile: metadataFile, originalMetadata: metadata,
            totalSize: FileManager.default.directorySize(directory), exportCapabilities: [])
    }

    private static func makeSticker(_ item: ProductInfo.Item, info: ProductInfo, in directory: URL) throws -> Sticker {
        guard let original = image("originals/\(item.id)", in: directory) else { throw ImageError.corrupted }
        let still = "stills/\(item.id).png"
        let sound = "sounds/\(item.id).m4a", thumbnail = "thumbnails/\(item.id).png"
        let exists: (String) -> Bool = { FileManager.default.fileExists(atPath: directory.appending(path: $0).path) }

        let image = try ImageInspector.inspect(directory.appending(path: original))
        // 静止画が付属せず、何も描かれていないコマから始まるときは、絵のあるコマを静止画にする。
        if image.isAnimated, !exists(still), let frame = ImageInspector.firstPicture(in: directory.appending(path: original)) {
            try ImageEncoder.png(frame).write(to: directory.appending(path: still), options: .atomic)
        }
        // アニメーションの第1フレームは透明なことがあるため、付属の静止画を優先する。
        let thumbnailSource = exists(still) && (try? ImageInspector.inspect(directory.appending(path: still))) != nil ? still : original
        try ImageEncoder.thumbnail(of: directory.appending(path: thumbnailSource), maxPixel: 240)
            .write(to: directory.appending(path: thumbnail), options: .atomic)

        var metadata = ["loopCount": String(image.loopCount)]
        metadata["emoji"] = item.emoji
        if !image.isAnimated, info.kind == .animation || info.kind == .popup { metadata["missingAnimation"] = "true" }
        return Sticker(
            id: item.id, originalFile: original, stillFile: exists(still) ? still : nil,
            soundFile: exists(sound) ? sound : nil, thumbnailFile: thumbnail,
            originalFormat: image.format, isAnimated: image.isAnimated, width: image.width, height: image.height,
            fileSize: image.fileSize, frameCount: image.frameCount, duration: image.duration, metadata: metadata)
    }

    /// 拡張子を除いた名前から、保存されている画像を探す。
    private static func image(_ name: String, in directory: URL) -> String? {
        ["png", "webp", "gif", "jpg"].lazy.map { "\(name).\($0)" }.first { FileManager.default.fileExists(atPath: directory.appending(path: $0).path) }
    }

    private static func firstExisting(_ names: [String], in directory: URL) -> URL? {
        names.lazy.map { directory.appending(path: $0) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }
}
