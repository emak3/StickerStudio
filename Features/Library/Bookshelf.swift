import SwiftUI

/// 手帳を並べる棚。
struct Bookshelf<Cell: View>: View {
    private static var gap: CGFloat { 20 }
    private static var rowGap: CGFloat { 26 }
    let packs: [LocatedPack]
    /// 1冊の幅の目安。
    let minimum: CGFloat
    let isSingle: Bool
    @ViewBuilder let cell: (LocatedPack) -> Cell
    @State private var width: CGFloat = 0

    var body: some View {
        let room = max(1, width - DS.Space.margin * 2), columns = isSingle ? 1 : max(2, Int((room + Self.gap) / (minimum + Self.gap)))
        let book = min(isSingle ? 260 : .infinity, (room - Self.gap * CGFloat(columns - 1)) / CGFloat(columns))
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(max(1, book)), spacing: Self.gap, alignment: .top), count: columns), spacing: Self.rowGap) {
            ReorderableForEach(items: packs) { cell($0) }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, DS.Space.m)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// すべてのスタンプを、パックごとに並べる。数が多くても軽いよう、1段ずつ作る。
struct StickerGroups<Cell: View>: View {
    let groups: [(pack: LocatedPack, stickers: [Sticker])]
    let minimum: CGFloat
    @ViewBuilder let cell: (LocatedPack, Sticker) -> Cell
    @State private var width: CGFloat = 0

    var body: some View {
        let columns = max(2, Int((width - DS.Space.margin * 2 + DS.Grid.gap) / (minimum + DS.Grid.gap)))
        LazyVStack(spacing: 0) {
            ForEach(groups, id: \.pack.id) { group in
                NavigationLink(value: group.pack.id) {
                    HStack(spacing: DS.Space.xs) {
                        Text(group.pack.pack.title).font(.title3.bold()).lineLimit(1)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
                        Spacer(minLength: DS.Space.s)
                        Text("\(group.stickers.count)個").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .frame(minHeight: DS.Size.touch).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityAddTraits(.isHeader)
                .padding(.top, DS.Space.l)
                ForEach(rows(group, columns)) { row in
                    HStack(spacing: DS.Grid.gap) {
                        ForEach(0..<columns, id: \.self) { place in
                            if row.stickers.indices.contains(place) { cell(group.pack, row.stickers[place]).frame(maxWidth: .infinity) } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                        }
                    }
                    .padding(.bottom, DS.Grid.gap)
                }
            }
        }
        .padding(.horizontal, DS.Space.margin)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private struct Row: Identifiable { let id: String; let stickers: [Sticker] }

    private func rows(_ group: (pack: LocatedPack, stickers: [Sticker]), _ columns: Int) -> [Row] {
        stride(from: 0, to: group.stickers.count, by: columns).map { start in
            Row(id: "\(group.pack.id)-\(columns)-\(start)", stickers: Array(group.stickers[start..<min(start + columns, group.stickers.count)]))
        }
    }
}
