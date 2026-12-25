import ImagePlayground
import SwiftUI

/// 写真、ファイル、スタンプを選んで、画像の上に重ねる。
private struct LayerSources: ViewModifier {
    let model: StickerEditorModel
    @Binding var imageSource: ImagePickSource?
    @Binding var picksSticker: Bool

    func body(content: Content) -> some View {
        content
            .imagePicker($imageSource) { urls in Task { await model.addImages(urls); ImagePicking.discard(urls); model.openHome() } }
            .sheet(isPresented: $picksSticker) { StickerPicker { url in Task { await model.addImages([url]); model.openHome() } } }
    }
}

/// レイヤーの一覧から足すときのメニュー。選んでいるレイヤーのすぐ手前に入る。
struct AddMenu: View {
    let model: StickerEditorModel
    @State private var imageSource: ImagePickSource?
    @State private var picksSticker = false
    @Environment(\.supportsImagePlayground) private var supportsGenmoji

    var body: some View {
        Menu("追加", systemImage: "plus") {
            Button("文字", systemImage: "textformat") { model.startText() }
            Button("写真", systemImage: "photo") { imageSource = .photos }
            Button("ファイル", systemImage: "folder") { imageSource = .files }
            Button("スタンプ", systemImage: "face.smiling") { picksSticker = true }
            if supportsGenmoji { Button("ジェン文字", systemImage: ImagePickSource.genmoji.symbol) { imageSource = .genmoji } }
            Button("図形と素材", systemImage: "star") { model.select(.elements) }
            Button("手描き", systemImage: "pencil.tip") { model.startDrawing() }
            Button("色調補正", systemImage: "slider.horizontal.3") { model.addAdjustment() }
        }
        .menuStyle(.button).menuOrder(.fixed)
        .modifier(LayerSources(model: model, imageSource: $imageSource, picksSticker: $picksSticker))
    }
}

/// 画像の上に足すものを選ぶ。足したら、その設定に移る。
struct AddPanel: View {
    @Bindable var model: StickerEditorModel
    @Environment(TemplateHistory.self) private var history
    @State private var imageSource: ImagePickSource?
    @State private var picksSticker = false
    @Environment(\.supportsImagePlayground) private var supportsGenmoji

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            if model.drawsShape { PanelButton(title: "囲むのをやめる", symbol: "xmark") { model.drawsShape = false } }
            ActionGrid {
                ActionTile(title: "文字", symbol: "textformat") { model.startText() }
                ActionTile(title: "写真", symbol: "photo") { imageSource = .photos }
                ActionTile(title: "スタンプ", symbol: "face.smiling") { picksSticker = true }
                if supportsGenmoji { ActionTile(title: "ジェン文字", symbol: ImagePickSource.genmoji.symbol) { imageSource = .genmoji } }
                ActionTile(title: "手描き", symbol: "pencil.tip") { model.startDrawing() }
                ActionTile(title: "ファイル", symbol: "folder") { imageSource = .files }
                ActionTile(title: "自由な形", symbol: "lasso") { model.drawsShape = true }
            }
            let recent = history.recentAssets.compactMap(StudioAsset.find)
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    Text("最近使った素材").font(.headline).accessibilityAddTraits(.isHeader)
                    AssetGrid(model: model, assets: recent)
                }
            }
            VStack(alignment: .leading, spacing: DS.Space.m) {
                Text("素材").font(.headline).accessibilityAddTraits(.isHeader)
                ChipRow {
                    ForEach(SampleArt.Group.allCases) { Toggle($0.displayName, isOn: $model.assetGroup.matches($0)) }
                    Toggle("図形", isOn: $model.assetGroup.matches(nil))
                }
                AssetGrid(model: model, assets: model.assetGroup.map { SampleArt.all(in: $0).map(StudioAsset.art) } ?? StudioAsset.shapes)
            }
        }
        .modifier(LayerSources(model: model, imageSource: $imageSource, picksSticker: $picksSticker))
    }
}

/// 押すと画像の上に足される素材。
private struct AssetGrid: View {
    let model: StickerEditorModel
    let assets: [StudioAsset]
    @Environment(TemplateHistory.self) private var history

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 60), spacing: DS.Space.s)], spacing: DS.Space.s) {
            ForEach(assets) { asset in
                Button { history.use(asset: asset.id); Task { await model.add(asset); model.openHome() } } label: { AssetImage(asset: asset).frame(width: 60, height: 60).contentShape(.rect) }
                    .buttonStyle(.plain).accessibilityLabel(asset.displayName)
            }
        }
    }
}

