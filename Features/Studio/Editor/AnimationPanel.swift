import SwiftUI

private func seconds(_ value: Double) -> String { "\(value.formatted(.number.precision(.fractionLength(2))))秒" }

struct AnimationPanel: View {
    enum Page: String, CaseIterable, Identifiable {
        /// 初めの3つは動かす相手。残りは、動くスタンプだけで使う。
        case whole = "全体", picture = "絵", text = "文字", frames = "コマ", time = "時間", playback = "再生"
        var id: Self { self }
    }

    @Bindable var model: StickerEditorModel
    @Binding var imageSource: ImagePickSource?
    @State private var showsFrames = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let pages = pages, page = pages.contains(model.motionPage) ? model.motionPage : pages.contains(.text) ? .text : .whole
        VStack(alignment: .leading, spacing: DS.Space.s) {
            if model.document.isAnimated { FrameStrip(model: model) } else { addMenu }
            Picker("動きの設定", selection: Binding(get: { page }, set: { model.motionPage = $0; model.cancelPerforming() })) { ForEach(pages) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            settings(page)
        }
        .sheet(isPresented: $showsFrames) { FrameList(model: model) }
    }

    /// 絵と文字の両方があれば、別々に動かせる。
    private var pages: [Page] {
        Page.allCases.filter { page in
            switch page {
            case .whole: true
            case .picture: model.hasPicture
            case .text: model.hasText
            case .frames, .time, .playback: model.document.isAnimated
            }
        }
    }

    @ViewBuilder private func settings(_ page: Page) -> some View {
        let loops = model.document.animation.loopCount
        switch page {
        case .whole: presets
        case .picture: part(\.picture, isText: false)
        case .text: part(\.text, isText: true)
        case .frames:
            AdaptiveRow {
                addMenu
                Button("コマの一覧", systemImage: "list.bullet") { showsFrames = true }
            }
        case .time:
            ParameterDeck(parameters: [.init(title: "このコマ", value: delay, range: 0.02...2, unit: .seconds)], onCommit: model.commit)
            Button("すべてのコマを同じ時間にする") {
                let value = model.currentFrame.delay
                model.edit { for index in $0.frames.indices { $0.frames[index].delay = value } }
            }
            lengthWarning
        case .playback:
            ParameterDeck(parameters: [.init(title: "速度", value: model.binding(\.animation.speed), range: AnimationSettings.speedRange, neutral: 1, unit: .times)], onCommit: model.commit)
            Stepper(value: model.binding(\.animation.loopCount), in: 0...20) {
                AdaptiveRow { Text("繰り返し"); Spacer(minLength: 0); Text(loops == 0 ? "無限" : "\(loops)回").foregroundStyle(.secondary) }
            }
            .font(.subheadline).frame(minHeight: DS.Size.touch)
            lengthWarning
            if loops > 0 { Text("WhatsAppでは、繰り返しの回数を指定できません。").font(.footnote).foregroundStyle(.secondary) }
        }
    }

    private var addMenu: some View {
        Menu("コマを追加", systemImage: "plus") {
            Button("写真から", systemImage: "photo") { imageSource = .photos }
            Button("ファイルから", systemImage: "folder") { imageSource = .files }
            Button("今のコマを複製", systemImage: "plus.square.on.square") { model.duplicateFrame(model.currentFrame.id) }
        }
    }

    private func part(_ path: WritableKeyPath<AnimationSettings, PartMotion>, isText: Bool) -> some View {
        let motion = model.document.animation[keyPath: path]
        func toggle(_ value: WritableKeyPath<PartMotion, Bool>) -> Binding<Bool> { Binding(get: { motion[keyPath: value] }, set: { new in model.setMotion(path) { $0[keyPath: value] = new } }) }
        return VStack(alignment: .leading, spacing: DS.Space.m) {
            ChipRow {
                Toggle("指で動かす", isOn: Binding(get: { model.startsPerforming || !motion.traced.isEmpty }, set: { isOn in
                    if isOn { return model.startPerforming(path) }
                    model.cancelPerforming()
                    if !motion.traced.isEmpty { model.setMotion(path) { $0.traced = [] } }
                }))
                Toggle("登場する", isOn: toggle(\.enters))
                Toggle("揺れる", isOn: toggle(\.sways))
                Toggle("消える", isOn: toggle(\.leaves))
            }
            if isText { Toggle("1文字ずつ動かす", isOn: toggle(\.isByLetter)).font(.subheadline).disabled(motion.isStill) }
        }
    }

