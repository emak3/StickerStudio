import SwiftUI

/// はがすシートと、貼る手帳の置き場所。
///
/// シートの下に、画面いっぱいの手帳を置いた1つの机。机は縦にスクロールし、シールを持つと手帳が全部見えるところまで進む。
struct PeelLayout: Equatable {
    /// 上のバーの高さ。貼り終わって開くパックの画面と、手帳の場所をそろえる。
    static let bar: CGFloat = 54
    let size: CGSize
    /// 手帳を下げている分。机をスクロールできる長さと同じ。
    let drop: CGFloat
    let paper: CGRect
    let album: AlbumLayout
    let pages: [Range<Int>]
    /// 手帳が全部見えるところまで進めたときの、スタンプの場所。
    let cells: [CGRect]

    @MainActor init(size: CGSize, insets: EdgeInsets, home: CGFloat, isLow: Bool, heading: CGFloat, count: Int, hasNote: Bool) {
        let album = AlbumLayout.fitting(size, insets: insets, home: home, isLow: isLow, heading: heading, count: count, hasNote: hasNote), top = album.frame.right.minY, margin = DS.Space.margin
        let sheet = max(120, min(size.width - margin * 2, size.height * (size.width > size.height ? 0.6 : 0.42) - margin, 320))
        (self.size, self.album, drop) = (size, album, sheet + margin * 2)
        paper = CGRect(x: (size.width - sheet) / 2, y: top + margin / 2, width: sheet, height: sheet)
        pages = album.pages(count: count, hasNote: hasNote)
        cells = album.cells(count: count, heading: min(heading, 128))
    }

    /// 開いているページのスタンプ。見開きでは2ページ分。
    func visible(at place: Int) -> Range<Int> {
        let page = album.page(of: place, in: pages), last = album.isSpread ? min(page + 1, pages.count - 1) : page
        return pages[page].lowerBound..<min(cells.count, max(pages[page].lowerBound, pages[last].upperBound))
    }

    /// 指にいちばん近い場所。手帳の上でなければnil。
    func cell(at point: CGPoint, in visible: Range<Int>) -> Int? {
        guard (album.isSpread ? album.frame.right.union(album.frame.left) : album.frame.right).insetBy(dx: -8, dy: -24).contains(point) else { return nil }
        return visible.min { hypot(cells[$0].midX - point.x, cells[$0].midY - point.y) < hypot(cells[$1].midX - point.x, cells[$1].midY - point.y) }
    }

    /// 手帳の外側の端へ運んだときに、めくる先。
    func turn(at point: CGPoint, from place: Int) -> Int? {
        let page = album.page(of: place, in: pages), step = album.isSpread ? 2 : 1, back = album.isSpread ? album.frame.left.minX : album.frame.axis
        let next = point.x > album.frame.right.maxX - 6 ? page + step : point.x < back + 6 ? page - step : page
        return next != page && pages.indices.contains(next) && pages[next].lowerBound < max(1, cells.count) ? pages[next].lowerBound : nil
    }
}