/// 図形の設定。
struct ShapePanel: View {
    enum Page: String, CaseIterable, Identifiable {
        case shape = "形", color = "色", outline = "縁取り", shadow = "影"
        var id: Self { self }
    }

    @Bindable var model: StickerEditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            if let shape = model.selectedLayer?.shape {
                Picker("図形の設定", selection: $model.shapePage) { ForEach(Page.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                switch model.shapePage {
                case .shape: ParameterDeck(parameters: parameters(shape), onCommit: model.commit)
                case .color:
                    OptionalColorRow(title: "塗り", initial: RGBAColor(red: 1, green: 0.83, blue: 0.04), color: value(\.fill))
                    if shape.fill != nil { OptionalColorRow(title: "下に向かって色を変える", initial: RGBAColor(red: 1, green: 0.42, blue: 0.67), color: value(\.endColor)) }
                    ParameterDeck(parameters: [.init(title: "線の太さ", value: value(\.strokeWidth), range: 0...0.08, neutral: 0, unit: .thousandths)], onCommit: model.commit)
                    if shape.strokeWidth > 0 { ColorRow(title: "線の色", color: value(\.strokeColor)) }
                case .outline: EdgePartSettings(model: model, part: .outline)
                case .shadow: EdgePartSettings(model: model, part: .shadow)
                }
            }
        }
    }

    private func value<T>(_ path: WritableKeyPath<ShapeStyle, T>) -> Binding<T> {
        Binding(get: { (model.selectedLayer?.shape ?? ShapeStyle())[keyPath: path] }, set: { new in model.changeShape { $0[keyPath: path] = new } })
    }

    private func parameters(_ shape: ShapeStyle) -> [EditorParameter] {
        var list: [EditorParameter] = [
            .init(title: "横の長さ", value: value(\.width), range: 0.05...1.5, unit: .percent), .init(title: "縦の長さ", value: value(\.height), range: 0.05...1.5, unit: .percent),
        ]
        if shape.kind.hasCorners { list.insert(.init(title: "角の丸み", value: value(\.cornerRadius), range: 0...1), at: 2) }
        if shape.kind.hasPoints {
            list.insert(.init(title: "角の数", value: Binding(get: { Double(value(\.pointCount).wrappedValue) }, set: { value(\.pointCount).wrappedValue = Int($0.rounded()) }), range: 3...24, unit: .points), at: 2)
        }
        return list
    }
}

/// 素材の見本。
struct AssetImage: View {
    let asset: StudioAsset
    @State private var image: CGImage?
    private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 32 * 1_024 * 1_024
        return cache
    }()

    var body: some View {
        ZStack {
            Color.clear
            switch asset {
            case .shape(let kind): Image(systemName: kind.symbolName).font(.system(size: 34)).foregroundStyle(DS.Palette.active)
            case .art: if let image = image ?? Self.cache.object(forKey: asset.id as NSString) { Image(decorative: image, scale: 1).resizable().scaledToFit() }
            }
        }
        .task(id: asset) {
            guard case .art(let art) = asset else { return }
            if let known = Self.cache.object(forKey: asset.id as NSString) { image = known; return }
            guard let new = await Task.detached(operation: { try? art.raster(side: 180).cgImage() }).value else { return }
            Self.cache.setObject(new, forKey: asset.id as NSString, cost: new.bytesPerRow * new.height)
            if !Task.isCancelled { image = new }
        }
        .accessibilityHidden(true)
    }
}

