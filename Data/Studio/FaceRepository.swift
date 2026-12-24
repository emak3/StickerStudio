import CoreGraphics
import Foundation

/// 写真から切り抜いた頭。一度登録すると、どのポーズにも使える。
struct StickerFace: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var head: PoseHead
    var addedAt = Date.now
    /// 普通のほかに登録した表情。`FaceMood` の名前で引く。以前の版で保存したものにはない。
    var moods: [String: PoseHead]?

    /// ポーズに合う表情。登録していなければ、普通の顔。
    func head(for pose: StickerPose?) -> PoseHead { pose?.moods.lazy.compactMap { moods?[$0.rawValue] }.first ?? head }
}

/// 登録した頭の保存。写真とマスクは端末の中だけに置き、元の写真も残す。
actor FaceRepository {
    nonisolated let root: URL
    private let renderer = StickerRenderer()
    private let files = FileManager.default

    init(layout: StorageLayout) { root = layout.faces }

    nonisolated func folder(_ id: UUID) -> URL { root.appending(path: id.uuidString, directoryHint: .isDirectory) }
    /// 選ぶ場所に出す、頭だけの小さな絵。
    nonisolated func thumbnail(_ id: UUID) -> URL { folder(id).appending(path: "thumbnail.png") }

    /// 新しい順。読めないものは飛ばす。
    func all() -> [StickerFace] {
        let ids = (try? files.contentsOfDirectory(atPath: root.path)) ?? []
        return ids.compactMap(UUID.init).compactMap { try? JSONFile.read(StickerFace.self, from: folder($0).appending(path: "face.json")) }.sorted { $0.addedAt > $1.addedAt }
    }

    /// 写真に写っている頭を、すべて登録する。
    func add(_ url: URL) async throws -> [StickerFace] {
        let info = try AssetLoader.inspect(url), hash = try StudioRepository.hash(url)
        let source = EditFrame(asset: url.lastPathComponent, width: info.width, height: info.height, contentHash: hash)
        let heads = try await HeadFinder.heads(in: try await renderer.sourceImage(source, assets: url.deletingLastPathComponent()))
        var added: [StickerFace] = []
        do {
            for head in heads {
                try Task.checkCancellation()
                let id = UUID(), folder = folder(id)
                try files.createDirectory(at: folder, withIntermediateDirectories: true)
                let face = StickerFace(id: id, head: try await store(head, of: source, from: url, fileExtension: info.fileExtension, suffix: "", thumbnail: thumbnail(id), in: folder))
                try JSONFile.write(face, to: folder.appending(path: "face.json"))
                added.append(face)
            }
        } catch {
            for face in added { try? remove(face.id) }
            throw error
        }
        return added
    }

    /// 頭の写真、マスク、見本を保存する。
    private func store(_ head: DetectedHead, of source: EditFrame, from url: URL, fileExtension: String, suffix: String, thumbnail: URL, in folder: URL) async throws -> PoseHead {
        var frame = source
        (frame.id, frame.asset, frame.crop) = (UUID(), "photo\(suffix).\(fileExtension)", head.crop)
        let mask = "mask\(suffix).png"
        try files.copyItem(at: url, to: folder.appending(path: frame.asset))
        try head.mask.png().write(to: folder.appending(path: mask), options: .atomic)
        frame.background.masks = [.init(file: mask)]
        frame.background.isEnabled = true
        frame.background.useRecommendedEdges()
        var alone = StickerEditDocument(frames: [frame])
        (alone.canvas.width, alone.canvas.height) = (240, 240)
        try ImageEncoder.png(try await renderer.render(alone, frame: 0, assets: folder)).write(to: thumbnail, options: .atomic)
        return PoseHead(frame: frame, eyes: head.eyes, tone: head.tone)
    }

    nonisolated func thumbnail(_ id: UUID, mood: FaceMood) -> URL { folder(id).appending(path: "thumbnail-\(mood.rawValue).png") }

    /// 写真にいちばん大きく写っている頭を、表情として登録する。前の写真は、新しいものを保存してから消す。
    func set(_ mood: FaceMood, from url: URL, for face: StickerFace) async throws -> StickerFace {
        let info = try AssetLoader.inspect(url), folder = folder(face.id)
        let source = EditFrame(asset: url.lastPathComponent, width: info.width, height: info.height, contentHash: try StudioRepository.hash(url))
        let heads = try await HeadFinder.heads(in: try await renderer.sourceImage(source, assets: url.deletingLastPathComponent()))
        guard let head = heads.max(by: { $0.mask.coverage < $1.mask.coverage }) else { throw SubjectDetectionError.noSubject }
        try Task.checkCancellation()
        var next = face
        let stored = try await store(head, of: source, from: url, fileExtension: info.fileExtension, suffix: "-\(UUID().uuidString.prefix(8))", thumbnail: thumbnail(face.id, mood: mood), in: folder)
        next.moods = (face.moods ?? [:]).merging([mood.rawValue: stored]) { $1 }
        try JSONFile.write(next, to: folder.appending(path: "face.json"))
        if let old = face.moods?[mood.rawValue] { discard(old, in: folder) }
        return next
    }

    func remove(_ mood: FaceMood, for face: StickerFace) throws -> StickerFace {
        guard let old = face.moods?[mood.rawValue] else { return face }
        var next = face
        next.moods?[mood.rawValue] = nil
        try JSONFile.write(next, to: folder(face.id).appending(path: "face.json"))
        discard(old, in: folder(face.id))
        try files.removeIfExists(thumbnail(face.id, mood: mood))
        return next
    }

    private func discard(_ head: PoseHead, in folder: URL) {
        for file in [head.frame.asset] + head.frame.background.masks.map(\.file) { try? files.removeItem(at: folder.appending(path: file)) }
    }

    func remove(_ id: UUID) throws { try files.removeIfExists(folder(id)) }
}
