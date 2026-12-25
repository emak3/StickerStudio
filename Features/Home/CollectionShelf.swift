import SwiftUI

/// 今日のおすすめ。横に送って選ぶ。押すと、その場から画面全体に広がる。
struct CollectionShelf: View {
    let collections: [StickerCollection]
    let zoom: Namespace.ID
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0

    var body: some View {
        // 次のカードが大きく見える幅にして、横に続くことを伝える。
        let isLow = verticalSizeClass == .compact, side = max(1, isLow ? (typeSize.isAccessibilitySize ? 400 : 220) : typeSize.isAccessibilitySize ? width - DS.Space.margin * 2 - DS.Space.l : min(320, width * 0.64))
        VStack(alignment: .leading, spacing: 0) {
        PageHeading("今日のおすすめ").padding(.horizontal, DS.Space.margin)
        SideRow(spacing: DS.Space.m) {
            ForEach(collections) { collection in
                NavigationLink(value: HomeRoute.collection(collection.id)) {
                    CollectionArt(collection: collection, main: collection.stickers[0], isLanding: true)
                        .frame(width: side, height: isLow ? 220 : side * 1.33)
                        .clipShape(.rect(cornerRadius: DS.Radius.card))
                        .contentShape(.rect)
                }
                .buttonStyle(TileButtonStyle())
                .accessibilityLabel("\(collection.title)、\(collection.subtitle)")
                .matchedTransitionSource(id: HomeRoute.collection(collection.id), in: zoom) { $0.clipShape(.rect(cornerRadius: DS.Radius.card)) }
                // 影は、拡大のための切り抜きの外に置く。中に置くと欠ける。
                .background { RoundedRectangle(cornerRadius: DS.Radius.card).fill(collection.tint).shadow(DS.Shadow.card) }
                .id(collection.id)
            }
        }
        .scrollTargetBehavior(.viewAligned)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// カードの絵と題名。広げた画面の上部でも、同じ見え方にする。
struct CollectionArt: View {
    let collection: StickerCollection
    let main: StickerTemplate
    var isLanding = false
    var isPlaying = false
    @State private var isOnScreen = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isPageVisible) private var isPageVisible
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        let collage = StickerCollage(collection: collection, main: main, isLanding: isLanding, isPlaying: isPlaying)
        Group {
            if verticalSizeClass == .compact, isLanding, typeSize.isAccessibilitySize {
                // 低いカードで文字が大きいときは、絵を縮めずに済むよう横に並べる。
                HStack(alignment: .bottom, spacing: 0) { caption.frame(maxWidth: .infinity); collage.frame(maxWidth: .infinity) }.background { shade }
            } else if typeSize.isAccessibilitySize {
                // 文字が大きいと題名が絵を覆うので、絵を縮めて下に並べる。全体の高さは変えない。
                VStack(spacing: 0) { collage; caption.padding(.top, DS.Space.m).fixedSize(horizontal: false, vertical: true) }.background { shade }
            } else {
                // 絵の上でも題名が読めるよう、カードの色に溶け込ませる。
                collage.overlay(alignment: .bottom) { caption.padding(.top, verticalSizeClass == .compact ? DS.Space.s : 40).background { shade.ignoresSafeArea(edges: isLanding ? [] : [.horizontal, .bottom]) } }
            }
        }
        // 色の流れは、絵と題名の後ろを1枚で通し、境目を見せない。
        .background { FlowingTone(color: collection.tint, isMoving: isOnScreen && isPageVisible && !reduceMotion && Preferences.shared.playsStickers).ignoresSafeArea(edges: isLanding ? [] : .all) }
        .onScrollVisibilityChange(threshold: 0.2) { isOnScreen = $0 }
        .foregroundStyle(collection.ink)
    }

    private var shade: some View {
        LinearGradient(stops: [.init(color: collection.tint.opacity(0), location: 0), .init(color: collection.tint, location: 0.5)], startPoint: .top, endPoint: .bottom)
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(collection.title).font(isLanding ? .headline : .title2.bold()).minimumScaleFactor(0.8).lineLimit(2).accessibilityAddTraits(.isHeader)
            Text(collection.subtitle).font(isLanding ? .footnote : .subheadline).opacity(0.85)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, isLanding ? 16 : DS.Space.margin).padding(.bottom, 16)
    }
}

extension StickerCollection {
    var tint: Color { Color(cgColor: color.cgColor) }
    var ink: Color { stickers.isEmpty ? .white : StickerTemplate(id: "", name: "", category: .minimal, art: .flower, backdrop: color).ink }
}
