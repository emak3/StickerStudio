import SwiftUI

/// 絵をいっぱいに見せるカード。押すと、その場から画面全体に広がる。
struct CollectionCard: View {
    let collection: StickerCollection
    let zoom: Namespace.ID
    @Environment(FaceStore.self) private var faces
    @Environment(CreationFlow.self) private var creation
    @Environment(TemplateHistory.self) private var history
    @Environment(LibraryStore.self) private var library
    @State private var isPressed = false

    /// 縦の長さは幅に対する割合で決め、横向きでは画面に収まる高さにする。
    nonisolated static func height(_ width: CGFloat) -> CGFloat { width > 600 ? 470 : width * 1.2 }

    var body: some View {
        let main = collection.stickers[0]
        NavigationLink(value: HomeRoute.collection(collection.id)) {
            VStack(spacing: 0) {
                CardLayout { CollectionArt(collection: collection, main: main, isLanding: true) }
                HStack(spacing: DS.Space.m) {
                    TemplateImage(template: main).padding(3).frame(width: 48, height: 48).background(main.backdropColor, in: .rect(cornerRadius: DS.Radius.small + 2))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(main.texts.first ?? main.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text("\(collection.stickers.count)種類").font(.footnote).opacity(0.8)
                    }
                    Spacer(minLength: 0)
                    make(main).hidden().accessibilityHidden(true) // 場所だけを空ける。押せるものは、入れ子にせず上に重ねる。
                }
                .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.m)
                .background(.black.opacity(0.14))
            }
            .foregroundStyle(collection.ink)
            .background(collection.tint)
            .clipShape(.rect(cornerRadius: DS.Radius.large))
            .contentShape(.rect(cornerRadius: DS.Radius.large))
        }
        .buttonStyle(PressReporter(isPressed: $isPressed))
        .accessibilityLabel("\(collection.title)、\(collection.subtitle)")
        .overlay(alignment: .bottomTrailing) { make(main).foregroundStyle(collection.ink).padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.m + 2) }
        .scaleEffect(isPressed ? 0.96 : 1).animation(DS.Motion.panel, value: isPressed)
        .matchedTransitionSource(id: HomeRoute.collection(collection.id), in: zoom) { $0.clipShape(.rect(cornerRadius: DS.Radius.large)) }
        .shadow(DS.Shadow.card)
        .padding(.horizontal, DS.Space.margin)
    }

    private func make(_ main: StickerTemplate) -> some View {
        Button(!collection.isPosed ? "作成" : faces.isAdding ? "切り抜いています" : faces.selected == nil ? "写真を選ぶ" : "作成") {
            if !collection.isPosed { creation.make(main, history: history, library: library) } else if faces.selected == nil { creation.pickFace(.photos) } else { history.use(main.id); creation.make(main, look: faces.look) }
        }
        .buttonStyle(CapsuleButtonStyle(ink: collection.ink))
        .disabled(collection.isPosed && faces.isAdding)
    }
}

/// 押している間だけを伝える。上に重ねたボタンも、カードと一緒に縮める。
private struct PressReporter: ButtonStyle {
    @Binding var isPressed: Bool
    func makeBody(configuration: Configuration) -> some View { configuration.label.onChange(of: configuration.isPressed) { isPressed = configuration.isPressed } }
}

/// カードの絵と題名。広げた画面の上部でも、同じ見え方にする。
struct CollectionArt: View {
    let collection: StickerCollection
    let main: StickerTemplate
    var isLanding = false
    var isPlaying = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let collage = StickerCollage(collection: collection, main: main, isLanding: isLanding, isPlaying: isPlaying)
        Group {
            if typeSize.isAccessibilitySize {
                // 文字が大きいと題名が絵を覆うので、絵を縮めて下に並べる。全体の高さは変えない。
                VStack(spacing: 0) { collage.clipped(); caption.padding(.top, DS.Space.m).fixedSize(horizontal: false, vertical: true) }.background(collection.tint)
            } else {
                // 絵の上でも題名が読めるよう、カードの色に溶け込ませる。
                collage.overlay(alignment: .bottom) { caption.padding(.top, 40).background { LinearGradient(stops: [.init(color: collection.tint.opacity(0), location: 0), .init(color: collection.tint, location: 0.5)], startPoint: .top, endPoint: .bottom) } }
            }
        }
        .foregroundStyle(collection.ink)
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            Text(collection.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
            Text(collection.subtitle).font(.subheadline).opacity(0.85)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DS.Space.l).padding(.bottom, DS.Space.l)
    }
}

extension StickerCollection {
    var tint: Color { Color(cgColor: color.cgColor) }
    var ink: Color { stickers.isEmpty ? .white : StickerTemplate(id: "", name: "", category: .minimal, art: .flower, backdrop: color).ink }
}

/// 使える幅いっぱいに広げ、高さを幅から決める。前の幅を覚えないので、画面の向きを変えても大きさが残らない。
private struct CardLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.map { $0.isFinite ? $0 : 360 } ?? 360
        return CGSize(width: width, height: CollectionCard.height(width))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews { view.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
    }
}

/// カードの右下に置く、小さな操作。
struct CapsuleButtonStyle: ButtonStyle {
    var ink: Color = DS.Palette.active

    func makeBody(configuration: Configuration) -> some View { CapsuleLabel(ink: ink) { configuration.label }.opacity(configuration.isPressed ? 0.5 : 1) }
}

struct CapsuleLabel<Label: View>: View {
    var ink: Color = DS.Palette.active
    @ViewBuilder var label: Label

    var body: some View {
        label.font(.subheadline.bold()).lineLimit(1).foregroundStyle(ink).padding(.horizontal, DS.Space.l).frame(minHeight: 32)
            .background(ink == DS.Palette.active ? Color(uiColor: .tertiarySystemFill) : ink.opacity(0.2), in: .capsule)
            .frame(minHeight: DS.Size.touch).contentShape(.rect)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// 白い面に、題名と行を並べるカード。
struct ListCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text(title).headline(.section)
            content
        }
        .padding(DS.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { RoundedRectangle(cornerRadius: DS.Radius.large).fill(DS.Palette.card).shadow(DS.Shadow.card) }
        .padding(.horizontal, DS.Space.margin)
    }
}
