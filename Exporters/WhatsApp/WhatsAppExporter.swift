import Foundation

/// WhatsApp公式リポジトリ（github.com/WhatsApp/stickers の iOS/README.md と Limits.swift）の要件に合わせる。
struct WhatsAppExporter: StickerExporter {
    enum Limit {
        static let side = 512
        static let staticBytes = 100 * 1_024
        static let animatedBytes = 500 * 1_024
        static let trayBytes = 50 * 1_024
        static let traySide = 96
        static let minFrameDelay = 0.008
        static let maxDuration = 10.0
        static let stickersPerPack = 3...30
        static let textLength = 128
    }

    let platform = ExportPlatform.whatsApp

    func supportedFormats() -> [StickerImageFormat] { [.webp] }

    func capabilities() -> ExporterCapabilities {
        ExporterCapabilities(staticFormats: [.webp], animatedFormats: [.webp],
                             maxStaticBytes: Limit.staticBytes, maxAnimatedBytes: Limit.animatedBytes,
                             stickersPerPack: Limit.stickersPerPack, allowsMixedPacks: false)
    }

    func validate(pack: StickerPack) -> ExportCapability {
        let usable = pack.stickers.filter { $0.duration <= Limit.maxDuration }
        let parts = [true, false].filter { kind in usable.count { $0.isAnimated == kind } >= Limit.stickersPerPack.lowerBound }
        return ExportCapability(platform: .whatsApp, isSupported: !parts.isEmpty,
                                reason: parts.isEmpty ? "WhatsAppのパックには、静止画かアニメーションのどちらかが3個以上必要です。" : nil,
                                convertedFormat: .webp, convertedSize: nil)
    }

    func export(pack: LocatedPack, to output: URL, options: ExportOptions,
                progress: @escaping ProgressHandler) async throws -> PreparedExport {
        let inset = options.whatsAppMargin
        var stickers = try await ConversionRunner.run(pack: pack, output: output, progress: progress) { sticker, url in
            try Self.convert(url, isAnimated: sticker.isAnimated, inset: inset)
        }
        let parts = Self.makeParts(pack: pack.pack, stickers: stickers, margin: inset)
        // 変換できても、仲間が3個に満たなければパックに入れられない。
        let included = Set(parts.flatMap(\.stickerIDs))
        for index in stickers.indices where stickers[index].isSupported && !included.contains(stickers[index].stickerID) {
            if let file = stickers[index].file { try? FileManager.default.removeItem(at: output.appending(path: file)) }
            stickers[index].file = nil
            stickers[index].size = 0
            stickers[index].note = "静止画とアニメーションは同じパックに入れられず、同じ種類のスタンプも3個に満たないため追加できません。"
        }
        let tray = "tray.png"
        try Self.trayIcon(for: pack).write(to: output.appending(path: tray), options: .atomic)
        return PreparedExport(platform: .whatsApp, packID: pack.id, packTitle: pack.pack.title, author: pack.pack.author,
                              packImportedAt: pack.pack.contentDate, optionsKey: options.key(for: .whatsApp),
                              trayFile: tray, stickers: stickers, parts: parts)
    }

    // MARK: 変換

    static func convert(_ url: URL, isAnimated: Bool, inset: Int) throws -> ConvertedAsset {
        let info = try ImageInspector.inspect(url)
        guard info.isAnimated == isAnimated else { throw ImageError.corrupted }
        guard info.duration <= Limit.maxDuration else {
            throw ConversionError.unsupported("アニメーションが10秒を超えているため、WhatsAppでは使えません。")
        }
        var frames = try FrameDecoder.frames(of: url, info: info, width: Limit.side, height: Limit.side, inset: inset)

        guard info.isAnimated else {
            for quality: Float in [90, 80, 70, 55, 40, 25] {
                let data = try WebPEncoder.encode(frames[0].raster, quality: quality)
                if data.count <= Limit.staticBytes { return try verified(data, animated: false) }
            }
            throw ConversionError.unsupported("WhatsAppの静止画の上限（100KB）まで小さくできませんでした。")
        }

        guard frames.count > 1 else { throw ConversionError.unsupported("動きのないアニメーションのため変換できません。") }
        frames = startingVisible(frames)
        for index in frames.indices { frames[index].delay = max(frames[index].delay, Limit.minFrameDelay) }
        for (step, qualities) in [(1, [80, 60, 40, 25]), (2, [50, 30]), (3, [30, 15])] as [(Int, [Float])] {
            let reduced = FrameDecoder.decimate(frames, keepingEvery: step)
            for quality in qualities {
                let data = try WebPEncoder.encode(reduced, quality: quality)
                if data.count <= Limit.animatedBytes {
                    return try verified(data, animated: true, note: step > 1 ? "容量に収めるため、コマ数を減らしました。" : nil)
                }
            }
        }
        throw ConversionError.unsupported("WhatsAppのアニメーションの上限（500KB）まで小さくできませんでした。")
    }

