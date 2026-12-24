import SwiftUI
import UIKit

/// キーボードのすぐ上に出す入力欄。画像を隠さない。
struct TextEntryBar: View {
    let model: StickerEditorModel
    @State private var entry = TextStyle(text: "")
    @State private var cancels = false
    @State private var isFocused = true
    /// 押した言葉。入力欄の中身を置き換える。
    @State private var picked: String?
    /// 何も書いていない状態から始めたか。書いてある文字を直すときは、提案を出さない。
    @State private var suggests = false
    /// 何も入力していないときに、画像の上に見せておく文字。
    private static let placeholder = TextStyle().text

    var body: some View {
        VStack(spacing: DS.Space.s) {
            if suggests, !model.suggestedWords.isEmpty { words.transition(.opacity) }
            bar
        }
        .animation(DS.Motion.quick, value: model.suggestedWords)
        .task(id: suggests) { if suggests { await model.suggestWords() } }
    }

    /// 絵に合う言葉。押すと、そのまま入る。
    private var words: some View {
        ScrollView(.horizontal) {
            HStack(spacing: DS.Space.s) {
                ForEach(model.suggestedWords, id: \.self) { word in
                    Button { picked = word } label: { Text(word).font(.subheadline.weight(.medium)).padding(.horizontal, DS.Space.l).frame(minHeight: DS.Size.touch).pressable(.capsule).contentShape(.capsule) }
                        .buttonStyle(.plain)
                }
            }
        }
        .contentMargins(.horizontal, DS.Grid.wideGap, for: .scrollContent).scrollIndicators(.hidden).scrollClipDisabled()
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain).accessibilityLabel("提案された言葉")
    }

    private var bar: some View {
        HStack(alignment: .bottom, spacing: DS.Space.s) {
            Button { cancels = true; isFocused = false } label: { OpticalLabel("キャンセル", symbol: "xmark") }.buttonStyle(.glass).tint(.primary)
            TextEntryField(initial: initial, replacement: $picked, isFocused: $isFocused) { text, pictures in (entry.text, entry.pictures) = (text, pictures) }
                .background(alignment: .topLeading) { if entry.text.isEmpty { Text("文字を入力").font(.title3.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true) } }
                .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.s).frame(minHeight: 48).glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
            Button { isFocused = false } label: { OpticalLabel("完了", symbol: "checkmark") }.buttonStyle(.glassProminent)
        }
        .labelStyle(.iconOnly).buttonBorderShape(.circle).controlSize(.large)
        .padding(.horizontal, DS.Grid.wideGap).padding(.bottom, DS.Space.s).dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .onAppear { (entry, suggests) = (initial, initial.text.isEmpty) }
        .onChange(of: entry) { _, new in model.changeText { ($0.text, $0.pictures) = (new.text.isEmpty ? Self.placeholder : new.text, new.pictures) } }
        .onChange(of: isFocused) { _, focused in if !focused { model.finishText(cancels: cancels, isEmpty: entry.text.trimmed.isEmpty) } }
        .onChange(of: model.selectedLayerID) { isFocused = false }
    }

    private var initial: TextStyle {
        guard let text = model.selectedLayer?.text, text.text != Self.placeholder else { return TextStyle(text: "") }
        return TextStyle(text: text.text, pictures: text.pictures)
    }
}

struct TextPanel: View {
    enum Page: String, CaseIterable, Identifiable {
        case style = "飾り", font = "書体", size = "大きさ", color = "色", outline = "縁取り", shadow = "影", shape = "変形"
        var id: Self { self }
    }

    @Bindable var model: StickerEditorModel
    @State private var picksFont = false

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            if let layer = model.selectedLayer, let text = layer.text {
                Picker("文字の設定", selection: $model.textPage) { ForEach(Page.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                controls(layer, text)
            } else { PanelButton(title: "文字を追加", symbol: "plus") { model.startText() } }
        }
        .sheet(isPresented: $picksFont) { FontPicker(onPick: pick).ignoresSafeArea() }
    }

