import SwiftUI

/// ふだんは横並び、アクセシビリティ用の大きな文字では縦に積む行。
struct AdaptiveRow<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: spacing))
        layout { content }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// 編集画面の押せるもの。素材はここでそろえ、選んでいるものには色を付ける。
    func pressable(_ shape: some Shape = .capsule, tint: Color? = nil, isEnabled: Bool = true) -> some View {
        glassEffect(.regular.tint(tint).interactive(isEnabled), in: shape)
    }

    /// 押して選ぶ見本。選んだものは線で囲む。
    func tile(isSelected: Bool = false) -> some View {
        overlay { if isSelected { RoundedRectangle(cornerRadius: DS.Radius.small).strokeBorder(DS.Palette.active, lineWidth: 2.5) } } // 枠はガラスより先に付ける。後に付けると隠れる。
            .pressable(.rect(cornerRadius: DS.Radius.small))
            .contentShape(.rect)
    }
}

/// 編集画面のアイコンだけのボタン。どこに置いても同じ大きさにする。
struct StudioIcon: View {
    let title: String
    let symbol: String
    var isActive = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        OpticalLabel(title, symbol: symbol).labelStyle(.iconOnly).font(.system(size: 18, weight: .medium))
            .foregroundStyle(isActive ? DS.Palette.active : .primary).opacity(isEnabled ? 1 : 0.3)
            .frame(width: DS.Size.touch, height: DS.Size.touch).contentShape(.rect)
    }
}

/// 設定パネルの中のボタン。札と同じ形と高さにそろえる。
struct StudioButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var typeSize

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            .foregroundStyle(configuration.role == .destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
            .padding(.horizontal, DS.Space.m).frame(minWidth: DS.Size.touch, minHeight: DS.Size.touch)
            .pressable(isEnabled: isEnabled).contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.4)
    }
}

/// パネルの中身。ボタンや切り替えの見た目を、ここでそろえる。
struct PanelScroll<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            GlassEffectContainer(spacing: 0) { content } // ガラスをまとめて描く。隣どうしは溶け合わせない。
                .menuStyle(.button).buttonStyle(StudioButtonStyle())
                .padding(.horizontal, DS.Space.l).padding(.top, DS.Space.xs).padding(.bottom, DS.Space.s)
        }
        .scrollBounceBehavior(.basedOnSize).scrollIndicatorsFlash(onAppear: true)
        .endsAboveTabBar()
    }
}

extension View {
    /// 中身をタブバーの裏に回さず、手前で終わらせる。続きがあるときは、下の端が薄くなる。
    func endsAboveTabBar() -> some View {
        padding(.bottom, 1) // 端から離すと、スクロールの中身がタブバーの裏まで広がらなくなる。
            .mask { VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: DS.Space.s) } }
    }

    /// 横に送れる並びの右端を薄くして、途中で切れて見えないようにする。
    func fadesTrailingEdge() -> some View {
        contentMargins(.trailing, DS.Space.l, for: .scrollContent)
            .mask { HStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: DS.Space.l) } }
    }
}

/// 値の見せ方。数値で入力するときも同じ単位を使う。
struct ParameterUnit {
    var factor = 100.0
    var suffix = ""
    var digits = 0
    static let hundredths = ParameterUnit()
    static let percent = ParameterUnit(suffix: "%")
    static let degrees = ParameterUnit(factor: 1, suffix: "°")
    static let thousandths = ParameterUnit(factor: 1_000)
    static let points = ParameterUnit(factor: 1)
    static let seconds = ParameterUnit(factor: 1, suffix: "秒", digits: 2)
    static let times = ParameterUnit(factor: 1, suffix: "倍", digits: 2)

    func number(_ value: Double) -> String { (value * factor + 0).formatted(.number.precision(.fractionLength(digits)).grouping(.never)) }
    func text(_ value: Double) -> String { number(value).replacing("-0", with: "0", maxReplacements: number(value) == "-0" ? 1 : 0) + suffix }
}

/// スライダーで変える1つの項目。
struct EditorParameter: Identifiable {
    let title: String
    let value: Binding<Double>
    let range: ClosedRange<Double>
    /// 何も変えていない状態の値。ここを基準にスライダーを塗り、通ったときに軽く振動させる。
    var neutral: Double?
    var unit = ParameterUnit.hundredths
    var id: String { title }
    func format(_ value: Double) -> String { unit.text(value) }
}

/// 設定ごとに選んでいた項目。ほかの設定に切り替えて戻っても、同じ項目から続けられる。
@MainActor @Observable final class PanelMemory {
    var selected: [[String]: String] = [:]
}

/// 項目を選ぶと、その1本だけスライダーを出す。画像を隠す面積を増やさずに、多くの項目を扱う。
struct ParameterDeck: View {
    let parameters: [EditorParameter]
    let onCommit: () -> Void
    @Environment(PanelMemory.self) private var memory
    @State private var typing: EditorParameter?
    @State private var typed = ""

