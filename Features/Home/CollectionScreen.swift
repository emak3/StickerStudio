import SwiftUI

/// カードを広げた画面。選んだスタンプが上の主役になる。入れた言葉は、ポーズでは選んだ1つに、ほかではすべてに反映する。下に引くとカードに戻る。
struct CollectionScreen: View {
    let collection: StickerCollection
    @Environment(CreationFlow.self) private var creation
    @Environment(TemplateHistory.self) private var history
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selection = 0
    @State private var words = ""
    /// ポーズごとに書き換えた言葉。
    @State private var edits: [Int: String] = [:]
    @Environment(FaceStore.self) private var faces
    @State private var position = ScrollPosition(edge: .top)
    @State private var width: CGFloat = 400
    @FocusState private var isTyping: Bool
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// 縦の長さは幅に対する割合で決め、横向きでは画面に収まる高さにする。
    private static func height(_ width: CGFloat) -> CGFloat { width > 600 ? 470 : width * 1.2 }

    private var stickers: [StickerTemplate] {
        collection.stickers.enumerated().map { index, sticker in sticker.saying(String((collection.isPosed ? edits[index] ?? "" : words).trimmed.prefix(20))) }
    }

    var body: some View {
        let stickers = stickers
        Group {
            if isLow {
                // 低い画面では、絵を左に固定し、選ぶものを右に並べる。
                HStack(spacing: 0) {
                    CollectionArt(collection: collection, main: stickers[selection], isPlaying: true).frame(width: width * 0.42)
                        .mask { Rectangle().ignoresSafeArea() } // 端のシールを、右の一覧に重ねない。
                        .ignoresSafeArea(.keyboard)
                    ScrollView { options(stickers).padding(.vertical, DS.Space.m) }
                        .scrollPosition($position)
                        .scrollEdgeEffectHidden(true, for: .bottom)
                        .scrollDismissesKeyboard(.interactively)
                        .safeAreaInset(edge: .bottom) { if !isTyping { actions(stickers[selection]) } }
                }
            } else {
                ScrollView {
                    VStack(spacing: DS.Space.l) {
                        CollectionArt(collection: collection, main: stickers[selection], isPlaying: true)
                            .frame(height: Self.height(width))
                            // 引っ張ったときに隙間が見えないよう、上へ余分に塗る。
                            .background(alignment: .bottom) { collection.tint.padding(.top, -1_000).padding(.horizontal, -100) }
                        options(stickers)
                    }
                    .padding(.bottom, DS.Space.l)
                }
                .scrollPosition($position)
                .ignoresSafeArea(edges: .top)
                .scrollEdgeEffectHidden(true, for: .bottom)
                // 入力欄と主役を、どちらもキーボードの上に出す。高さが決まる前に動かすと、効かない。
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.bottom } action: { old, new in
                    if isTyping, new > old { withAnimation(DS.Motion.panel) { position.scrollTo(y: collection.isPosed ? 130 : 44) } }
                }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom) { if !isTyping { actions(stickers[selection]) } }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: { OpticalLabel("閉じる", symbol: "xmark").labelStyle(.iconOnly).font(.headline).frame(width: DS.Size.touch, height: DS.Size.touch).pressable(.circle) }
                .buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.xxxLarge).padding(.trailing, DS.Space.margin).padding(.top, isLow ? DS.Space.m + (DS.Size.button - DS.Size.touch) / 2 : 0)
        }
        .navigationTitle(collection.title)
        .toolbarVisibility(.hidden, for: .navigationBar)
        .feedback(.selection, trigger: selection)
    }

    /// 顔と、ひとことと、選ぶスタンプ。
    private func options(_ stickers: [StickerTemplate]) -> some View {
        VStack(spacing: DS.Space.l) {
            if collection.isPosed, faces.selected != nil, !isLow { FacePicker() }
            // 低い画面では、同じ行の右端に閉じるボタンが入る。
            field.padding(.leading, DS.Space.margin).padding(.trailing, DS.Space.margin + (isLow ? DS.Size.touch + DS.Space.s : 0))
            if collection.isPosed, faces.selected != nil, isLow { FacePicker() }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: collection.isPosed ? 100 : 150), spacing: DS.Grid.gap)], spacing: DS.Grid.gap) {
                ForEach(Array(stickers.enumerated()), id: \.offset) { index, sticker in tile(sticker, index) }
            }
            .padding(.horizontal, DS.Space.margin)
        }
    }

    private var isLow: Bool { verticalSizeClass == .compact }

    private var field: some View {
        let words = collection.isPosed ? Binding(get: { edits[selection] ?? "" }, set: { edits[selection] = $0 }) : $words
        return HStack(spacing: DS.Space.s) {
            TextField(collection.isPosed ? collection.stickers[selection].name : "ひとこと", text: words).accessibilityLabel("ひとこと").focused($isTyping).submitLabel(.done)
            if !words.wrappedValue.isEmpty { Button("文字を消す", systemImage: "xmark.circle.fill") { words.wrappedValue = "" }.labelStyle(.iconOnly).foregroundStyle(.secondary).buttonStyle(.plain) }
        }
        .padding(.horizontal, DS.Space.l).frame(minHeight: DS.Size.button).pressable()
        .contentShape(.capsule).onTapGesture { isTyping = true }
    }

    private func tile(_ sticker: StickerTemplate, _ index: Int) -> some View {
        Button {
            withAnimation(DS.Motion.panel) { selection = index; position.scrollTo(edge: .top) }
        } label: {
            TemplateSwatch(template: sticker, isSelected: index == selection)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel(sticker.texts.first?.replacing("\n", with: "") ?? sticker.name).accessibilityAddTraits(index == selection ? .isSelected : [])
    }

    private func actions(_ sticker: StickerTemplate) -> some View {
        let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: DS.Space.s)) : AnyLayout(HStackLayout(spacing: DS.Space.s))
        return layout {
            if collection.isPosed {
                PoseCreateButton(title: "作成") { history.use(sticker.id); creation.make(sticker, look: $0) }
            } else {
                Button { creation.make(sticker, history: history, library: library) } label: { Text("作成").frame(maxWidth: .infinity) }.createButton()
                Button {
                    history.use(sticker.id)
                    creation.start(.photos, template: sticker, cutsOut: sticker.cutsOutSubject)
                } label: { Text("写真から作成").frame(maxWidth: .infinity) }.buttonStyle(.glass)
            }
        }
        .font(.headline).lineLimit(1).controlSize(.large).buttonBorderShape(.capsule)
        .padding(.horizontal, DS.Space.margin).padding(.bottom, DS.Space.s)
    }
}

extension CreationFlow {
    /// 見本のとおりのスタンプを、絵も言葉もそのまま作る。
    func make(_ template: StickerTemplate, history: TemplateHistory, library: LibraryStore) {
        do {
            let file = try StudioAsset.art(template.art).file()
            history.use(template.id)
            start(with: [file], template: template, isFinished: true)
        } catch { library.errorMessage = error.localizedDescription }
    }
}
