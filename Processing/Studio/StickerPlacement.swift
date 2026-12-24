import CoreGraphics
import Foundation

/// 透明でない部分の位置。揃えたり、枠に合わせたりするときの基準にする。
struct StickerPlacement: Sendable {
    /// 縮小して測った、絵の見えている範囲。
    var content: CGRect
    /// 端から空ける幅。
    var inset: CGFloat
    /// 測ったときの大きさに対する、今の大きさの倍率。
    var applied: CGFloat
}

extension StickerRenderer {
    func placement(of document: StickerEditDocument, assets: URL) throws -> StickerPlacement {
        var plain = document
        // 拡大した画像がはみ出していても全体を測れるよう、縮小した状態で調べる。
        plain.canvas.scale = 0.5
        plain.canvas.offset = .zero
        plain.layers = [.subject]
        plain = plain.resting
        for index in plain.frames.indices { plain.frames[index].motion = FrameMotion() }
        plain.outline.isEnabled = false
        plain.shadow.isEnabled = false
        var content = CGRect.null // アニメーションでは、全コマが収まる範囲に合わせる。
        for index in plain.frames.indices {
            if let visible = try render(plain, frame: index, assets: assets).visibleBounds { content = content.union(visible) }
        }
        guard !content.isNull else { throw StickerRenderError.empty }
        let canvas = document.canvas
        return StickerPlacement(
            content: content, inset: (canvas.margin + (document.outline.isEnabled ? document.outline.width : 0)) * canvas.shortSide,
            // 縁取りの分だけ画像が内側に縮むため、測ったときとの基準の違いも含めて比べる。
            applied: StickerGeometry(document, frame: document.frames[0]).scale / StickerGeometry(plain, frame: plain.frames[0]).scale)
    }
}

extension StickerRenderer {
    /// すでに編集してあるスタンプの見た目を、テンプレートに置き換える。何度選び直しても、大きさがずれていかない。
    func restyled(_ document: StickerEditDocument, with template: StickerTemplate, assets: URL) throws -> StickerEditDocument {
        var document = document
        template.style(&document)
        (document.canvas.scale, document.canvas.offset, document.canvas.rotation) = (1, .zero, 0)
        if document.frames.contains(where: { !$0.background.activeMasks.isEmpty }) { document.canvas.fit(try placement(of: document, assets: assets)) }
        template.arrange(&document.canvas)
        return document
    }
}

extension CanvasSettings {
    /// 余白の内側に揃える。0は中央、-1は左・上、1は右・下、nilは今のまま。
    mutating func align(x: Int?, y: Int?, _ placement: StickerPlacement) {
        let (content, inset) = (placement.content, placement.inset)
        func offset(_ side: Int, _ low: CGFloat, _ high: CGFloat, _ length: CGFloat) -> CGFloat {
            // 中央からの距離を、今の大きさでの距離に直して求める。
            let (low, high) = ((low - length / 2) * placement.applied, (high - length / 2) * placement.applied)
            return switch side { case 0: -(low + high) / 2 / length; case ..<0: (inset - length / 2 - low) / length; default: (length / 2 - inset - high) / length }
        }
        if let x { self.offset.x = offset(x, content.minX, content.maxX, size.width) }
        if let y { self.offset.y = offset(y, content.minY, content.maxY, size.height) }
    }

    /// 入れ替える前の絵が見えていた範囲に、新しい絵を収める。
    mutating func match(_ old: StickerPlacement, from canvas: CanvasSettings, _ new: StickerPlacement) {
        let factor = min(old.content.width * old.applied / (new.content.width * new.applied), old.content.height * old.applied / (new.content.height * new.applied))
        let next = min(4, max(0.1, scale * factor)), applied = new.applied * next / scale
        /// 見えている範囲の中心の、キャンバスの中央からのずれ。
        func shift(_ middle: CGFloat, _ length: CGFloat, _ applied: CGFloat) -> CGFloat { (middle - length / 2) * applied / length }
        offset = CGPoint(x: canvas.offset.x + shift(old.content.midX, size.width, old.applied) - shift(new.content.midX, size.width, applied),
                         y: canvas.offset.y + shift(old.content.midY, size.height, old.applied) - shift(new.content.midY, size.height, applied))
        scale = next
    }

    /// 余白の内側にちょうど収まる大きさと位置にする。
    mutating func fit(_ placement: StickerPlacement) {
        let content = placement.content, size = size
        let factor = min((size.width - placement.inset * 2) / content.width, (size.height - placement.inset * 2) / content.height)
        let base = scale / placement.applied
        scale = min(4, max(0.1, base * factor))
        offset = CGPoint(x: -(content.midX - size.width / 2) * scale / base / size.width,
                         y: -(content.midY - size.height / 2) * scale / base / size.height)
    }
}