    private var key: [String] { parameters.map(\.title) }
    private var current: EditorParameter? { parameters.first { $0.id == memory.selected[key] } ?? parameters.first }

    var body: some View {
        VStack(spacing: DS.Space.xs) {
            if parameters.count > 1 {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(spacing: DS.Space.xs) { ForEach(parameters) { chip($0, proxy) } }
                    }
                    .scrollIndicators(.hidden).scrollClipDisabled()
                    .onAppear { proxy.scrollTo(current?.id, anchor: .center) }
                }
            }
            if let current {
                HStack(spacing: DS.Space.m) {
                    if parameters.count == 1 { Text(current.title).font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize().dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
                    Slider(value: current.value, in: current.range, neutralValue: current.neutral) { Text(current.title) } onEditingChanged: { if !$0 { onCommit() } }
                        .accessibilityValue(current.format(current.value.wrappedValue))
                    Button { typed = current.unit.number(current.value.wrappedValue); typing = current } label: {
                        Text(current.format(current.value.wrappedValue)).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).fixedSize()
                            .padding(.horizontal, DS.Space.s).frame(minWidth: 56, minHeight: DS.Size.touch).pressable().contentShape(.rect)
                    }
                    .buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityLabel("\(current.title)を数値で入力")
                    if parameters.contains(where: { $0.neutral != nil }) { // 項目を替えてもスライダーの長さが変わらないよう、場所は空けておく。
                        let isChanged = current.neutral.map { current.unit.number(current.value.wrappedValue) != current.unit.number($0) } ?? false
                        Button { onCommit(); current.value.wrappedValue = current.neutral ?? 0; onCommit() } label: { StudioIcon(title: "\(current.title)を初期値に戻す", symbol: "arrow.counterclockwise") }
                            .buttonStyle(.plain).disabled(!isChanged).opacity(current.neutral == nil ? 0 : 1).accessibilityHidden(current.neutral == nil)
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    }
                }
                .frame(minHeight: DS.Size.touch)
                .id(current.id)
                .feedback(.selection, trigger: current.neutral.map { current.value.wrappedValue > $0 } ?? false)
            }
        }
        .feedback(.selection, trigger: memory.selected[key])
        .alert(typing?.title ?? "", isPresented: Binding(get: { typing != nil }, set: { if !$0 { typing = nil } }), presenting: typing) { parameter in
            TextField("数値", text: $typed).keyboardType(.numbersAndPunctuation)
            Button("キャンセル", role: .cancel) {}
            Button("設定") { enter(parameter) }
        } message: { Text("\($0.format($0.range.lowerBound))〜\($0.format($0.range.upperBound))") }
    }

    private func enter(_ parameter: EditorParameter) {
        let text = typed.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? typed
        guard let number = Double(text.filter { $0.isNumber || $0 == "." || $0 == "-" }) else { return }
        parameter.value.wrappedValue = min(parameter.range.upperBound, max(parameter.range.lowerBound, number / parameter.unit.factor))
        onCommit()
    }

    /// 何も変えていない値からの離れ具合（0〜1）。
    private func amount(_ parameter: EditorParameter) -> Double {
        let value = parameter.value.wrappedValue, neutral = parameter.neutral ?? parameter.range.lowerBound
        let room = value < neutral ? neutral - parameter.range.lowerBound : parameter.range.upperBound - neutral
        return room > 0 ? min(1, abs(value - neutral) / room) : 0
    }

    private func chip(_ parameter: EditorParameter, _ proxy: ScrollViewProxy) -> some View {
        let isSelected = parameter.id == current?.id
        return Button {
            memory.selected[key] = parameter.id
            withAnimation(DS.Motion.quick) { proxy.scrollTo(parameter.id, anchor: .center) }
        } label: {
            VStack(spacing: DS.Space.xs) {
                Text(parameter.format(parameter.value.wrappedValue)).font(.subheadline.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.6).padding(.horizontal, 6)
                    .frame(width: 50, height: 50)
                    .background { // 変えた量を、写真アプリの調整と同じように輪で示す。
                        Circle().stroke(.fill.tertiary, lineWidth: 3)
                        Circle().trim(from: 0, to: amount(parameter)).stroke(isSelected ? DS.Palette.active : .secondary, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90)).scaleEffect(x: parameter.value.wrappedValue < (parameter.neutral ?? parameter.range.lowerBound) ? -1 : 1)
                    }
                    .padding(2)
                Text(parameter.title).font(.caption).fixedSize()
            }
            .lineLimit(1)
            .foregroundStyle(isSelected ? .primary : .secondary) // ガラスの上でも読めるよう、文字には色を付けない。
            .padding(.horizontal, DS.Space.xs).frame(minWidth: 76)
            .contentShape(.rect)
            // スライダーが画面の外に出ないよう大きさに上限を設け、長押しで拡大して読めるようにする。
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityShowsLargeContentViewer { Text("\(parameter.title) \(parameter.format(parameter.value.wrappedValue))") }
        }
        .buttonStyle(.plain)
        .id(parameter.id)
        .accessibilityLabel(parameter.title).accessibilityValue(parameter.format(parameter.value.wrappedValue))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension RGBAColor {
    init(_ color: Color, _ environment: EnvironmentValues) {
        let value = UIColor(cgColor: color.resolve(in: environment).cgColor)
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 1)
        value.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let clamp = { (value: CGFloat) in Double(min(1, max(0, value))) } // 広色域の色は表示できる範囲に収める。
        self.init(red: clamp(red), green: clamp(green), blue: clamp(blue), alpha: clamp(alpha))
    }
}

