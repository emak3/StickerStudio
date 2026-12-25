import SwiftUI

/// 別のページへ動かすときの、移動先。
struct AlbumNeighbors {
    /// 前のページの最後に入れるときの、直前に入れる相手。最初のページではnil。
    var previous: String?
    /// 次のページの最初に入れる。最後のページではnil。相手がnilなら末尾。
    var next: (() -> String?)?
}

/// パックを、リングで綴じたシール手帳として見せる。横へめくり、縦にはスクロールしない。
/// 横向きでは手帳を画面いっぱいに開き、書き出しのボタンを出さない。
struct StickerAlbum<Cell: View, Empty: View, Note: View, Controls: View>: View {
    let located: LocatedPack
    /// 閉じた表紙が開くところから見せる。
    var opensCover = false
    /// 机の上に置く。机、上のボタン、書き出しのボタンは、置く側の画面が出す。
    var isPlacedOnDesk = false
    /// 開いているところを、外から決める。
    var place: Binding<Int>?
    /// 名前を押したとき。nilなら押せない。
    var onEditTitle: (() -> Void)?
    /// 並べ替えたとき。nilなら並べ替えられない。
    var onMove: (([String], String?) -> Void)?
    /// nilなら書き出しのボタンを出さない。
    let onExport: ((ExportPlatform) -> Void)?
    /// 最後のページに書くことがあるか。
    let hasNote: Bool
    @ViewBuilder let cell: (Sticker, AlbumNeighbors) -> Cell
    @ViewBuilder let empty: Empty
    @ViewBuilder let note: Note
    /// 横向きのiPhoneで、上のバーの代わりに右上へ置くボタン。
    @ViewBuilder let controls: Controls
    /// 見えているページの、最初のスタンプの番号。向きが変わってページ割りが変わっても、同じところを開いておく。
    @State private var anchor = 0
    @ScaledMetric(relativeTo: .title2) private var heading: CGFloat = 76
    @Environment(LibraryStore.self) private var library
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dismiss) private var dismiss

    /// 横向きのiPhone。上のバーを隠し、その高さまで手帳に使う。
    private var isLow: Bool { verticalSizeClass == .compact }

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets, size = CGSize(width: proxy.size.width + insets.leading + insets.trailing, height: proxy.size.height + insets.top + insets.bottom)
            let layout = layout(size, insets), pages = layout.pages(count: located.pack.stickers.count, hasNote: hasNote), index = Binding { layout.page(of: place?.wrappedValue ?? anchor, in: pages) } set: { open(pages[min($0, pages.count - 1)].lowerBound) }
            // 選択中に下のバーが出たら、ページ割りはそのままで手帳ごと小さくする。
            let isCovered = layout.isSpread && insets.bottom > AlbumLayout.homeInset + 10, scale = isCovered ? min(1, (size.height - insets.bottom - 6) / layout.frame.right.maxY) : 1
            RingBinder(frame: layout.frame, isSpread: layout.isSpread, count: pages.count, tone: .pack(located.thumbnailURL), opensCover: opensCover, tabTop: tabTop, index: index) { page($0, layout, pages) } cover: { PackCover(located: located, labelStyle: .title2) }
            .id(layout.isSpread)
            .scaleEffect(scale, anchor: .top).animation(DS.Motion.quick, value: scale)
            .overlay(alignment: .top) { if isLow, !isPlacedOnDesk { corners(insets) } }
            .overlay(alignment: .bottom) { if !layout.isSpread, let onExport { ExportBar(located: located, onExport: onExport).padding(.bottom, AlbumLayout.homeInset) } }
            .frame(width: size.width, height: size.height).offset(x: -insets.leading, y: -insets.top)
            .feedback(.impact(flexibility: .soft, intensity: 0.7), trigger: index.wrappedValue)
        }
        // 机。手帳の色を引き立てるよう、表紙より淡くする。
        .background { if !isPlacedOnDesk { Desk(tone: .pack(located.thumbnailURL)).ignoresSafeArea() } }
        .toolbarVisibility(isLow ? .hidden : .automatic, for: .navigationBar)
        .persistentSystemOverlays(isLow ? .hidden : .automatic)
        // 保存したばかりのスタンプがあるページを開く。
        .onChange(of: library.focusedSticker?.sticker, initial: true) {
            guard !isPlacedOnDesk, let focus = library.focusedSticker, focus.pack == located.id, let place = located.pack.stickers.firstIndex(where: { $0.id == focus.sticker }) else { return }
            open(place)
            library.focusedSticker = nil
        }
    }

    private func open(_ index: Int) { if let place { place.wrappedValue = index } else { anchor = index } }

    /// 横向きのiPhoneでは、右上のボタンの下から付箋を並べる。
    private var tabTop: CGFloat { isLow ? 112 : 16 }

    // MARK: 配置

    private func layout(_ size: CGSize, _ insets: EdgeInsets) -> AlbumLayout {
        .fitting(size, insets: insets, home: AlbumLayout.homeInset, isLow: isLow, heading: heading, count: located.pack.stickers.count, hasNote: hasNote)
    }

    /// 画面の端から、角のボタンまで。
    private func corner(_ inset: CGFloat) -> CGFloat { AlbumLayout.corner(inset) }

    private func corners(_ insets: EdgeInsets) -> some View {
        HStack(alignment: .top) {
            Button("戻る", systemImage: "chevron.backward") { dismiss() }
            Spacer()
            VStack(spacing: DS.Space.s) { controls }.frame(width: 44)
        }
        .font(.title3).labelStyle(CornerLabel()).buttonStyle(.glass).buttonBorderShape(.circle).tint(.primary)
        .padding(.leading, corner(insets.leading)).padding(.trailing, corner(insets.trailing)).padding(.top, 16)
    }

    // MARK: ページ

    private func page(_ index: Int, _ layout: AlbumLayout, _ pages: [Range<Int>]) -> some View {
        let isLeft = layout.isSpread && index.isMultiple(of: 2), stickers = located.pack.stickers, range = pages.indices.contains(index) ? pages[index] : 0..<0
        return VStack(alignment: .leading, spacing: 0) {
            if index == 0 { title.frame(height: min(heading, 128), alignment: .top) }
            if stickers.isEmpty, index == 0 { ScrollView { empty.frame(maxWidth: .infinity) }.scrollBounceBehavior(.basedOnSize) } else if range.upperBound <= stickers.count {
                grid(range, layout)
            } else if hasNote, range.lowerBound == stickers.count {
                ScrollView { note.frame(maxWidth: .infinity, alignment: .leading) }.scrollBounceBehavior(.basedOnSize)
            }
            Spacer(minLength: 0)
        }
        .padding(isLeft ? .trailing : .leading, BinderFrame.binding).padding(isLeft ? .leading : .trailing, AlbumLayout.outer).padding(.vertical, AlbumLayout.edge)
        .frame(width: layout.frame.leaf.width, height: layout.frame.leaf.height, alignment: .topLeading)
        .background { PageFace(rings: layout.frame.rings, isLeft: isLeft) }
    }

    private var title: some View {
        let pack = located.pack
        let text = VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                Text(pack.title).font(.notebook(.title2)).lineLimit(1).minimumScaleFactor(0.6)
                if onEditTitle != nil { Image(systemName: "pencil").font(.subheadline.weight(.semibold)).foregroundStyle(DS.Palette.captionOnTone).accessibilityHidden(true) }
            }
            HStack { Text(pack.author).lineLimit(1); Spacer(minLength: DS.Space.s); Text(located.metaDescription).monospacedDigit() }.font(.subheadline).foregroundStyle(DS.Palette.captionOnTone)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        return Group {
            if let onEditTitle { Button(action: onEditTitle) { text }.buttonStyle(.plain).accessibilityHint("名前とアイコンを編集") } else { text.accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader) }
        }
    }

    private func grid(_ range: Range<Int>, _ layout: AlbumLayout) -> some View {
        let stickers = located.pack.stickers, after = range.upperBound < stickers.count ? stickers[range.upperBound].id : nil
        let neighbors = AlbumNeighbors(previous: range.lowerBound > 0 ? stickers[range.lowerBound - 1].id : nil, next: after == nil ? nil : { range.upperBound + 1 < stickers.count ? stickers[range.upperBound + 1].id : nil })
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(layout.cell), spacing: AlbumLayout.gap), count: layout.columns), spacing: range.lowerBound == 0 ? layout.firstRowGap : layout.rowGap) {
            ReorderableForEach(items: Array(stickers[range])) { cell($0, neighbors).frame(width: layout.cell, height: layout.cell) }
        }
        // ページの最後に落としたときは、次のページの前に入れる。
        .reorders(Sticker.self, isEnabled: onMove != nil) { onMove?($0, $1 ?? after) }
        .animation(DS.Motion.panel, value: stickers.map(\.id))
    }
}

