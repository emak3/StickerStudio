import CoreGraphics
import Foundation

/// 画像を入れ替えた結果。
struct ImageSwap: Sendable {
    var document: StickerEditDocument
    /// 切り抜くはずだったのに、できなかった理由。画像は元のまま入れる。
    var failure: SubjectDetectionError?
}

extension StudioRepository {
    /// 編集中のスタンプの画像を、同じ場所と大きさで別の画像に入れ替える。縁取り、文字、動きは変えない。レシピに反映するのは呼び出し側。
    /// - Parameter layerID: 入れ替える画像のレイヤー。nilなら主役の画像。
    func swapImage(in document: StickerEditDocument, frame index: Int, layer layerID: UUID?, with url: URL, stickerID: String, pack: LocatedPack) async throws -> ImageSwap {
        let assets = StudioFiles(pack: pack.directory, stickerID: stickerID).assets
        let old = document.frame(index, layer: layerID)
        let isAlreadyShaped = try await !renderer.sourceImage(old, assets: assets).isOpaque || !old.background.activeMasks.isEmpty
        let cutsOut = layerID == nil ? document.sample.map { $0 == .cutout } ?? isAlreadyShaped : isAlreadyShaped

        var swap = ImageSwap(document: document)
        var new = try importFrames([url], stickerID: stickerID, in: pack)
        guard new.count <= StickerEditDocument.maxFrames else { throw StudioError.tooManyFrames }
        if layerID != nil { new = [new[0]] }
        if layerID == nil, !document.poseLayers.isEmpty { return try await swapHead(in: document, with: new[0], old: old, stickerID: stickerID, pack: pack) }
        var isShaped = false
        for index in new.indices {
            try Task.checkCancellation()
            let image = try await renderer.sourceImage(new[index], assets: assets)
            guard image.isOpaque else { isShaped = true; continue } // 背景のない画像は、切り抜かずにそのまま使う。
            guard cutsOut else { continue }
            do {
                let subjects = try await SubjectDetector.detect(in: image)
                new[index].background.masks = try subjects.map { .init(file: try addMask($0.mask, stickerID: stickerID, in: pack), kind: $0.kind) }
                new[index].background.isEnabled = true
                new[index].background.useRecommendedEdges()
                isShaped = true
            } catch let error as SubjectDetectionError { swap.failure = error }
        }
        try Task.checkCancellation()

        if let layerID {
            swap.document.updateLayer(layerID) { $0.content = .image(new[0]) }
            return swap
        }
        swap.document.replaceFrames(sharing: old.asset, with: new)
        swap.document.sample = nil
        if cutsOut, isShaped, let before = try? await renderer.placement(of: document, assets: assets), let after = try? await renderer.placement(of: swap.document, assets: assets) {
            swap.document.canvas.match(before, from: document.canvas, after)
        }
        return swap
    }

    /// ポーズに乗せた頭を、別の写真の頭に入れ替える。首の位置と、手の色も合わせる。
    private func swapHead(in document: StickerEditDocument, with source: EditFrame, old: EditFrame, stickerID: String, pack: LocatedPack) async throws -> ImageSwap {
        let assets = StudioFiles(pack: pack.directory, stickerID: stickerID).assets
        var frame = source, swap = ImageSwap(document: document), head = PoseHead(frame: source)
        do {
            guard let found = try await HeadFinder.heads(in: try await renderer.sourceImage(source, assets: assets)).max(by: { $0.mask.coverage < $1.mask.coverage }) else { throw SubjectDetectionError.noSubject }
            frame.crop = found.crop
            frame.background.masks = [.init(file: try addMask(found.mask, stickerID: stickerID, in: pack))]
            frame.background.isEnabled = true
            frame.background.useRecommendedEdges()
            head = PoseHead(frame: frame, eyes: found.eyes, tone: found.tone)
        } catch let error as SubjectDetectionError { swap.failure = error }
        try Task.checkCancellation()
        swap.document.replaceFrames(sharing: old.asset, with: [frame])
        // 首が離れないよう、下の端の位置と幅をそろえる。
        let before = StickerGeometry(document, frame: old), after = StickerGeometry(swap.document, frame: frame)
        let factor = min(before.cropRect.width * before.scale / (after.cropRect.width * after.scale), before.cropRect.height * before.scale / (after.cropRect.height * after.scale))
        swap.document.canvas.scale *= factor
        let turn = document.canvas.rotation * .pi / 180, drop = (before.cropRect.height * before.scale - after.cropRect.height * after.scale * factor) / 2
        swap.document.canvas.offset.x -= drop * sin(turn) / document.canvas.size.width
        swap.document.canvas.offset.y += drop * cos(turn) / document.canvas.size.height
        if swap.failure == nil { swap.document.dress(head) }
        return swap
    }
}

extension StickerEditDocument {
    /// 同じ画像を使っているコマを入れ替える。動きを付けたコマは、動きと表示時間を保つ。
    mutating func replaceFrames(sharing asset: String, with new: [EditFrame]) {
        let targets = frames.indices.filter { frames[$0].asset == asset }
        if targets.count == frames.count, frames.allSatisfy({ $0.motion == FrameMotion() }) {
            frames = new
            for index in layers.indices { layers[index].frameID = nil }
            return
        }
        for (order, index) in targets.enumerated() {
            var frame = new[order % new.count]
            (frame.id, frame.delay, frame.motion) = (frames[index].id, frames[index].delay, frames[index].motion)
            frames[index] = frame
        }
    }
}
