import SwiftUI

/// 保存した絵をシートからはがして、シール帳に貼る。貼った場所が、パックの中の順番になる。
struct PeelScene: View {
    let sticker: PeelSticker
    let pack: LocatedPack
    let stickerID: String
    /// 編集していたときの、画像の場所。
    let origin: CGRect
    /// 貼り終わったときの、スタンプの順番を渡す。
    let onEnd: ([String]) -> Void
    @State private var order: [String]
    @State private var isTouched = false
    @State private var isLifted = false
    @State private var isPlaced = false
    @State private var isShown = false
    @State private var autoplay = 0
    /// 見せているスタンプの、先頭の位置。
    private let first: Int
    private let count: Int

    init(sticker: PeelSticker, pack: LocatedPack, stickerID: String, origin: CGRect, onEnd: @escaping ([String]) -> Void) {
        (self.sticker, self.pack, self.stickerID, self.origin, self.onEnd) = (sticker, pack, stickerID, origin, onEnd)
        let ids = pack.pack.stickers.map(\.id), index = ids.firstIndex(of: stickerID) ?? 0, shown = PeelLayout.columns * PeelLayout.maxRows
        // 自分の場所が入る範囲を、行の頭から見せる。
        first = max(0, min(index / PeelLayout.columns * PeelLayout.columns, (max(0, ids.count - shown) + PeelLayout.columns - 1) / PeelLayout.columns * PeelLayout.columns))
        count = max(1, min(shown, ids.count - first))
        _order = State(initialValue: ids)
    }

    var body: some View {
        GeometryReader { proxy in
            let safe = proxy.safeAreaInsets, layout = PeelLayout(size: CGSize(width: proxy.size.width + safe.leading + safe.trailing, height: proxy.size.height + safe.top + safe.bottom), top: safe.top, bottom: safe.bottom, count: count)
            ZStack {
                // 机。貼り終わって開く手帳と同じ色にする。
                PackBackdrop(url: pack.thumbnailURL).opacity(isShown ? 1 : 0)
                StickerSheet(sticker: sticker, side: layout.paper.width).position(x: layout.paper.midX, y: layout.paper.midY)
                    .offset(y: isPlaced ? -40 : 0).opacity(isShown && !isPlaced ? 1 : 0)
                book(layout).geometryGroup().compositingGroup().opacity(isShown ? 1 : 0).offset(y: isShown ? 0 : 160)
                PeelSurface(sticker: sticker, layout: layout, startSlot: (order.firstIndex(of: stickerID) ?? first) - first, origin: origin, autoplay: autoplay, onEvent: handle)
            }
            .ignoresSafeArea()
            .overlay(alignment: .topTrailing) {
                Button("貼る") { autoplay += 1; withAnimation(DS.Motion.quick) { isTouched = true } }.font(.headline).buttonStyle(.glass).controlSize(.large).buttonBorderShape(.capsule)
                    .padding(.trailing, DS.Space.margin).padding(.top, proxy.safeAreaInsets.top < 10 ? DS.Space.m : 0).opacity(isTouched || !isShown ? 0 : 1).allowsHitTesting(!isTouched)
            }
        }
        .onAppear { withAnimation(DS.Motion.morph) { isShown = true } }
    }

    private func book(_ layout: PeelLayout) -> some View {
        StickerBook(located: pack, layout: layout) {
            let shown = Array(order.dropFirst(first).prefix(count))
            ForEach(shown, id: \.self) { id in
                let cell = layout.cells[shown.firstIndex(of: id) ?? 0]
                Group {
                    if id == stickerID { RoundedRectangle(cornerRadius: DS.Radius.small).fill(.primary.opacity(isPlaced ? 0 : isLifted ? 0.12 : 0.05)) } else if let item = pack.pack.stickers.first(where: { $0.id == id }) {
                        // 紙に貼ってあるので、影は薄く短い。
                        StickerThumbnail(url: pack.stillURL(item), maxPixel: 240, isDieCut: true).shadow(color: .black.opacity(0.28), radius: 1.2, y: 0.8)
                    }
                }
                .frame(width: cell.width, height: cell.height).position(x: cell.midX, y: cell.midY)
            }
        }
    }

    private func handle(_ event: PeelView.Event) {
        switch event {
        case .touched: withAnimation(DS.Motion.quick) { isTouched = true }
        case .settled: withAnimation(DS.Motion.quick) { isTouched = false }
        case .lifted: withAnimation(DS.Motion.panel) { isLifted = true }
        case .hovering(let index):
            // 運んできた場所を空けるように、まわりのスタンプがよける。
            withAnimation(DS.Motion.panel) {
                order.removeAll { $0 == stickerID }
                order.insert(stickerID, at: min(order.count, first + index))
            }
        case .placed: withAnimation(DS.Motion.panel) { isPlaced = true }
        case .finished: onEnd(order)
        }
    }
}
