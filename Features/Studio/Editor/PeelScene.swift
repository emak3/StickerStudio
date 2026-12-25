import SwiftUI

/// 保存した絵をシートからはがして、ライブラリと同じ手帳に貼る。貼った場所が、パックの中の順番になる。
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
    /// 開いているところの、スタンプの番号。
    @State private var place: Int
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var scrolled: CGFloat = 0
    @ScaledMetric(relativeTo: .title2) private var heading: CGFloat = 76
    /// 貼り終わって開くパックの画面に、注意書きのページがあるか。ページ割りをそろえる。
    private let hasNote: Bool
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    init(sticker: PeelSticker, pack: LocatedPack, stickerID: String, origin: CGRect, onEnd: @escaping ([String]) -> Void) {
        (self.sticker, self.pack, self.stickerID, self.origin, self.onEnd) = (sticker, pack, stickerID, origin, onEnd)
        let ids = pack.pack.stickers.map(\.id)
        hasNote = ExportPlatform.allCases.contains { !PackCheck($0, pack: pack.pack).issues.isEmpty }
        _order = State(initialValue: ids)
        _place = State(initialValue: ids.firstIndex(of: stickerID) ?? 0)
    }

    private var slot: Int { order.firstIndex(of: stickerID) ?? 0 }

    var body: some View {
        GeometryReader { proxy in
            let safe = proxy.safeAreaInsets, isLow = verticalSizeClass == .compact, insets = EdgeInsets(top: safe.top + (isLow ? 0 : PeelLayout.bar), leading: safe.leading, bottom: safe.bottom, trailing: safe.trailing)
            let layout = PeelLayout(size: CGSize(width: proxy.size.width + safe.leading + safe.trailing, height: proxy.size.height + safe.top + safe.bottom), insets: insets, home: AlbumLayout.homeInset, isLow: isLow, heading: heading, count: order.count, hasNote: hasNote)
            // 持ったあとは机を進めたことにして、手帳を全部見せる。指が触れている面は動かさない。
            let rise = isLifted ? scrolled - layout.drop : 0
            ScrollView {
                ZStack(alignment: .topLeading) {
                    StickerSheet(sticker: sticker, side: layout.paper.width).position(x: layout.paper.midX, y: layout.paper.midY).offset(y: rise).opacity(isShown && !isLifted ? 1 : 0)
                    book.safeAreaPadding(insets).frame(width: layout.size.width, height: layout.size.height).geometryGroup()
                        .offset(y: layout.drop + rise + (isShown ? 0 : 160)).opacity(isShown ? 1 : 0)
                    PeelSurface(sticker: sticker, layout: layout, place: place, scrolled: scrolled, startSlot: slot, origin: origin, autoplay: autoplay, onEvent: handle)
                }
                .frame(width: layout.size.width, height: layout.size.height + layout.drop, alignment: .topLeading)
            }
            .scrollPosition($scroll).scrollIndicators(.hidden).scrollEdgeEffectHidden(true, for: .all).scrollDisabled(isTouched)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { if !isLifted { scrolled = $1 } }
            .ignoresSafeArea()
            // 机。貼り終わって開く手帳と同じ色にする。
            .background { Desk(tone: .pack(pack.thumbnailURL)).ignoresSafeArea().opacity(isShown ? 1 : 0) }
        }
        .overlay {
            GeometryReader { proxy in
                // 横向きのiPhoneでは、開いた手帳に重ならないように、画面の端へ寄せる。
                let isLow = verticalSizeClass == .compact
                Button("貼る", action: stick).font(.headline).buttonStyle(.glass).controlSize(.large).buttonBorderShape(.capsule).dynamicTypeSize(...(isLow ? DynamicTypeSize.large : .accessibility5))
                    .padding(.trailing, isLow ? DS.Space.margin - proxy.safeAreaInsets.trailing : DS.Space.margin).padding(.top, isLow ? 20 : 0).frame(maxWidth: .infinity, alignment: .trailing)
                    .opacity(isTouched || !isShown ? 0 : 1).allowsHitTesting(!isTouched)
            }
        }
        .onAppear { withAnimation(DS.Motion.morph) { isShown = true } }
    }

    private var book: some View {
        var located = pack
        located.pack.stickers = order.compactMap { id in pack.pack.stickers.first { $0.id == id } }
        return StickerAlbum(located: located, opensCover: true, isPlacedOnDesk: true, place: $place, onExport: nil, hasNote: hasNote) { item, _ in
            if item.id == stickerID { RoundedRectangle(cornerRadius: DS.Radius.small).fill(.primary.opacity(isPlaced ? 0 : isLifted ? 0.12 : 0.05)) } else { PastedSticker(sticker: item, located: pack) }
        } empty: { EmptyView() } note: { EmptyView() } controls: { EmptyView() }
    }

    /// 指の代わりに貼る。シートと、貼る場所のあるページが見えるところまで戻してから始める。
    private func stick() {
        withAnimation(DS.Motion.quick) { isTouched = true }
        let isAway = scrolled > 1 || place != slot
        place = slot
        withAnimation(DS.Motion.panel) { scroll.scrollTo(edge: .top) }
        Task {
            if isAway { try? await Task.sleep(for: .milliseconds(450)) }
            autoplay += 1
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
                order.insert(stickerID, at: min(order.count, index))
            }
        case .turning(let index): place = index
        // 手帳の外で離したときは、最後に空けた場所のページへ戻る。
        case .dropped: place = slot
        case .placed:
            withAnimation(DS.Motion.panel) { isPlaced = true }
            onEnd(order)
        case .finished: onEnd(order)
        }
    }
}
