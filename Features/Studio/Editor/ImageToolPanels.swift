import SwiftUI

/// アニメーションのとき、編集を今のコマだけに限るかを選ぶ。
struct FrameScopeToggle: View {
    @Bindable var model: StickerEditorModel
    var body: some View {
        if model.hasFrameScope { Toggle("すべてのコマに適用", isOn: $model.appliesToAllFrames).font(.subheadline) }
    }
}

struct CropPanel: View {
    let model: StickerEditorModel

    var body: some View {
        VStack(spacing: DS.Space.s) {
            ChipRow {
                ForEach(CropAspect.allCases) { aspect in
                    Toggle(aspect.displayName, isOn: Binding(get: { model.frame.crop.aspect == aspect }, set: { _ in model.setAspect(aspect) }))
                }
            }
            ParameterDeck(parameters: [.init(title: "傾き", value: model.frameBinding(\.crop.angle), range: -45...45, neutral: 0, unit: .degrees)], onCommit: model.commit)
            ActionGrid {
                ActionTile(title: "右に回転", symbol: "rotate.right") { model.editCrop { $0.rotateClockwise() } }
                ActionTile(title: "左右反転", symbol: LayerAction.flip.symbol(.subject)) { model.editCrop { $0.flipHorizontally() } }
                ActionTile(title: "上下反転", symbol: "arrow.up.and.down.righttriangle.up.righttriangle.down") { model.editCrop { $0.flipVertically() } }
                ActionTile(title: "リセット", symbol: "arrow.counterclockwise") { model.resetTool() }.disabled(!model.canReset)
            }
            FrameScopeToggle(model: model)
        }
    }
}

struct BackgroundPanel: View {
    @Bindable var model: StickerEditorModel

    var body: some View {
        let background = model.frame.background
        VStack(alignment: .leading, spacing: DS.Space.m) {
            if model.drawsLasso || model.startsTouching {
                PanelButton(title: model.drawsLasso ? "囲むのをやめる" : "触れて選ぶのをやめる", symbol: "xmark") { (model.drawsLasso, model.startsTouching) = (false, false) }
            } else if background.masks.isEmpty {
                PanelButton(title: "自動で切り抜く", symbol: "person.and.background.dotted") { model.run { await model.detectSubjects() } }
                ActionGrid {
                    if model.touchEngine != nil { ActionTile(title: "触れて選ぶ", symbol: "hand.tap") { model.startsTouching = true } }
                    ActionTile(title: "指で囲む", symbol: "lasso") { model.drawsLasso = true }
                    ActionTile(title: "背景の色を消す", symbol: "paintbrush.pointed") { model.run { await model.removeBackgroundColor() } }
                }
            } else {
                if background.method == .subject, background.masks.count > 1 { subjects(background.masks) }
                if background.method == .color {
                    ParameterDeck(parameters: [.init(title: "消す色の範囲", value: $model.colorTolerance, range: 0.02...0.5)]) { model.run { await model.removeBackgroundColor() } }
                }
                if model.picksByTouch {
                    ChipRow {
                        Toggle("触れたものを残す", isOn: $model.touchKeeps.matches(true))
                        Toggle("触れたものを消す", isOn: $model.touchKeeps.matches(false))
                    }
                }
                ChipRow {
                    Menu("切り抜き直す", systemImage: "arrow.trianglehead.2.clockwise") {
                        Section("自動で検出") {
                            Button("自動", systemImage: "person.and.background.dotted") { model.run { await model.detectSubjects() } }
                            Button("人物だけ", systemImage: "person") { model.run { await model.detectSubjects(.person) } }
                            Button("人物以外", systemImage: "shippingbox") { model.run { await model.detectSubjects(.object) } }
                        }
                        Section {
                            if model.touchEngine != nil { Button("触れて選ぶ", systemImage: "hand.tap") { model.startsTouching = true } }
                            Button("指で囲む", systemImage: "lasso") { model.drawsLasso = true }
                            Button("背景の色を消す", systemImage: "paintbrush.pointed") { model.run { await model.removeBackgroundColor() } }
                        }
                    }
                    Toggle("残す部分を反転", isOn: model.frameBinding(\.background.isInverted))
                }
                Toggle("背景を削除", isOn: model.frameBinding(\.background.isEnabled)).font(.subheadline)
                BackdropRow(model: model)
            }
            if background.masks.isEmpty { FrameScopeToggle(model: model) }
        }
    }