    private var presets: some View {
        ScrollView(.horizontal) {
            LazyHGrid(rows: [GridItem(.fixed(68), spacing: DS.Space.s), GridItem(.fixed(68))], spacing: DS.Space.s) {
                ForEach(MotionPreset.allCases) { preset in
                    ActionTile(title: preset.displayName, symbol: preset.symbolName) { model.apply(preset) }.frame(width: typeSize.isAccessibilitySize ? 130 : 76)
                }
                if model.hasMotion { Button("動きを外す") { model.removeMotion() } }
            }
        }
        .frame(height: 68 * 2 + DS.Space.s).scrollIndicators(.hidden).scrollClipDisabled()
    }

    @ViewBuilder private var lengthWarning: some View {
        if model.document.duration > WhatsAppExporter.Limit.maxDuration {
            Label("10秒を超えているため、WhatsAppでは使えません。", systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.secondary)
        }
    }

    /// 表示時間は選んでいるコマだけに適用する。
    private var delay: Binding<Double> {
        Binding(get: { model.currentFrame.delay }, set: { value in
            let id = model.currentFrame.id
            model.change { document in
                if let index = document.frames.firstIndex(where: { $0.id == id }) { document.frames[index].delay = value }
            }
        })
    }
}

private struct FrameList: View {
    let model: StickerEditorModel
    @State private var selection: Set<UUID> = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(selection: $selection) {
                ForEach(Array(model.document.frames.enumerated()), id: \.element.id) { index, frame in
                    HStack(spacing: 12) {
                        FrameThumbnail(image: model.frameThumbnails[frame.id]).frame(width: 48, height: 48)
                        Text("\(index + 1)コマ目")
                        Spacer()
                        Text(seconds(frame.delay)).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                .onMove(perform: model.moveFrames)
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("コマの一覧").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完了", systemImage: "checkmark") { dismiss() } }
                ToolbarItem(placement: .bottomBar) {
                    Button("複製") { for id in model.document.frames.map(\.id) where selection.contains(id) { model.duplicateFrame(id) } }.disabled(selection.isEmpty)
                }
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) {
                    Button("削除", role: .destructive) { model.removeFrames(selection); selection = [] }
                        .disabled(selection.isEmpty || selection.count >= model.document.frames.count)
                }
            }
        }
    }
}

struct FrameThumbnail: View {
    let image: CGImage?
    var body: some View {
        ZStack {
            Checkerboard()
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
        }
        .clipShape(.rect(cornerRadius: 6))
    }
}

/// アニメーションの再生と、編集するコマの選択。
struct FrameStrip: View {
    let model: StickerEditorModel

    var body: some View {
        HStack(spacing: DS.Space.s) {
            Button { model.togglePlaying() } label: {
                StudioIcon(title: model.isPlaying ? "停止" : "再生", symbol: model.isPlaying ? "stop.fill" : "play.fill", isActive: true)
            }
                .buttonStyle(.plain)
                .contentTransition(.symbolEffect(.replace))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: DS.Space.xs) {
                        ForEach(Array(model.document.frames.enumerated()), id: \.element.id) { index, frame in
                            let isSelected = index == model.frameIndex
                            Button { model.stopPlaying(); model.frameIndex = index } label: {
                                FrameThumbnail(image: model.frameThumbnails[frame.id]).frame(width: DS.Size.touch, height: DS.Size.touch)
                                    .overlay { if isSelected { RoundedRectangle(cornerRadius: 6).strokeBorder(DS.Palette.active, lineWidth: 3) } }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(index + 1)コマ目")
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                }
                .scrollIndicators(.hidden).scrollEdgeEffectHidden(true, for: .all)
                .onChange(of: model.frameIndex) { _, index in
                    if model.document.frames.indices.contains(index) { withAnimation(DS.Motion.quick) { proxy.scrollTo(model.document.frames[index].id) } }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: model.frameIndex)
    }
}
