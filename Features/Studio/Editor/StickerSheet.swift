import SwiftUI

/// 切れ目の入ったシールシート。はがしたところは、下の剥離紙が見える。
struct StickerSheet: View {
    let sticker: PeelSticker
    let side: CGFloat

    var body: some View {
        let size = sticker.size(fitting: side * 0.8)
        ZStack {
            SheetBoard()
            // 切れ目の分だけ、シールよりひと回り大きい。
            LinerPaper().mask { cut(size, grown: 2.5) }
            // シートの厚みが、くぼみの上の縁に落とす影。
            Color.black.opacity(0.28).mask { ZStack { cut(size, grown: 2.5); cut(size, grown: 2.5).offset(y: 2).blur(radius: 1.2).blendMode(.destinationOut) }.compositingGroup() }
        }
        .frame(width: side, height: side)
    }

    private func cut(_ size: CGSize, grown: CGFloat) -> some View {
        Image(decorative: sticker.image, scale: 1).renderingMode(.template).resizable().frame(width: size.width + grown, height: size.height + grown)
    }
}

/// 剥離紙。裏の印刷に似せた、細い斜めの線が入っている。
struct LinerPaper: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Paper.liner))
            let lines = Path { path in
                for x in stride(from: -size.height, to: size.width, by: 9) { path.move(to: CGPoint(x: x, y: size.height)); path.addLine(to: CGPoint(x: x + size.height, y: 0)) }
            }
            context.stroke(lines, with: .color(Paper.linerLine.opacity(0.55)), lineWidth: 0.75)
        }
    }
}