    private func subjects(_ masks: [BackgroundRemovalSettings.Mask]) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            Text("残すものを選ぶ").font(.subheadline)
            ScrollView(.horizontal) {
                HStack(spacing: DS.Space.s) {
                    ForEach(Array(masks.enumerated()), id: \.element.id) { index, mask in
                        Button { model.toggleSubject(mask) } label: {
                            ZStack(alignment: .bottomTrailing) {
                                if let image = try? model.maskImage(mask.file)?.cgImage() {
                                    Image(decorative: image, scale: 1).resizable().scaledToFit().frame(width: 64, height: 64).background(.black).clipShape(.rect(cornerRadius: DS.Radius.small))
                                }
                                SelectionMark(isSelected: mask.isSelected)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("被写体\(index + 1)")
                        .accessibilityAddTraits(mask.isSelected ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// 切り抜いた部分の境界線の仕上げ。
struct EdgePanel: View {
    let model: StickerEditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            ParameterDeck(parameters: [
                .init(title: "広げる", value: model.frameBinding(\.background.expansion), range: -0.02...0.02, neutral: 0, unit: .thousandths),
                .init(title: "ぼかす", value: model.frameBinding(\.background.feather), range: 0...0.02, neutral: 0, unit: .thousandths),
                .init(title: "なめらかさ", value: model.frameBinding(\.background.smoothing), range: 0...1, neutral: 0),
                .init(title: "くっきり", value: model.frameBinding(\.background.contrast), range: 0...1, neutral: 0),
                .init(title: "髪や毛", value: model.frameBinding(\.background.hair), range: 0...0.05, neutral: 0.02, unit: .thousandths),
                .init(title: "背景色を除く", value: model.frameBinding(\.background.decontamination), range: 0...1, neutral: 1),
            ], onCommit: model.commit)
            BackdropRow(model: model)
        }
    }
}

/// 筆の太さ・濃さ・硬さ。どの筆でも同じ並びにする。
struct BrushDeck: View {
    @Bindable var model: StickerEditorModel
    /// 手描きには、硬さの代わりに線のなめらかさがある。
    var isDrawing = false

    var body: some View {
        ParameterDeck(parameters: [
            .init(title: "太さ", value: $model.brushSize, range: 4...120, unit: .points),
            .init(title: "濃さ", value: $model.brushOpacity, range: 0.05...1, unit: .percent),
            isDrawing ? .init(title: "なめらかさ", value: $model.drawingSmoothing, range: 0...1, unit: .percent) : .init(title: "硬さ", value: $model.brushHardness, range: 0...1, unit: .percent),
        ], onCommit: {})
    }
}

struct EraserPanel: View {
    @Bindable var model: StickerEditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            ChipRow {
                Toggle("消去", isOn: $model.eraserMode.matches(.erase))
                Toggle("復元", isOn: $model.eraserMode.matches(.restore))
                Toggle("髪や毛を整える", isOn: $model.eraserMode.matches(.refine))
                Toggle("境界線をぼかす", isOn: $model.eraserMode.matches(.feather))
            }
            BrushDeck(model: model)
            BackdropRow(model: model)
        }
    }
}

struct RetouchPanel: View {
    @Bindable var model: StickerEditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            ChipRow { ForEach(RetouchStroke.Kind.allCases) { Toggle($0.displayName, isOn: $model.retouchKind.matches($0)) } }
            if model.retouchKind == .clone {
                Button(model.cloneSource == nil ? "コピー元を選ぶ" : "コピー元を選び直す", systemImage: "scope") { model.picksCloneSource = true }
                    .disabled(model.picksCloneSource)
            }
            BrushDeck(model: model)
            FrameScopeToggle(model: model)
        }
    }
}

/// 画像の周りに付けるもの。文字と図形では、それぞれの設定のページとして出す。
enum EdgePart: String, CaseIterable, Identifiable {
    case outline = "縁取り", shadow = "影"
    var id: Self { self }
}

/// 縁取りと影を切り替えて設定する。
struct OutlinePanel: View {
    @Bindable var model: StickerEditorModel