    /// WhatsAppはループ後に第1フレームで止まる。先頭が透明だと何も見えなくなるため末尾へ回す。
    /// 無限ループなので、繰り返しの中での動きの順序は変わらない。
    static func startingVisible(_ frames: [RasterFrame]) -> [RasterFrame] {
        guard let first = frames.firstIndex(where: \.raster.hasVisiblePixels), first > 0 else { return frames }
        return Array(frames[first...] + frames[..<first])
    }

    /// 1枚でも要件を外れるとWhatsAppはパック全体を拒否するため、出力を読み直して確認する。
    private static func verified(_ data: Data, animated: Bool, note: String? = nil) throws -> ConvertedAsset {
        let info = try ImageInspector.inspect(data)
        guard info.format == .webp, info.width == Limit.side, info.height == Limit.side, info.isAnimated == animated,
              info.duration <= Limit.maxDuration + 0.001, info.frameDelays.allSatisfy({ $0 >= Limit.minFrameDelay - 0.0001 })
        else { throw ImageError.encodingFailed }
        return ConvertedAsset(data: data, format: .webp, note: note)
    }

    static func trayIcon(for pack: LocatedPack) throws -> Data {
        let tab = pack.directory.appending(path: "tab.png")
        for url in [tab, pack.thumbnailURL] {
            guard let info = try? ImageInspector.inspect(url), !info.isAnimated,
                  let frame = try? FrameDecoder.frames(of: url, info: info, width: Limit.traySide, height: Limit.traySide).first,
                  let data = try? ImageEncoder.png(frame.raster), data.count <= Limit.trayBytes else { continue }
            return data
        }
        throw ConversionError.unsupported("パックのアイコンを作成できませんでした。")
    }

    // MARK: パックの分割

    /// 静止画とアニメーションは混在できず、1パックは3〜30個。端数が3個未満にならないよう均等に分ける。
    /// 余白が違えば画像も違うので、識別子にも余白を含めて別のパックとして渡す。
    static func makeParts(pack: StickerPack, stickers: [PreparedSticker], margin: Int) -> [ExportPart] {
        let groups = [false, true].flatMap { animated in
            let ids = stickers.filter { $0.isSupported && $0.isAnimated == animated }.map(\.stickerID)
            return split(ids).map { (animated, $0) }
        }
        return groups.enumerated().map { index, group in
            let suffix = groups.count > 1 ? " (\(index + 1)/\(groups.count))" : ""
            return ExportPart(index: index, title: clipped(pack.title, suffix: suffix),
                              identifier: "\(identifierPrefix(pack.id))m\(margin)\(revision(pack)).\(index + 1)",
                              isAnimated: group.0, stickerIDs: group.1)
        }
    }

    static func identifierPrefix(_ id: UUID) -> String { "usm.\(id.uuidString.lowercased())." }

    /// 編集したパックは、WhatsAppに残っている以前の内容と区別できる識別子にする。
    private static func revision(_ pack: StickerPack) -> String {
        pack.modifiedAt.map { ".e\(Int($0.timeIntervalSince1970 * 1_000))" } ?? ""
    }

    static func split(_ ids: [String]) -> [[String]] {
        guard ids.count >= Limit.stickersPerPack.lowerBound else { return [] }
        let count = (ids.count + Limit.stickersPerPack.upperBound - 1) / Limit.stickersPerPack.upperBound
        let (base, extra) = ids.count.quotientAndRemainder(dividingBy: count)
        var start = 0
        return (0..<count).map { index in
            let size = base + (index < extra ? 1 : 0)
            defer { start += size }
            return Array(ids[start..<start + size])
        }
    }

    static func clipped(_ text: String, suffix: String = "") -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return String((text.isEmpty ? "Stickers" : text).prefix(Limit.textLength - suffix.count)) + suffix
    }

    // MARK: 受け渡しデータ

    /// 公式サンプルの `StickerPack.sendToWhatsApp` と同じ構造のJSONを作る。
    static func payload(for part: ExportPart, of export: PreparedExport, in directory: URL) throws -> Data {
        struct Item: Encodable { let image_data: String; let emojis: [String] }
        struct Payload: Encodable {
            let identifier, name, publisher, tray_image: String
            let animated_sticker_pack: Bool?
            let stickers: [Item]
        }
        guard let tray = export.trayFile, Limit.stickersPerPack.contains(part.stickerIDs.count) else {
            throw ConversionError.unsupported("WhatsAppのパックは3〜30個のスタンプが必要です。")
        }
        let items = try export.stickers(in: part).map { sticker in
            guard let file = sticker.file else { throw ImageError.corrupted }
            return Item(image_data: try Data(contentsOf: directory.appending(path: file)).base64EncodedString(), emojis: [])
        }
        return try JSONEncoder().encode(Payload(
            identifier: part.identifier, name: part.title, publisher: clipped(export.author),
            tray_image: Data(contentsOf: directory.appending(path: tray)).base64EncodedString(),
            animated_sticker_pack: part.isAnimated ? true : nil, stickers: items))
    }
}
