import CoreGraphics

/// はがすシートと、貼るシール帳の置き場所。
struct PeelLayout: Equatable {
    static let columns = 4, maxRows = 3
    static let heading: CGFloat = 52
    let paper: CGRect
    let frame: BinderFrame
    /// 題名とスタンプの左端。
    let contentX: CGFloat
    let cells: [CGRect]

    init(size: CGSize, top: CGFloat, bottom: CGFloat, count: Int) {
        // 右上のボタンの分を空ける。
        let top = top + DS.Size.touch, margin = DS.Space.margin, gap = DS.Space.m, side = DS.Space.m, rows = CGFloat(min(Self.maxRows, max(2, (count + Self.columns - 1) / Self.columns)))
        // 横長では右に見開きを置き、左にシートを置く。細い画面では、見開きの左側が画面の端で切れて見える。
        let isWide = size.width > size.height, isCropped = !isWide && size.width < 600
        let half = isWide ? min(440, (size.width - 240 - margin * 3) / 2) : isCropped ? size.width - BinderFrame.croppedAxis - DS.Space.m : min(440, size.width / 2 - margin)
        let axis = isWide ? size.width - margin * 2 - half : isCropped ? BinderFrame.croppedAxis : size.width / 2
        let edge = BinderFrame.rim * 2 + side, space = isWide ? size.height - top - bottom - margin : size.height * 0.5
        let room = half - BinderFrame.gap - BinderFrame.rim - BinderFrame.binding - side
        let cell = min((room - gap * CGFloat(Self.columns - 1)) / CGFloat(Self.columns), (space - Self.heading - edge - gap * (rows - 1)) / rows)
        let height = Self.heading + cell * rows + gap * (rows - 1) + edge, low = size.height - max(bottom, margin)
        frame = BinderFrame(axis: axis, top: isWide ? (top + low - height) / 2 : low - height, half: CGSize(width: half, height: height))
        let area = isWide ? CGRect(x: margin, y: top, width: frame.left.minX - margin * 2, height: low - top) : CGRect(x: 0, y: top, width: size.width, height: frame.right.minY - top)
        let sheet = max(120, min(area.width - margin * 2, area.height - margin * 2, 320))
        paper = CGRect(x: area.midX - sheet / 2, y: area.midY - sheet / 2, width: sheet, height: sheet)
        let leaf = frame.leaf, used = cell * CGFloat(Self.columns) + gap * CGFloat(Self.columns - 1), start = leaf.minX + BinderFrame.binding + (room - used) / 2
        cells = (0..<count).map { CGRect(x: start + CGFloat($0 % Self.columns) * (cell + gap), y: leaf.minY + Self.heading + CGFloat($0 / Self.columns) * (cell + gap), width: cell, height: cell) }
        contentX = start
    }

    /// 指にいちばん近い場所。パックの上でなければnil。
    func cell(at point: CGPoint) -> Int? {
        guard frame.right.insetBy(dx: -24, dy: -24).contains(point) else { return nil }
        return cells.indices.min { hypot(cells[$0].midX - point.x, cells[$0].midY - point.y) < hypot(cells[$1].midX - point.x, cells[$1].midY - point.y) }
    }
}
