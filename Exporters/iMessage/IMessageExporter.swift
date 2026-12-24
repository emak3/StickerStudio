import Foundation

/// MSStickerの要件（PNG / APNG / GIF / JPEG、500KB以下、300〜618px四方）に合わせる。
/// 要件はMessages.frameworkの `MSSticker.h` に基づく。
struct IMessageExporter: StickerExporter {
    static let maxBytes = 500_000
    static let minSide = 300
    static let maxSide = 618

    let platform = ExportPlatform.iMessage

    func supportedFormats() -> [StickerImageFormat] { [.png, .apng, .gif, .jpeg] }

    func capabilities() -> ExporterCapabilities {
        ExporterCapabilities(staticFormats: [.png, .gif, .jpeg], animatedFormats: [.apng, .gif],
                             maxStaticBytes: Self.maxBytes, maxAnimatedBytes: Self.maxBytes,
                             stickersPerPack: nil, allowsMixedPacks: true)
    }

    func validate(pack: StickerPack) -> ExportCapability {
        ExportCapability(platform: .iMessage, isSupported: !pack.stickers.isEmpty,
                         reason: pack.stickers.isEmpty ? "スタンプがありません。" : nil,
                         convertedFormat: pack.animatedCount > 0 ? .apng : .png, convertedSize: nil)
    }

    func export(pack: LocatedPack, to output: URL, options: ExportOptions,
                progress: @escaping ProgressHandler) async throws -> PreparedExport {
        let stickers = try await ConversionRunner.run(pack: pack, output: output, progress: progress) { sticker, url in
            try Self.convert(url, isAnimated: sticker.isAnimated)
        }
        let ids = stickers.filter(\.isSupported).map(\.stickerID)
        let parts = ids.isEmpty ? [] : [ExportPart(index: 0, title: pack.pack.title, identifier: pack.id.uuidString,
                                                   isAnimated: pack.pack.animatedCount > 0, stickerIDs: ids)]
        let tray = "thumbnail.png"
        try ImageEncoder.thumbnail(of: pack.thumbnailURL, maxPixel: 120).write(to: output.appending(path: tray), options: .atomic)
        return PreparedExport(platform: .iMessage, packID: pack.id, packTitle: pack.pack.title, author: pack.pack.author,
                              packImportedAt: pack.pack.contentDate, optionsKey: options.key(for: .iMessage),
                              trayFile: tray, stickers: stickers, parts: parts)
    }

    static func convert(_ url: URL, isAnimated: Bool) throws -> ConvertedAsset {
        let info = try ImageInspector.inspect(url)
        guard info.isAnimated == isAnimated else { throw ImageError.corrupted }
        let original = try Data(contentsOf: url)

        // 1. 要件を満たしていれば、元のファイルをそのまま使う。
        if conforms(info), info.format != .webp { return ConvertedAsset(data: original, format: info.format) }

        // 2. 小さいだけなら、画質を落とさずに透明の余白を足す。
        if info.width <= maxSide, info.height <= maxSide, info.format == .png || info.format == .apng,
           let padded = PNGCanvasPadder.pad(original, minWidth: minSide, minHeight: minSide), padded.count <= maxBytes,
           let check = try? ImageInspector.inspect(padded), conforms(check), check.frameCount == info.frameCount {
            return ConvertedAsset(data: padded, format: info.format)
        }

        // 3. 縮小とフレームの間引きで容量に収める。静止画への置き換えはしない。
        let sides = [min(maxSide, max(minSide, max(info.width, info.height))), 480, 408, 350, 300]
        for step in info.isAnimated ? [1, 2, 3] : [1] {
            var previous = Int.max
            for side in sides where side < previous {
                previous = side
                let size = canvas(for: info, longSide: side)
                let frames = try FrameDecoder.frames(of: url, info: info, width: size.width, height: size.height)
                if info.isAnimated {
                    let reduced = FrameDecoder.decimate(frames, keepingEvery: step)
                    guard reduced.count > 1 else { throw ConversionError.unsupported("動きのないアニメーションのため変換できません。") }
                    let data = try ImageEncoder.apng(reduced, loopCount: info.loopCount)
                    if data.count <= maxBytes {
                        return ConvertedAsset(data: data, format: .apng, note: step > 1 ? "容量に収めるため、コマ数を減らしました。" : nil)
                    }
                } else if let frame = frames.first {
                    let data = try ImageEncoder.png(frame.raster)
                    if data.count <= maxBytes { return ConvertedAsset(data: data, format: .png) }
                }
            }
        }
        throw ConversionError.unsupported("iMessageの上限（500KB）まで小さくできませんでした。")
    }

    private static func conforms(_ info: ImageInfo) -> Bool {
        (minSide...maxSide).contains(info.width) && (minSide...maxSide).contains(info.height) && info.fileSize <= maxBytes
    }

    private static func canvas(for info: ImageInfo, longSide: Int) -> (width: Int, height: Int) {
        let scale = Double(longSide) / Double(max(info.width, info.height))
        return (max(minSide, Int((Double(info.width) * scale).rounded())), max(minSide, Int((Double(info.height) * scale).rounded())))
    }
}
