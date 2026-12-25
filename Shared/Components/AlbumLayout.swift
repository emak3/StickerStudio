import CoreGraphics

/// 手帳のページ割り。縦向きは右のページだけを使い、横向きは見開きの両方を使う。
struct AlbumLayout: Equatable {
    static let gap: CGFloat = 12, outer: CGFloat = 14, edge: CGFloat = 14

    let frame: BinderFrame
    let isSpread: Bool
    let columns: Int
    let rows: Int
    /// 名前を書く最初のページは、その分だけ行が減る。
    let firstRows: Int
    let cell: CGFloat
    let rowGap: CGFloat
    let firstRowGap: CGFloat

    init(frame: BinderFrame, isSpread: Bool, heading: CGFloat) {
        (self.frame, self.isSpread) = (frame, isSpread)
        let width = max(60, frame.leaf.width - BinderFrame.binding - Self.outer), height = max(60, frame.leaf.height - Self.edge * 2)
        let columns = max(2, Int((width + Self.gap) / ((width > 560 ? 130 : 76) + Self.gap)))
        // 低い画面でも、最初のページに名前と1行は入るようにする。ほかのページには、なるべく2行入れる。
        let two = (height - Self.gap) / 2, widest = min((width - Self.gap * CGFloat(columns - 1)) / CGFloat(columns), max(44, height - heading)), cell = two >= 72 ? min(widest, two) : widest
        rows = max(1, Int((height + Self.gap) / (cell + Self.gap)))
        firstRows = max(1, Int((height - heading + Self.gap) / (cell + Self.gap)))
        func spread(_ rows: Int, _ height: CGFloat) -> CGFloat { rows > 1 ? min(26, (height - cell * CGFloat(rows)) / CGFloat(rows - 1)) : Self.gap }
        (rowGap, firstRowGap) = (spread(rows, height), spread(firstRows, height - heading))
        (self.columns, self.cell) = (columns, cell)
    }

    /// 各ページに貼るスタンプの範囲。注意書きと、見開きをそろえる白いページは、スタンプの数より後ろの番号にする。
    func pages(count: Int, hasNote: Bool) -> [Range<Int>] {
        var pages = [0..<min(count, columns * firstRows)]
        while let last = pages.last?.upperBound, last < count { pages.append(last..<min(count, last + columns * rows)) }
        if hasNote { pages.append(count..<count + 1) }
        if isSpread, !pages.count.isMultiple(of: 2) { pages.append(count + 1..<count + 2) }
        return pages
    }

    /// その番号のスタンプがあるページ。見開きでは左のページを返す。
    func page(of index: Int, in pages: [Range<Int>]) -> Int {
        let page = pages.lastIndex { $0.lowerBound <= index } ?? 0
        return isSpread ? page - page % 2 : page
    }

    /// 各ページのスタンプの場所。手帳と同じ座標で、開いていないページの分も返す。
    func cells(count: Int, heading: CGFloat) -> [CGRect] {
        let used = cell * CGFloat(columns) + Self.gap * CGFloat(columns - 1), room = frame.leaf.width - BinderFrame.binding - Self.outer
        return pages(count: count, hasNote: false).enumerated().flatMap { page, range -> [CGRect] in
            guard range.upperBound <= count else { return [] }
            let isLeft = isSpread && page.isMultiple(of: 2), leaf = isLeft ? frame.leftLeaf : frame.leaf, gap = page == 0 ? firstRowGap : rowGap
            let x = leaf.minX + (isLeft ? Self.outer : BinderFrame.binding) + (room - used) / 2, y = leaf.minY + Self.edge + (page == 0 ? heading : 0)
            return (0..<range.count).map { CGRect(x: x + CGFloat($0 % columns) * (cell + Self.gap), y: y + CGFloat($0 / columns) * (cell + gap), width: cell, height: cell) }
        }
    }
}
