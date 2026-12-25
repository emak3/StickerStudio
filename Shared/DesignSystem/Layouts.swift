import SwiftUI

/// 並べ替えられる一覧。iOS 27以降ではドラッグで動かせる。それ以前は長押しメニューの「前へ」「後ろへ」を使う。
struct ReorderableForEach<Item: Identifiable, Content: View>: View where Item.ID: Sendable {
    let items: [Item]
    @ViewBuilder let content: (Item) -> Content

    var body: some View {
        if #available(iOS 27, *) { ForEach(items) { content($0) }.reorderable() } else { ForEach(items) { content($0) } }
    }
}

extension View {
    /// - Parameter move: 動かす項目と、その直前に入れる項目。nilなら末尾。
    @ViewBuilder func reorders<Item: Identifiable>(_ type: Item.Type, isEnabled: Bool, move: @escaping ([Item.ID], Item.ID?) -> Void) -> some View where Item.ID: Sendable {
        if #available(iOS 27, *) {
            reorderContainer(for: type, isEnabled: isEnabled) { difference in
                switch difference.destination.position {
                case .before(let id): move(difference.sources, id)
                case .end: move(difference.sources, nil)
                @unknown default: break
                }
            }
        } else { self }
    }
}

extension Array where Element: Hashable {
    /// `ids` を、`target` の直前（nilなら末尾）へ動かした並び。
    func moving(_ ids: [Element], before target: Element?) -> [Element] {
        let moving = Set(ids)
        guard !(target.map(moving.contains) ?? false) else { return self }
        var rest = filter { !moving.contains($0) }
        rest.insert(contentsOf: filter(moving.contains), at: target.flatMap(rest.firstIndex) ?? rest.count)
        return rest
    }

    /// 1つ前か後ろへ動かした並び。端なら変わらない。
    func shifting(_ id: Element, by offset: Int) -> [Element] {
        guard let index = firstIndex(of: id), indices.contains(index + offset) else { return self }
        var copy = self
        copy.swapAt(index, index + offset)
        return copy
    }
}