extension AlbumLayout {
    @MainActor static var homeInset: CGFloat { UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.keyWindow?.safeAreaInsets.bottom }.first ?? 0 }
    fileprivate static func corner(_ inset: CGFloat) -> CGFloat { max(12, inset - 22) }

    /// 画面いっぱいに開いた手帳。パックの画面と、シールを貼る画面で同じものを使う。
    @MainActor static func fitting(_ size: CGSize, insets: EdgeInsets, home: CGFloat, isLow: Bool, heading: CGFloat, count: Int, hasNote: Bool) -> AlbumLayout {
        let isSpread = size.width > size.height, heading = min(heading, 128)
        func make(hasTabs: Bool) -> AlbumLayout {
            let left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat
            if isLow {
                (left, right, top, bottom) = (corner(insets.leading) + 54, corner(insets.trailing) + 54, 10, 12)
            } else {
                (left, right) = (isSpread ? (hasTabs ? PageTab.tip + 6 : 24) : 0, hasTabs ? PageTab.tip + 6 : isSpread ? 24 : 12)
                (top, bottom) = (insets.top + 4, home + (isSpread ? 12 : ExportBar.height + 6))
            }
            // 縦向きでは、見開きの左側が画面の端で切れて見えるように軸を置く。
            let axis = isSpread ? (left + size.width - right) / 2 : BinderFrame.croppedAxis
            return AlbumLayout(frame: BinderFrame(axis: axis, top: top, half: CGSize(width: size.width - right - axis, height: size.height - top - bottom)), isSpread: isSpread, heading: heading)
        }
        let plain = make(hasTabs: false)
        return plain.pages(count: count, hasNote: hasNote).count <= (isSpread ? 2 : 1) ? plain : make(hasTabs: true)
    }
}

/// 角の丸いボタンの中身。記号の形が違っても、同じ大きさの丸にする。
private struct CornerLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label { configuration.title } icon: { configuration.icon.frame(width: 24, height: 30) }.labelStyle(.iconOnly)
    }
}

/// ページに貼ったスタンプ。動くものは、その場で動く。
struct PastedSticker: View {
    let sticker: Sticker
    let located: LocatedPack
    @Environment(\.accessibilityPlayAnimatedImages) private var playsAnimatedImages
    @Environment(\.isPageVisible) private var isPageVisible

    var body: some View {
        if sticker.isAnimated && playsAnimatedImages && Preferences.shared.playsStickers && isPageVisible { StickerImage(sticker: sticker, location: located) } else {
            StickerThumbnail(url: located.stillURL(sticker), maxPixel: 360, isDieCut: true).shadow(color: .black.opacity(0.28), radius: 1.2, y: 0.8)
        }
    }
}
