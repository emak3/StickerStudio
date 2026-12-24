import SwiftUI

/// 3列のうち、最初の1枚だけを4倍の大きさで見せる並べ方。
struct MosaicLayout: Layout {
    var spacing = DS.Grid.gap

    static func frames(count: Int, width: CGFloat, spacing: CGFloat) -> [CGRect] {
        let unit = max(0, (width - spacing * 2) / 3), step = unit + spacing
        return (0..<count).map { index in
            switch index {
            case 0: CGRect(x: 0, y: 0, width: unit * 2 + spacing, height: unit * 2 + spacing)
            case 1, 2: CGRect(x: step * 2, y: step * CGFloat(index - 1), width: unit, height: unit)
            default: CGRect(x: step * CGFloat(index % 3), y: step * CGFloat(index / 3 + 1), width: unit, height: unit)
            }
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: Self.frames(count: subviews.count, width: width, spacing: spacing).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, Self.frames(count: subviews.count, width: bounds.width, spacing: spacing)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }
}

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
