import SwiftUI

/// 切れ目の入ったシールシート。はがしたところは、下の剥離紙が見える。
struct StickerSheet: View {
    let sticker: PeelSticker
    let side: CGFloat

    var body: some View {
        let size = sticker.size(fitting: side * 0.8), hole = Capsule().path(in: CGRect(x: side / 2 - 17, y: 10, width: 34, height: 8))
        ZStack {
            // 店でつるすための穴。
            Rectangle().fill(Paper.vinyl).mask { Path { $0.addRoundedRect(in: CGRect(x: 0, y: 0, width: side, height: side), cornerSize: CGSize(width: 12, height: 12), style: .continuous); $0.addPath(hole) }.fill(style: FillStyle(eoFill: true)) }
                .compositingGroup().shadow(color: .black.opacity(0.16), radius: 1, y: 1).shadow(DS.Shadow.card)
            // 切れ目の分だけ、シールよりひと回り大きい。
            liner.mask { cut(size, grown: 2.5) }
            // シートの厚みが、くぼみの上の縁に落とす影。
            Color.black.opacity(0.28).mask { ZStack { cut(size, grown: 2.5); cut(size, grown: 2.5).offset(y: 2).blur(radius: 1.2).blendMode(.destinationOut) }.compositingGroup() }
        }
        .frame(width: side, height: side)
    }

    private func cut(_ size: CGSize, grown: CGFloat) -> some View {
        Image(decorative: sticker.image, scale: 1).renderingMode(.template).resizable().frame(width: size.width + grown, height: size.height + grown)
    }

    /// 剥離紙の裏の印刷に似せた、細い斜めの線。
    private var liner: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Paper.liner))
            let lines = Path { path in
                for x in stride(from: -size.height, to: size.width, by: 9) { path.move(to: CGPoint(x: x, y: size.height)); path.addLine(to: CGPoint(x: x + size.height, y: 0)) }
            }
            context.stroke(lines, with: .color(Paper.linerLine.opacity(0.55)), lineWidth: 0.75)
        }
    }
}

/// 貼る先のシール帳。ライブラリやスタジオで開く手帳と、同じ部品で描く。
struct StickerBook<Content: View>: View {
    let located: LocatedPack
    let layout: PeelLayout
    /// 画面の座標で置く、ページの中身。
    @ViewBuilder let content: Content

    var body: some View {
        let leaf = layout.frame.leaf
        RingBinder(frame: layout.frame, isSpread: false, count: 1, tone: located.thumbnailURL, opensCover: true, spare: 2, index: .constant(0)) { _ in
            ZStack(alignment: .topLeading) {
                PageFace(rings: layout.frame.rings)
                Text(located.pack.title).font(.title3.bold()).lineLimit(1).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .frame(width: leaf.maxX - layout.contentX - DS.Space.m, height: PeelLayout.heading, alignment: .leading).offset(x: layout.contentX - leaf.minX)
                ZStack { content }.frame(width: leaf.width, height: leaf.height, alignment: .topLeading).offset(x: -leaf.minX, y: -leaf.minY)
            }
        } cover: { PackCover(located: located, labelFont: .title2.bold()) }
    }
}
