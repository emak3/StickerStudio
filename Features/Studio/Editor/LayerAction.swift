import ImagePlayground
import SwiftUI

/// レイヤーに対する操作。一覧、選択中のボタン、画像の長押しのどこから使っても、同じ名前と働きにする。
enum LayerAction: CaseIterable, Identifiable {
    case duplicate, rename, visibility, lock, forward, backward, flip, mask, clip, group, ungroup, merge, delete
    var id: Self { self }

    static let sections: [[LayerAction]] = [[.duplicate, .rename, .visibility, .lock], [.forward, .backward, .flip], [.mask, .clip], [.group, .ungroup, .merge], [.delete]]
    /// 画像の長押しで出すもの。
    static let quick: [LayerAction] = [.duplicate, .delete, .forward, .backward, .flip, .lock]

    func title(_ layer: StickerLayer) -> String {
        switch self {
        case .duplicate: "複製"
        case .rename: "名前を変更"
        case .visibility: layer.isVisible ? "非表示" : "表示"
        case .lock: layer.isLocked ? "ロックを解除" : "ロック"
        case .forward: "手前へ移動"
        case .backward: "奥へ移動"
        case .flip: "左右反転"
        case .mask: layer.mask == nil ? "マスクを追加" : "マスクを編集"
        case .clip: layer.isClipped ? "下の形での切り抜きをやめる" : "下のレイヤーの形で切り抜く"
        case .group: "下のレイヤーとグループ化"
        case .ungroup: "グループを解除"
        case .merge: "下のレイヤーと結合"
        case .delete: "削除"
        }
    }

    func symbol(_ layer: StickerLayer) -> String {
        switch self {
        case .duplicate: "plus.square.on.square"
        case .rename: "pencil"
        case .visibility: layer.isVisible ? "eye.slash" : "eye"
        case .lock: layer.isLocked ? "lock.open" : "lock"
        case .forward: "square.2.layers.3d.top.filled"
        case .backward: "square.2.layers.3d.bottom.filled"
        case .flip: "arrow.left.and.right.righttriangle.left.righttriangle.right"
        case .mask: "circle.dashed"
        case .clip: "arrow.turn.left.down"
        case .group: "link"
        case .ungroup: "personalhotspot.slash"
        case .merge: "square.stack.3d.down.right"
        case .delete: "trash"
        }
    }

    /// そのレイヤーでは意味がない操作は、出さない。
    @MainActor func isShown(_ layer: StickerLayer, _ model: StickerEditorModel) -> Bool {
        let isBack = layer.id == model.document.layers.first?.id
        return switch self {
        case .duplicate, .delete: !layer.isSubject
        case .rename, .visibility, .lock: true
        case .forward, .backward: model.document.layers.count > 1
        case .flip, .mask: !layer.isAdjustment || self == .mask
        case .clip: !isBack
        case .group: !isBack && layer.groupID == nil
        case .ungroup: layer.groupID != nil
        case .merge: model.canMergeDown(layer.id)
        }
    }

    @MainActor func isEnabled(_ layer: StickerLayer, _ model: StickerEditorModel) -> Bool {
        switch self {
        case .forward: layer.id != model.document.layers.last?.id
        case .backward: layer.id != model.document.layers.first?.id
        case .delete: !layer.isLocked
        default: true
        }
    }

    @MainActor func perform(_ layer: StickerLayer, _ model: StickerEditorModel) {
        let id = layer.id
        switch self {
        case .duplicate: model.duplicateLayer(id)
        case .rename: model.renamingLayer = layer
        case .visibility: model.edit { $0.updateLayer(id) { $0.isVisible.toggle() } }
        case .lock: model.edit { $0.updateLayer(id) { $0.isLocked.toggle() } }
        case .forward: model.moveLayer(id, by: 1)
        case .backward: model.moveLayer(id, by: -1)
        case .flip: model.choose(id); model.flipSelected()
        case .mask: model.addMask(to: id)
        case .clip: model.edit { $0.updateLayer(id) { $0.isClipped.toggle() } }
        case .group: model.groupWithBelow(id)
        case .ungroup: model.ungroup(id)
        case .merge: model.run { await model.mergeDown(id) }
        case .delete: model.removeLayer(id)
        }
    }
}

/// レイヤーの操作のメニュー。
struct LayerMenu: View {
    let model: StickerEditorModel
    let layer: StickerLayer
    /// すぐ隣にボタンがあり、ここには出さないもの。
    var hidden: [LayerAction] = []

    var body: some View {
        ForEach(LayerAction.sections, id: \.self) { section in
            Section {
                ForEach(section.filter { $0.isShown(layer, model) && !hidden.contains($0) }) { action in
                    Button(action.title(layer), systemImage: action.symbol(layer), role: action == .delete ? .destructive : nil) {
                        withAnimation(DS.Motion.panel) { action.perform(layer, model) }
                    }
                    .disabled(!action.isEnabled(layer, model))
                }
            }
        }
    }
}

/// 入れ替える画像の選び方。
struct SwapButtons: View {
    let model: StickerEditorModel
    let layer: StickerLayer
    @Environment(\.supportsImagePlayground) private var supportsGenmoji

    var body: some View {
        // ポーズに乗せるのは頭だけなので、写真から選ぶ。
        ForEach(ImagePickSource.photographs + (supportsGenmoji && !(layer.isSubject && !model.document.poseLayers.isEmpty) ? [.genmoji] : [])) { source in Button(source.title, systemImage: source.symbol) { model.pickSwap(layer.id, from: source) } }
    }
}