/// よく使う色と、自由な色の指定。
struct ColorRow: View {
    let title: String
    @Binding var color: RGBAColor
    private static let presets: [(name: String, color: RGBAColor)] = [
        ("白", .white), ("黒", .black), ("黄", .init(red: 1, green: 0.83, blue: 0.04)), ("赤", .init(red: 0.95, green: 0.2, blue: 0.2)),
        ("ピンク", .init(red: 1, green: 0.42, blue: 0.67)), ("青", .init(red: 0.13, green: 0.42, blue: 1)), ("緑", .init(red: 0.1, green: 0.7, blue: 0.42)),
    ]

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Self.presets, id: \.name) { preset in
                        Button { color = preset.color } label: {
                            Circle().fill(Color(cgColor: preset.color.cgColor)).strokeBorder(.primary.opacity(0.2))
                                .frame(width: 30, height: 30)
                                .padding(4).overlay { if color == preset.color { Circle().strokeBorder(DS.Palette.active, lineWidth: 2.5) } }
                                .frame(width: DS.Size.touch, height: DS.Size.touch).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(title)、\(preset.name)").accessibilityAddTraits(color == preset.color ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden).fadesTrailingEdge()
            ColorWell(title: title, color: $color)
        }
    }
}

/// 好きな色を選ぶ、システム標準の丸いボタン。
struct ColorWell: View {
    let title: String
    @Binding var color: RGBAColor
    @Environment(\.self) private var environment

    var body: some View {
        ColorPicker(title, selection: Binding(get: { Color(cgColor: color.cgColor) }, set: { color = RGBAColor($0, environment) }), supportsOpacity: false)
            .labelsHidden().frame(width: DS.Size.touch, height: DS.Size.touch)
    }
}

/// 押すと切り替わる、名前付きの小さな札。
struct ChipToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label.font(.subheadline.weight(.semibold)).lineLimit(1)
                .foregroundStyle(configuration.isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .padding(.horizontal, DS.Space.m).frame(minWidth: DS.Size.touch, minHeight: DS.Size.touch)
                .pressable(tint: configuration.isOn ? DS.Palette.active : nil).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

extension ToggleStyle where Self == ChipToggleStyle {
    static var chip: ChipToggleStyle { ChipToggleStyle() }
}

/// 札を横に並べる。入りきらなければ横に送れる。
struct ChipRow<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView(.horizontal) { HStack(spacing: DS.Space.s) { content } }.scrollIndicators(.hidden).scrollClipDisabled().toggleStyle(.chip)
    }
}

extension Binding where Value: Equatable & Sendable {
    /// 値が一致するときだけオンになる切り替え。
    func matches(_ value: Value) -> Binding<Bool> { Binding<Bool>(get: { wrappedValue == value }, set: { if $0 { wrappedValue = value } }) }
}

/// パネルの中の、目立たせる1つの操作。塗りつぶすのは「保存」だけにする。
struct PanelButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { Label(title, systemImage: symbol).foregroundStyle(DS.Palette.active).frame(maxWidth: .infinity) }
    }
}

/// 透明な部分の後ろに見せるものと、変更を適用するコマを選ぶ。
struct BackdropRow: View {
    @Bindable var model: StickerEditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            AdaptiveRow {
                Menu("確認用の背景", systemImage: "square.on.square.dashed") {
                    Picker("確認用の背景", selection: $model.backdrop) { ForEach(PreviewBackdrop.allCases) { Text($0.displayName).tag($0) } }
                }
                .accessibilityValue(model.backdrop.displayName)
                if model.hasFrameScope { Toggle("すべてのコマに適用", isOn: $model.appliesToAllFrames).toggleStyle(.chip) }
            }
            if model.backdrop == .color { ColorRow(title: "確認用の背景", color: $model.backdropColor) }
        }
    }
}

/// オンにすると色を付けられる項目。
struct OptionalColorRow: View {
    let title: String
    let initial: RGBAColor
    @Binding var color: RGBAColor?

    var body: some View {
        Toggle(title, isOn: Binding(get: { color != nil }, set: { color = $0 ? initial : nil })).font(.subheadline)
        if color != nil { ColorRow(title: title, color: Binding(get: { color ?? initial }, set: { color = $0 })) }
    }
}