    private func value<T>(_ path: WritableKeyPath<TextStyle, T>) -> Binding<T> {
        Binding(get: { (model.selectedLayer?.text ?? TextStyle())[keyPath: path] }, set: { new in model.changeText { $0[keyPath: path] = new } })
    }

    @ViewBuilder private func controls(_ layer: StickerLayer, _ text: TextStyle) -> some View {
        switch model.textPage {
        case .style: TextPresetGrid(layer: layer) { model.apply($0) }
        case .font:
            fonts(text)
            HStack(spacing: DS.Space.s) {
                Toggle(isOn: value(\.isBold)) { OpticalLabel("太字", symbol: "bold") }
                Toggle(isOn: value(\.isItalic)) { OpticalLabel("斜体", symbol: "italic") }
                Spacer()
                Picker("文字揃え", selection: value(\.alignment)) {
                    Label("左揃え", systemImage: "text.alignleft").tag(TextStyle.Alignment.leading)
                    Label("中央揃え", systemImage: "text.aligncenter").tag(TextStyle.Alignment.center)
                    Label("右揃え", systemImage: "text.alignright").tag(TextStyle.Alignment.trailing)
                }
                .pickerStyle(.segmented).frame(maxWidth: 150)
            }
            .labelStyle(.iconOnly).toggleStyle(.chip)
            if model.document.isAnimated {
                Toggle("このコマだけに表示", isOn: Binding(get: { layer.frameID != nil }, set: { model.layerBinding(\.frameID, nil).wrappedValue = $0 ? model.currentFrame.id : nil })).font(.subheadline)
            }
        case .size:
            ParameterDeck(parameters: [
                .init(title: "大きさ", value: value(\.size), range: 0.02...1, unit: .percent),
                .init(title: "字間", value: value(\.letterSpacing), range: -0.2...1, neutral: 0),
                .init(title: "行間", value: value(\.lineSpacing), range: -0.4...1, neutral: 0),
            ], onCommit: model.commit)
        case .color:
            ColorRow(title: "文字の色", color: value(\.color))
            OptionalColorRow(title: "下に向かって色を変える", initial: RGBAColor(red: 1, green: 0.42, blue: 0.67), color: value(\.endColor))
            OptionalColorRow(title: "文字の背景", initial: .white, color: value(\.background))
            if text.background != nil { ChipRow { ForEach(TextStyle.Plate.allCases) { Toggle($0.displayName, isOn: value(\.plate).matches($0)) } } }
        case .outline:
            EdgePartSettings(model: model, part: .outline)
            OptionalColorRow(title: "内側の縁取り", initial: .black, color: value(\.rim))
            if text.rim != nil { ParameterDeck(parameters: [.init(title: "内側の太さ", value: value(\.rimWidth), range: 0...0.3, unit: .percent)], onCommit: model.commit) }
        case .shadow: EdgePartSettings(model: model, part: .shadow)
        case .shape:
            ParameterDeck(parameters: [
                .init(title: "円に沿わせる", value: value(\.curve), range: -1...1, neutral: 0),
                .init(title: "立体の厚み", value: value(\.depth), range: 0...0.4, neutral: 0),
            ], onCommit: model.commit)
            if text.depth > 0 { ColorRow(title: "立体の色", color: value(\.depthColor)) }
            if text.curve == 0 {
                ChipRow { ForEach(TextStyle.Warp.allCases) { Toggle($0.displayName, isOn: value(\.warp).matches($0)) } }
                if text.warp != .none { ParameterDeck(parameters: [.init(title: "変形の強さ", value: value(\.warpAmount), range: -1...1, neutral: 0)], onCommit: model.commit) }
            }
        }
    }

    /// 飾りのある書体は、太字にすると形がつぶれるので、選んだときは太字にしない。
    private func pick(_ name: String) {
        model.changeText { text in
            if TextRenderer.isBundled(name) != TextRenderer.isBundled(text.fontName) { text.isBold = !TextRenderer.isBundled(name) }
            text.fontName = name
        }
        model.commit()
    }

