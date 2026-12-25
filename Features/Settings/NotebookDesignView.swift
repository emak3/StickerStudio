import SwiftUI

/// 手帳のデザイン。上の手帳にすぐ反映され、めくって確かめられる。
struct NotebookDesignView: View {
    @Bindable private var preferences = Preferences.shared
    @State private var index = 0
    @State private var samples = StickerCollection.today().compactMap { StickerCollection.find($0) }.flatMap(\.stickers).prefix(6)

    var body: some View {
        VStack(spacing: 0) {
            preview.frame(height: 250)
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.l) {
                    colors("紙", PaperColor.allCases, $preferences.paper, \.name) { PaperSwatch(color: $0) }
                    colors("罫線", PageRuling.allCases, $preferences.ruling, \.name) { ruling in Paper.leaf.overlay { PageLines(ruling: ruling) } }
                    colors("リング", RingMetal.allCases, $preferences.ring, \.name) { LinearGradient(colors: $0.colors, startPoint: .top, endPoint: .bottom) }
                    fonts
                }
                .padding(DS.Space.margin)
            }
            .background(DS.Palette.background)
        }
        .background { DS.Palette.quiet.ignoresSafeArea() }
        .navigationTitle("手帳のデザイン").navigationBarTitleDisplayMode(.inline)
        .feedback(.selection, trigger: [preferences.paper.rawValue, preferences.ruling.rawValue, preferences.ring.rawValue, preferences.lettering.rawValue])
    }

    private var preview: some View {
        GeometryReader { proxy in
            let side = DS.Space.margin + PageTab.tip, frame = BinderFrame(axis: proxy.size.width / 2, top: 16, half: CGSize(width: proxy.size.width / 2 - side, height: proxy.size.height - 36))
            RingBinder(frame: frame, isSpread: true, count: samples.count, tone: .craft, opensCover: false, spare: 1, tabTop: 12, index: $index) { number in
                let isLeft = number.isMultiple(of: 2)
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    if samples.indices.contains(number) {
                        Text(samples[number].name).font(.notebook(.headline)).lineLimit(1).minimumScaleFactor(0.6)
                        TemplateImage(template: samples[number]).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .padding(isLeft ? .trailing : .leading, BinderFrame.binding).padding(isLeft ? .leading : .trailing, DS.Space.m).padding(.vertical, DS.Space.m)
                .frame(width: frame.leaf.width, height: frame.leaf.height)
                .background { PageFace(rings: frame.rings, isLeft: isLeft) }
            } cover: { EmptyView() }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func colors<Item: Identifiable & Equatable, Swatch: View>(_ title: String, _ items: [Item], _ selection: Binding<Item>, _ name: KeyPath<Item, String>, @ViewBuilder swatch: @escaping (Item) -> Swatch) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(selection.wrappedValue[keyPath: name]).font(.subheadline).foregroundStyle(DS.Palette.captionOnTone).accessibilityHidden(true)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 52, maximum: 60), spacing: DS.Space.s)], alignment: .leading, spacing: DS.Space.s) {
                ForEach(items) { item in
                    let isSelected = item == selection.wrappedValue
                    Button { selection.wrappedValue = item } label: {
                        swatch(item).frame(width: 40, height: 40).clipShape(.circle)
                            .overlay { Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 0.5) }
                            .padding(5).overlay { Circle().strokeBorder(DS.Palette.active, lineWidth: 3).opacity(isSelected ? 1 : 0) }
                            .contentShape(.circle)
                    }
                    .buttonStyle(TileButtonStyle()).accessibilityLabel("\(title)、\(item[keyPath: name])").accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    /// 書体は、その書体で書いた名前から選ぶ。
    private var fonts: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("手帳の文字").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(NotebookFont.allCases) { item in
                let isSelected = item == preferences.lettering
                Button { preferences.lettering = item } label: {
                    HStack {
                        Text(item.name).font(item.font(20, .title3))
                        Spacer()
                        Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(DS.Palette.active).opacity(isSelected ? 1 : 0)
                    }
                    .frame(minHeight: 48).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

private struct PaperSwatch: View {
    let color: PaperColor
    @Environment(\.colorScheme) private var colorScheme
    var body: some View { let shade = colorScheme == .dark ? color.dark : color.light; Color(red: shade.0, green: shade.1, blue: shade.2) }
}