    var body: some View {
        VStack(spacing: DS.Space.s) {
            Picker("設定するもの", selection: $model.edgePart) { ForEach(EdgePart.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            EdgePartSettings(model: model, part: model.edgePart)
        }
    }
}

struct EdgePartSettings: View {
    let model: StickerEditorModel
    let part: EdgePart

    var body: some View {
        let outline = model.outline, shadow = model.shadow, isOn = part == .outline ? outline.isEnabled : shadow.isEnabled
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.m) { // 色とスイッチを1行に収め、付けたときに高さが変わらないようにする。
                if isOn.wrappedValue { ColorRow(title: "\(part.rawValue)の色", color: part == .outline ? outline.color : shadow.color) } else {
                    Text("\(part.rawValue)を付ける").font(.subheadline).accessibilityHidden(true)
                    Spacer(minLength: 0)
                }
                Toggle("\(part.rawValue)を付ける", isOn: isOn).labelsHidden()
            }
            .frame(minHeight: DS.Size.touch)
            if isOn.wrappedValue {
                ParameterDeck(parameters: part == .outline ? [
                    .init(title: "太さ", value: outline.width, range: 0.004...0.07, unit: .thousandths),
                    .init(title: "ぼかし", value: outline.softness, range: 0...0.03, unit: .thousandths),
                ] : shadowParameters(shadow), onCommit: model.commit)
            }
        }
    }

    private func shadowParameters(_ shadow: Binding<ShadowSettings>) -> [EditorParameter] {
        [.init(title: "濃さ", value: shadow.opacity, range: 0.05...1),
         .init(title: "影のぼかし", value: shadow.blur, range: 0...0.06, unit: .thousandths),
         // 0にすると、ずれずに周囲へ均等に広がる影になる。
         .init(title: "距離", value: shadow.distance, range: 0...0.08, unit: .thousandths),
         .init(title: "向き", value: shadow.angle, range: 0...360, unit: .degrees)]
    }
}

struct AdjustPanel: View {
    let model: StickerEditorModel