    /// 名前ではなく、その書体で書いた見本から選ぶ。
    private func fonts(_ layer: TextStyle) -> some View {
        ScrollView(.horizontal) {
            LazyHGrid(rows: [GridItem(.fixed(72), spacing: DS.Space.s), GridItem(.fixed(72))], spacing: DS.Space.s) {
                ForEach(TextRenderer.fonts) { font in
                    let isSelected = layer.fontName == font.name
                    Button { pick(font.name) } label: {
                        VStack(spacing: 2) {
                            Text("あA").font(Font(sample(font.name))).frame(height: 36)
                            Text(font.displayName).font(.caption2).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, DS.Space.s).padding(.vertical, DS.Space.s).frame(width: 100, height: 72).tile(isSelected: isSelected)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(font.displayName).accessibilityAddTraits(isSelected ? .isSelected : [])
                }
                Button { picksFont = true } label: {
                    Label("その他", systemImage: "ellipsis").font(.subheadline).lineLimit(1).minimumScaleFactor(0.7).frame(width: 100, height: 72).tile()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("その他のフォント")
            }
        }
        .frame(height: 72 * 2 + DS.Space.s).scrollIndicators(.hidden).scrollClipDisabled()
    }

    private func sample(_ name: String) -> UIFont {
        TextRenderer.font(TextStyle(fontName: name, isBold: !TextRenderer.isBundled(name)), size: 26)
    }
}

/// 書体、色、縁取り、立体の組み合わせを、まとめて付ける。手描きでは、書いた線で見本を作る。
struct TextPresetGrid: View {
    let layer: StickerLayer
    let onPick: (TextPreset) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHGrid(rows: [GridItem(.fixed(68), spacing: DS.Space.s), GridItem(.fixed(68))], spacing: DS.Space.s) {
                ForEach(TextPreset.all) { preset in
                    let isSelected = preset.matches(layer)
                    Button { onPick(preset) } label: {
                        Group { if let strokes = layer.strokes { DrawingPresetSample(preset: preset, strokes: strokes) } else { TextPresetSample(preset: preset) } }
                            .frame(width: 100, height: 68).tile(isSelected: isSelected)
                    }
                    .buttonStyle(.plain).accessibilityLabel(preset.name).accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .frame(height: 68 * 2 + DS.Space.s).scrollIndicators(.hidden).scrollClipDisabled()
    }
}

private struct DrawingPresetSample: View {
    let preset: TextPreset
    let strokes: [DrawingStroke]
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Color.clear
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
        }
        .task(id: strokes) {
            let new = await Task.detached { [preset, strokes] in try? preset.sample(of: StickerLayer(content: .drawing(strokes))) }.value
            if !Task.isCancelled { image = new }
        }
    }
}

/// 実際の描画と同じ処理で作る、文字のスタイルの見本。
private struct TextPresetSample: View {
    let preset: TextPreset
    @State private var image: CGImage?
    private static var cache: [String: CGImage] = [:]

    var body: some View {
        ZStack {
            Color.clear
            if let image = image ?? Self.cache[preset.id] { Image(decorative: image, scale: 1).resizable().scaledToFit() }
        }
        .task(id: preset.id) {
            guard Self.cache[preset.id] == nil else { return }
            image = await Task.detached { [preset] in try? preset.sample() }.value
            Self.cache[preset.id] = image
        }
    }
}

/// 端末に入っているすべてのフォントから選ぶ、システム標準の画面。
private struct FontPicker: UIViewControllerRepresentable {
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIFontPickerViewController {
        let configuration = UIFontPickerViewController.Configuration()
        configuration.includeFaces = true
        let controller = UIFontPickerViewController(configuration: configuration)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UIFontPickerViewController, context: Context) {
        context.coordinator.onPick = { onPick($0); dismiss() }
        context.coordinator.onCancel = { dismiss() }
    }

    @MainActor final class Coordinator: NSObject, UIFontPickerViewControllerDelegate {
        var onPick: (String) -> Void = { _ in }
        var onCancel: () -> Void = {}
        func fontPickerViewControllerDidPickFont(_ controller: UIFontPickerViewController) {
            if let descriptor = controller.selectedFontDescriptor { onPick(UIFont(descriptor: descriptor, size: 12).fontName) }
        }
        func fontPickerViewControllerDidCancel(_ controller: UIFontPickerViewController) { onCancel() }
    }
}