/// ライブラリにあるスタンプから、重ねる1枚を選ぶ。
private struct StickerPicker: View {
    let onPick: (URL) -> Void
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: DS.Space.l) {
                    ForEach(library.packs) { located in
                        Text(located.pack.title).font(.headline)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84))], spacing: DS.Space.s) {
                            ForEach(Array(located.pack.stickers.enumerated()), id: \.element.id) { index, sticker in
                                Button { onPick(located.stillURL(sticker)); dismiss() } label: {
                                    StickerThumbnail(url: located.stillURL(sticker), maxPixel: 240).aspectRatio(1, contentMode: .fit).contentShape(.rect)
                                }
                                .buttonStyle(.plain).accessibilityLabel(sticker.metadata["name"] ?? "スタンプ\(index + 1)")
                            }
                        }
                    }
                }
                .padding(DS.Space.margin)
            }
            .overlay { if library.packs.isEmpty { ContentUnavailableView("スタンプがありません", systemImage: "face.dashed") } }
            .navigationTitle("スタンプを重ねる").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("キャンセル", systemImage: "xmark") { dismiss() } } }
        }
    }
}

struct DrawPanel: View {
    enum Page: String, CaseIterable, Identifiable {
        case line = "線", style = "飾り"
        var id: Self { self }
    }

    @Bindable var model: StickerEditorModel
    @State private var page = Page.line

    var body: some View {
        // 飾りは、書いたものを選んでいるときだけ付けられる。
        let layer = model.selectedLayer.flatMap { $0.strokes?.contains { !$0.isEraser } == true ? $0 : nil }
        VStack(alignment: .leading, spacing: DS.Space.s) {
            Picker("手描きの設定", selection: $page) { ForEach(Page.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).disabled(layer == nil)
            if page == .style, let layer { styles(layer) } else { lines }
        }
    }

    @ViewBuilder private func styles(_ layer: StickerLayer) -> some View {
        TextPresetGrid(layer: layer) { model.apply($0) }
        AdaptiveRow {
            Button("線を整える", systemImage: "scribble") { model.tidyDrawing() }
            Button("飾りを外す", systemImage: "xmark") { model.removeLettering() }.disabled(layer.lettering == nil)
        }
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            ChipRow {
                ForEach(DrawingStroke.Brush.allCases) { brush in
                    Toggle(brush.displayName, isOn: Binding(get: { !model.drawsEraser && model.drawingBrush == brush }, set: { _ in (model.drawingBrush, model.drawsEraser) = (brush, false) }))
                }
                Toggle("消しゴム", isOn: Binding(get: { model.drawsEraser }, set: { _ in model.drawsEraser = true }))
            }
            if !model.drawsEraser { ColorRow(title: "線の色", color: $model.drawingColor) }
            BrushDeck(model: model, isDrawing: true)
        }
    }
}

/// レイヤーの見本。
struct LayerThumbnail: View {
    let model: StickerEditorModel
    let layer: StickerLayer

    var body: some View {
        Group {
            if let text = layer.text {
                if let picture = text.text.first.flatMap(text.picture), let image = UIImage(data: picture.data) { Image(uiImage: image).resizable().scaledToFit() } else { Text(text.text.prefix(1)).font(.title2.weight(.heavy)) }
            } else if let image = model.layerThumbnails[layer.id] {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            } else { Image(systemName: layer.symbolName).font(.title2) }
        }
        .foregroundStyle(.primary).opacity(layer.isVisible ? 1 : 0.35)
        .frame(width: 52, height: 52)
    }
}

