import Foundation

/// 取り消しとやり直しで、何の操作かを伝えるための名前。
///
/// 操作ごとに名前を渡す代わりに、前後の編集データを比べて決める。渡し忘れて違う名前が出ることがない。
extension StickerEditDocument {
    func changeName(from old: Self) -> String {
        let moved = { (document: Self) in document.frames.contains { $0.motion != FrameMotion() } }
        if moved(self) != moved(old) || (animation.picture, animation.text) != (old.animation.picture, old.animation.text) { return "動き" }
        if frames.count != old.frames.count { return frames.count > old.frames.count ? "コマの追加" : "コマの削除" }
        if frames.map(\.id) != old.frames.map(\.id) { return "コマの並べ替え" }
        for (new, old) in zip(frames, old.frames) { if let name = new.changeName(from: old) { return name } }
        if let name = layerChange(from: old) { return name }
        if adjustments.opacity != old.adjustments.opacity { return "不透明度" }
        if adjustments != old.adjustments { return "色調補正" }
        if filter != old.filter { return "フィルター" }
        if outline != old.outline { return "縁取り" }
        if shadow != old.shadow { return "影" }
        if canvas.size != old.canvas.size { return "キャンバスのサイズ" }
        if canvas.corners != old.canvas.corners { return "変形" }
        if (canvas.scale, canvas.rotation) != (old.canvas.scale, old.canvas.rotation) { return "大きさと回転" }
        if canvas.offset != old.canvas.offset { return "移動" }
        if canvas != old.canvas { return "余白" }
        if animation != old.animation { return "再生の設定" }
        return name == old.name ? "編集" : "名前の変更"
    }

    private func layerChange(from old: Self) -> String? {
        let (now, before) = (Set(layers.map(\.id)), Set(old.layers.map(\.id)))
        let added = layers.filter { !before.contains($0.id) }, removed = old.layers.filter { !now.contains($0.id) }
        if !added.isEmpty, !removed.isEmpty { return "レイヤーの結合" }
        if let layer = added.last { return "\(layer.kindName)の追加" }
        if let layer = removed.last { return "\(layer.kindName)の削除" }
        if layers.map(\.id) != old.layers.map(\.id) { return "重なり順" }
        for (new, old) in zip(layers, old.layers) where new != old { return new.changeName(from: old) }
        return nil
    }
}

private extension EditFrame {
    func changeName(from old: Self) -> String? {
        if crop != old.crop {
            var flipped = crop
            (flipped.flipsHorizontally, flipped.flipsVertically, flipped.rect, flipped.angle) = (old.crop.flipsHorizontally, old.crop.flipsVertically, old.crop.rect, old.crop.angle)
            let isFlip = flipped == old.crop && (crop.flipsHorizontally, crop.flipsVertically) != (old.crop.flipsHorizontally, old.crop.flipsVertically)
            return isFlip ? "反転" : "切り取り"
        }
        if (background.masks, background.isEnabled, background.isInverted) != (old.background.masks, old.background.isEnabled, old.background.isInverted) { return "切り抜き" }
        if background != old.background { return "境界線" }
        if eraserStrokes != old.eraserStrokes { return "消しゴム" }
        if retouches != old.retouches { return "修復" }
        if delay != old.delay { return "表示時間" }
        return self == old ? nil : "動き"
    }
}

private extension StickerLayer {
    func changeName(from old: Self) -> String {
        if content != old.content {
            if let image, let before = old.image, let name = image.changeName(from: before) { return name }
            if let text, let before = old.text {
                if text.text != before.text || text.pictures != before.pictures { return "文字の入力" }
                return text.size == before.size ? "文字の設定" : "文字の大きさ"
            }
            return strokes == nil ? "図形の設定" : "手描き"
        }
        if scale != old.scale || rotation != old.rotation { return "大きさと回転" }
        if position != old.position { return "移動" }
        if isFlipped != old.isFlipped { return "反転" }
        if isVisible != old.isVisible { return isVisible ? "表示" : "非表示" }
        if isLocked != old.isLocked { return isLocked ? "ロック" : "ロックの解除" }
        if mask != old.mask { return "マスク" }
        if opacity != old.opacity { return "不透明度" }
        if blend != old.blend { return "合成方法" }
        if isClipped != old.isClipped { return "下の形で切り抜き" }
        if groupID != old.groupID { return "グループ" }
        if adjustments != old.adjustments { return "色調補正" }
        if filter != old.filter { return "フィルター" }
        if lettering != old.lettering { return "文字の飾り" }
        if outline != old.outline { return "縁取り" }
        if shadow != old.shadow { return "影" }
        if corners != old.corners { return "変形" }
        return name == old.name ? "レイヤー" : "名前の変更"
    }
}