    var body: some View {
        VStack(spacing: DS.Space.s) {
            ParameterDeck(parameters: [
                item("明るさ", \.brightness), item("コントラスト", \.contrast), item("彩度", \.saturation), item("色温度", \.temperature), item("露出", \.exposure),
                item("ハイライト", \.highlights), item("シャドウ", \.shadows), item("白レベル", \.whites), item("黒レベル", \.blacks),
                item("自然な彩度", \.vibrance), item("色合い", \.tint),
            ], onCommit: model.commit)
            if model.selectedLayer?.isAdjustment != true {
                Button("一部だけを補正", systemImage: "circle.dashed") { model.addPartialAdjustment() }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func item(_ title: String, _ path: WritableKeyPath<AdjustmentSettings, Double>) -> EditorParameter {
        .init(title: title, value: model.adjustments[dynamicMember: path], range: -1...1, neutral: 0)
    }
}

/// 色ではなく、細部の見え方を変える効果。
struct TexturePanel: View {
    let model: StickerEditorModel

    var body: some View {
        let value = model.adjustments
        ParameterDeck(parameters: [
            .init(title: "ぼかし", value: value.blur, range: 0...1, neutral: 0),
            .init(title: "シャープネス", value: value.sharpness, range: 0...1, neutral: 0),
            .init(title: "明瞭度", value: value.clarity, range: -1...1, neutral: 0),
            .init(title: "ノイズ軽減", value: value.noiseReduction, range: 0...1, neutral: 0),
            .init(title: "周辺を暗く", value: value.vignette, range: -1...1, neutral: 0),
            .init(title: "粒子", value: value.grain, range: 0...1, neutral: 0),
        ], onCommit: model.commit)
    }
}

struct FilterPanel: View {
    let model: StickerEditorModel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let filter = model.filter, height: CGFloat = typeSize.isAccessibilitySize ? 104 : 80
        VStack(spacing: DS.Space.s) {
            ScrollView(.horizontal) {
                LazyHGrid(rows: [GridItem(.fixed(height), spacing: DS.Space.s), GridItem(.fixed(height))], spacing: DS.Space.m) { ForEach(FilterSettings.Kind.allCases) { swatch($0, filter) } }
            }
            .frame(height: height * 2 + DS.Space.s).scrollIndicators(.hidden).scrollClipDisabled()
            if filter.wrappedValue.kind != .none {
                HStack(spacing: DS.Space.s) {
                    ParameterDeck(parameters: [.init(title: "強さ", value: filter.intensity, range: 0...1)], onCommit: model.commit)
                    if filter.wrappedValue.kind == .custom { ColorWell(title: "染める色", color: filter.customColor) }
                }
            }
        }
    }

    private func swatch(_ kind: FilterSettings.Kind, _ filter: Binding<FilterSettings>) -> some View {
        let isSelected = filter.wrappedValue.kind == kind
        return Button { model.commit(); filter.wrappedValue.kind = kind; model.commit() } label: {
            VStack(spacing: DS.Space.xs) {
                ZStack {
                    Checkerboard()
                    if let image = model.filterThumbnails[kind] { Image(decorative: image, scale: 1).resizable().scaledToFit() }
                }
                .frame(width: 60, height: 60).clipShape(.rect(cornerRadius: DS.Radius.small))
                .overlay { if isSelected { RoundedRectangle(cornerRadius: DS.Radius.small).strokeBorder(DS.Palette.active, lineWidth: 3) } }
                Text(kind.displayName).font(.caption).lineLimit(1).minimumScaleFactor(0.6).dynamicTypeSize(...DynamicTypeSize.accessibility2).frame(width: typeSize.isAccessibilitySize ? 132 : 72).foregroundStyle(isSelected ? DS.Palette.active : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 選んでいるものの、画像の上での大きさと位置。
struct CanvasPanel: View {
    let model: StickerEditorModel

    var body: some View {
        let layer = model.activeLayer
        VStack(alignment: .leading, spacing: DS.Space.m) {
            ParameterDeck(parameters: parameters(model.document.canvas, layer), onCommit: model.commit)
            ActionGrid {
                if layer.isSubject { ActionTile(title: "全体に合わせる", symbol: "arrow.up.left.and.arrow.down.right") { Task { await model.fitToContent() } } }
                Menu { alignments(layer) } label: { ActionTileLabel(title: "揃える", symbol: "align.horizontal.center") }.buttonStyle(.plain)
                ActionTile(title: "左右反転", symbol: LayerAction.flip.symbol(layer)) { model.flipSelected() }
                ActionTile(title: "上下反転", symbol: "arrow.up.and.down.righttriangle.up.righttriangle.down") { model.flipSelected(vertically: true) }
                if !layer.isSubject {
                    Menu {
                        Picker("合成方法", selection: model.layerBinding(\.blend, .normal)) { ForEach(LayerBlend.allCases) { Text($0.displayName).tag($0) } }
                    } label: { ActionTileLabel(title: "合成方法", symbol: "circle.lefthalf.filled") }
                        .buttonStyle(.plain).accessibilityValue(layer.blend.displayName)
                }
            }
        }
    }

    private func parameters(_ canvas: CanvasSettings, _ layer: StickerLayer) -> [EditorParameter] {
        let pixels = ParameterUnit(factor: 1, suffix: "px"), longest = Double(max(canvas.width, canvas.height)) * 4
        func place(_ side: Int) -> ParameterUnit { ParameterUnit(factor: Double(side), suffix: "px") }
        return [
            .init(title: "大きさ", value: model.sizeBinding, range: 0.05...3, neutral: layer.isSubject ? 1 : nil, unit: .percent),
            .init(title: "回転", value: model.rotationBinding, range: -180...180, neutral: 0, unit: .degrees),
            .init(title: "不透明度", value: model.opacityBinding, range: 0.05...1, neutral: 1, unit: .percent),
        ] + (layer.isSubject ? [.init(title: "余白", value: model.binding(\.canvas.margin), range: 0...0.3, neutral: 0, unit: .percent)] : []) + [
            .init(title: "横の位置", value: model.positionBinding(\.x), range: -0.5...1.5, neutral: 0.5, unit: place(canvas.width)),
            .init(title: "縦の位置", value: model.positionBinding(\.y), range: -0.5...1.5, neutral: 0.5, unit: place(canvas.height)),
            .init(title: "幅", value: model.edgeBinding(vertical: false), range: 8...longest, unit: pixels),
            .init(title: "高さ", value: model.edgeBinding(vertical: true), range: 8...longest, unit: pixels),
        ]
    }

    @ViewBuilder private func alignments(_ layer: StickerLayer) -> some View {
        Button("中央に揃える", systemImage: "plus.viewfinder") { align(0, 0) }
        Button("左に揃える", systemImage: "align.horizontal.left") { align(-1, nil) }
        Button("右に揃える", systemImage: "align.horizontal.right") { align(1, nil) }
        Button("上に揃える", systemImage: "align.vertical.top") { align(nil, -1) }
        Button("下に揃える", systemImage: "align.vertical.bottom") { align(nil, 1) }
        if model.transformTargets(layer.id).count > 2 {
            Divider()
            Button("グループを横に等間隔で並べる", systemImage: "distribute.horizontal.center") { model.distributeGroup(\.x) }
            Button("グループを縦に等間隔で並べる", systemImage: "distribute.vertical.center") { model.distributeGroup(\.y) }
        }
    }

    private func align(_ x: Int?, _ y: Int?) { Task { await model.alignSelected(x: x, y: y) } }
}

/// 四隅は画像の上で動かす。傾いた写真を正面に直す操作は、2つのスライダーでもできる。
struct CornersPanel: View {
    let model: StickerEditorModel
    /// 動かす角。nilなら全体。
    @State private var corner: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            Picker("動かす部分", selection: $corner) {
                Text("全体").tag(Int?.none)
                ForEach(0..<4, id: \.self) { Text(["左上", "右上", "右下", "左下"][$0]).tag(Int?.some($0)) }
            }
            .pickerStyle(.segmented)
            if let corner {
                ParameterDeck(parameters: [
                    .init(title: "角を横へ", value: cornerValue(corner, \.x), range: -0.45...0.45, neutral: 0),
                    .init(title: "角を縦へ", value: cornerValue(corner, \.y), range: -0.45...0.45, neutral: 0),
                ], onCommit: model.commit)
            } else {
                ParameterDeck(parameters: [
                    .init(title: "縦の遠近", value: keystone(vertical: true), range: -0.4...0.4, neutral: 0),
                    .init(title: "横の遠近", value: keystone(vertical: false), range: -0.4...0.4, neutral: 0),
                ], onCommit: model.commit)
            }
            Button("リセット") { model.resetTool() }.disabled(!model.canReset)
        }
    }

    private func cornerValue(_ index: Int, _ path: WritableKeyPath<CGPoint, CGFloat>) -> Binding<Double> {
        let corners = model.corners
        return Binding(get: { corners.wrappedValue[index][keyPath: path] }, set: { corners.wrappedValue[index][keyPath: path] = $0 })
    }

    /// 上下（左右）の辺の長さの差。正なら上（左）の辺が短くなる。
    private func keystone(vertical: Bool) -> Binding<Double> {
        let corners = model.corners
        return Binding(get: { vertical ? (corners.wrappedValue[0].x - corners.wrappedValue[3].x) : (corners.wrappedValue[0].y - corners.wrappedValue[1].y) }, set: { value in
            let near = max(0, value), far = max(0, -value)
            corners.wrappedValue = vertical
                ? [CGPoint(x: near, y: 0), CGPoint(x: -near, y: 0), CGPoint(x: -far, y: 0), CGPoint(x: far, y: 0)]
                : [CGPoint(x: 0, y: near), CGPoint(x: 0, y: far), CGPoint(x: 0, y: -far), CGPoint(x: 0, y: -near)]
        })
    }
}

/// スタンプ全体の大きさと、編集を助ける表示。ときどきしか使わないので、名前のメニューから開く。
struct CanvasSheet: View {
    @Bindable var model: StickerEditorModel
    @State private var isCustom = false
    @Environment(\.dismiss) private var dismiss
    private static let presets = [(512, "512 × 512（WhatsApp）"), (618, "618 × 618（iMessageの最大）"), (408, "408 × 408"), (300, "300 × 300")]

    var body: some View {
        let canvas = model.document.canvas
        let preset = Self.presets.first { $0.0 == canvas.width && $0.0 == canvas.height }?.0
        NavigationStack {
            Form {
                Section("サイズ") {
                    Picker("サイズ", selection: Binding(get: { isCustom ? nil : preset }, set: { side in
                        isCustom = side == nil
                        if let side { model.edit { $0.canvas.width = side; $0.canvas.height = side } }
                    })) {
                        ForEach(Self.presets, id: \.0) { Text($0.1).tag(Int?.some($0.0)) }
                        Text("数値で指定").tag(Int?.none)
                    }
                    .pickerStyle(.inline).labelsHidden()
                    if isCustom || preset == nil {
                        SideField(title: "幅", value: model.binding(\.canvas.width))
                        SideField(title: "高さ", value: model.binding(\.canvas.height))
                    }
                }
                Section {
                    Toggle("中央や端、角度に吸い付ける", isOn: $model.snaps)
                    Toggle("端が欠けやすい範囲を線で示す", isOn: $model.showsSafeArea)
                }
                if let preview = model.preview, preview.stage == .final {
                    Section("送信時の見え方") {
                        HStack(spacing: DS.Space.xl) {
                            ForEach([128.0, 72], id: \.self) { side in
                                Image(decorative: preview.image, scale: 1).resizable().scaledToFit().frame(width: side, height: side)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle("キャンバスの設定").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了", systemImage: "checkmark") { model.commit(); dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// 辺の長さの入力。使える範囲に入るまで、画像には反映しない。
private struct SideField: View {
    let title: String
    @Binding var value: Int
    @State private var typed: Int?

    var body: some View {
        let range = CanvasSettings.sideRange
        LabeledContent(title) {
            TextField("\(range.lowerBound)〜\(range.upperBound)", value: $typed, format: .number.grouping(.never)).keyboardType(.numberPad).multilineTextAlignment(.trailing)
        }
        .onAppear { typed = value }
        .onChange(of: typed) { _, new in if let new, range.contains(new) { value = new } }
    }
}

/// 操作を、名前とアイコンで格子に並べる。
struct ActionGrid<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 130 : 76), spacing: DS.Space.s, alignment: .top)], spacing: DS.Space.s) { content }
    }
}

struct ActionTileLabel: View {
    let title: String
    let symbol: String
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: DS.Space.xs) {
            OpticalIcon(symbol).font(.system(size: 20)).frame(height: 28) // 文字を大きくしても重ならないよう、大きさを固定する。
            Text(title).font(.caption).multilineTextAlignment(.center).lineLimit(typeSize.isAccessibilitySize ? 3 : 1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(.primary).padding(.horizontal, DS.Space.xs).padding(.vertical, DS.Space.s).frame(maxWidth: .infinity, minHeight: 68).tile()
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityElement(children: .ignore).accessibilityLabel(title)
    }
}

struct ActionTile: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View { Button(action: action) { ActionTileLabel(title: title, symbol: symbol) }.buttonStyle(.plain) }
}