/// レイヤーの一覧。手前にあるものを上に並べる。右端のつまみを動かすと、重なり順が変わる。
struct LayersPanel: View {
    let model: StickerEditorModel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        List {
            ForEach(model.document.layers.reversed()) { row($0) }.onMove(perform: model.moveLayers)
        }
        .listStyle(.plain).scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, 60)
        .environment(\.editMode, .constant(.active)) // 並べ替えのつまみを、いつも右端に出す。長押しはメニューに使う。
    }

    private func row(_ layer: StickerLayer) -> some View {
        let isSelected = layer.id == model.activeLayer.id
        return HStack(spacing: 0) {
            Button { model.choose(layer.id) } label: {
                HStack(spacing: DS.Space.m) {
                    if layer.isClipped { Image(systemName: LayerAction.clip.symbol(layer)).foregroundStyle(.secondary).accessibilityLabel("下のレイヤーの形で切り抜き") }
                    LayerThumbnail(model: model, layer: layer)
                    Text(layer.title).font(.body).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    if layer.groupID != nil { Image(systemName: "link").font(.caption).foregroundStyle(.secondary).accessibilityLabel("グループ") }
                    if layer.mask != nil { Image(systemName: LayerAction.mask.symbol(layer)).font(.caption).foregroundStyle(.secondary).accessibilityLabel("マスクあり") }
                    Spacer(minLength: 0)
                    if isSelected { Image(systemName: "checkmark").font(.subheadline.weight(.semibold)).foregroundStyle(DS.Palette.active).dynamicTypeSize(...DynamicTypeSize.xxxLarge).accessibilityHidden(true) }
                }
                .frame(minHeight: 60).contentShape(.rect)
            }
            .accessibilityElement(children: .combine).accessibilityAddTraits(isSelected ? .isSelected : [])
            Group {
                if layer.isLocked { button(.lock, layer, symbol: "lock.fill") }
                button(.visibility, layer, symbol: layer.isVisible ? "eye" : "eye.slash")
                Menu { LayerMenu(model: model, layer: layer) } label: { StudioIcon(title: "\(layer.title)の操作", symbol: "ellipsis") }
            }
            .tint(.primary)
        }
        .buttonStyle(.plain)
        .contextMenu { LayerMenu(model: model, layer: layer) }
        .listRowBackground(isSelected ? Color.primary.opacity(0.08) : .clear)
        .listRowInsets(EdgeInsets(top: 0, leading: DS.Space.l, bottom: 0, trailing: DS.Space.s))
        .accessibilityActions {
            ForEach([LayerAction.forward, .backward]) { action in Button(action.title(layer)) { action.perform(layer, model) } }
        }
    }

    /// 今の状態を示すアイコンを出し、押すと切り替える。
    private func button(_ action: LayerAction, _ layer: StickerLayer, symbol: String) -> some View {
        Button { action.perform(layer, model) } label: { StudioIcon(title: action.title(layer), symbol: symbol) }
    }
}

extension StickerLayer {
    var symbolName: String {
        switch content {
        case .subject: "person.crop.square"
        case .image: "photo"
        case .text: "textformat"
        case .shape(let shape): shape.kind.symbolName
        case .drawing: "pencil.tip"
        case .art: "star"
        case .adjustment: "slider.horizontal.3"
        }
    }
}

/// レイヤーの見せる部分を決める。色調補正のレイヤーでは、補正する部分になる。
struct MaskPanel: View {
    @Bindable var model: StickerEditorModel

    var body: some View {
        let isAdjustment = model.activeLayer.isAdjustment
        VStack(alignment: .leading, spacing: DS.Space.s) {
            ChipRow {
                Toggle(isAdjustment ? "補正する" : "見せる", isOn: $model.maskMode.matches(.restore))
                Toggle(isAdjustment ? "補正しない" : "隠す", isOn: $model.maskMode.matches(.erase))
            }
            BrushDeck(model: model)
            AdaptiveRow {
                Button("被写体で選ぶ", systemImage: "person.crop.rectangle") { model.run { await model.selectSubjectRange() } }
                Button(model.picksMaskColor ? "選ぶのをやめる" : "色で選ぶ", systemImage: model.picksMaskColor ? "xmark" : "eyedropper") { model.picksMaskColor.toggle() }
            }
            if model.picksMaskColor { ParameterDeck(parameters: [.init(title: "選ぶ色の範囲", value: $model.colorTolerance, range: 0.02...0.5)], onCommit: {}) }
            if let mask = model.mask {
                ParameterDeck(parameters: [
                    .init(title: "広げる", value: value(\.expansion, mask), range: -0.05...0.05, neutral: 0, unit: .thousandths),
                    .init(title: "境界をぼかす", value: value(\.feather, mask), range: 0...0.08, neutral: 0, unit: .thousandths),
                ], onCommit: model.commit)
                Toggle("マスクを反転", isOn: value(\.isInverted, mask)).font(.subheadline)
                Toggle("マスクを使う", isOn: value(\.isEnabled, mask)).font(.subheadline)
                Button("マスクを削除", role: .destructive) {
                    let id = model.maskLayerID
                    model.edit { $0.updateLayer(id) { $0.mask = nil } }
                    model.openHome()
                }
            }
        }
    }

    private func value<T>(_ path: WritableKeyPath<LayerMask, T>, _ mask: LayerMask) -> Binding<T> {
        Binding(get: { (model.mask ?? mask)[keyPath: path] }, set: { new in model.changeMask { $0[keyPath: path] = new } })
    }
}
