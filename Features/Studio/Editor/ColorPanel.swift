import SwiftUI

/// トーンカーブなど、色の細かい補正。
struct ColorPanel: View {
    enum Page: String, CaseIterable, Identifiable {
        case curves = "カーブ", levels = "レベル", hues = "色ごと", balance = "カラーバランス", selective = "特定の色", gradient = "グラデーション"
        var id: Self { self }
    }
    private enum Tone: String, CaseIterable, Identifiable {
        case shadows = "暗い部分", midtones = "中間", highlights = "明るい部分"
        var id: Self { self }
        var path: WritableKeyPath<ColorBalance, ColorBalance.Shift> { switch self { case .shadows: \.shadows; case .midtones: \.midtones; case .highlights: \.highlights } }
    }

    @Bindable var model: StickerEditorModel
    @State private var channel = ToneCurves.Channel.master
    @State private var hue = HueBand.red
    @State private var tone = Tone.midtones
    @State private var range = ColorRange.red

    var body: some View {
        let value = model.adjustments
        VStack(alignment: .leading, spacing: DS.Space.s) {
            ChipRow { ForEach(Page.allCases) { Toggle($0.rawValue, isOn: $model.colorPage.matches($0)) } }
            switch model.colorPage {
            case .curves: curves(value.curves)
            case .levels:
                ParameterDeck(parameters: [
                    .init(title: "黒い点", value: value.levels.black, range: 0...0.9, neutral: 0),
                    .init(title: "中間", value: value.levels.gamma, range: 0.2...4, neutral: 1, unit: .times),
                    .init(title: "白い点", value: value.levels.white, range: 0.1...1, neutral: 1),
                    .init(title: "出力の黒", value: value.levels.outputBlack, range: 0...1, neutral: 0),
                    .init(title: "出力の白", value: value.levels.outputWhite, range: 0...1, neutral: 1),
                ], onCommit: model.commit)
            case .hues:
                ChipRow { ForEach(HueBand.allCases) { Toggle($0.displayName, isOn: $hue.matches($0)) } }
                ParameterDeck(parameters: [
                    .init(title: "色相", value: value.hues[hue.rawValue].hue, range: -1...1, neutral: 0),
                    .init(title: "彩度", value: value.hues[hue.rawValue].saturation, range: -1...1, neutral: 0),
                    .init(title: "明るさ", value: value.hues[hue.rawValue].lightness, range: -1...1, neutral: 0),
                ], onCommit: model.commit)
            case .balance:
                Picker("補正する部分", selection: $tone) { ForEach(Tone.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                let shift = value.balance[dynamicMember: tone.path]
                ParameterDeck(parameters: [
                    .init(title: "シアン↔赤", value: shift.red, range: -1...1, neutral: 0),
                    .init(title: "マゼンタ↔緑", value: shift.green, range: -1...1, neutral: 0),
                    .init(title: "黄↔青", value: shift.blue, range: -1...1, neutral: 0),
                ], onCommit: model.commit)
            case .selective:
                ChipRow { ForEach(ColorRange.allCases) { Toggle($0.displayName, isOn: $range.matches($0)) } }
                let ink = value.selective[range.rawValue]
                ParameterDeck(parameters: [
                    .init(title: "シアン", value: ink.cyan, range: -1...1, neutral: 0),
                    .init(title: "マゼンタ", value: ink.magenta, range: -1...1, neutral: 0),
                    .init(title: "黄", value: ink.yellow, range: -1...1, neutral: 0),
                    .init(title: "黒", value: ink.black, range: -1...1, neutral: 0),
                ], onCommit: model.commit)
            case .gradient:
                Toggle("明るさに合わせて色を付ける", isOn: value.gradientMap.isEnabled).font(.subheadline)
                if value.wrappedValue.gradientMap.isEnabled {
                    ColorRow(title: "暗い部分の色", color: value.gradientMap.dark)
                    ColorRow(title: "明るい部分の色", color: value.gradientMap.light)
                    ParameterDeck(parameters: [.init(title: "強さ", value: value.gradientMap.amount, range: 0...1)], onCommit: model.commit)
                }
            }
        }
    }

    @ViewBuilder private func curves(_ curves: Binding<ToneCurves>) -> some View {
        let points = Binding(get: { curves.wrappedValue[channel] }, set: { curves.wrappedValue[channel] = $0 })
        HStack {
            Picker("カーブの色", selection: $channel) { ForEach(ToneCurves.Channel.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            Menu("カーブの形", systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
                Button("はっきりさせる") { set(points, [(0, 0), (0.25, 0.17), (0.75, 0.83), (1, 1)]) }
                Button("やわらかくする") { set(points, [(0, 0.08), (0.25, 0.3), (0.75, 0.72), (1, 0.94)]) }
                Button("明るくする") { set(points, [(0, 0), (0.5, 0.62), (1, 1)]) }
                Button("暗くする") { set(points, [(0, 0), (0.5, 0.38), (1, 1)]) }
                Button("明暗を反転") { set(points, [(0, 1), (1, 0)]) }
            }
            .labelStyle(.iconOnly).frame(minWidth: DS.Size.touch, minHeight: DS.Size.touch)
        }
        CurveEditor(points: points, color: [.master: .primary, .red: .red, .green: .green, .blue: .blue][channel] ?? .primary, onCommit: model.commit).frame(height: 128)
    }

    private func set(_ points: Binding<[CGPoint]>, _ values: [(Double, Double)]) {
        model.commit()
        points.wrappedValue = values.map { CGPoint(x: $0.0, y: $0.1) }
        model.commit()
    }
}

/// 横が元の明るさ、縦が変えたあとの明るさ。
private struct CurveEditor: View {
    @Binding var points: [CGPoint]
    let color: Color
    let onCommit: () -> Void
    @State private var active: Int?
    /// 端の点が欠けないようにする余白。
    private static let inset: CGFloat = 9

    var body: some View {
        GeometryReader { proxy in
            let size = CGSize(width: proxy.size.width - Self.inset * 2, height: proxy.size.height - Self.inset * 2)
            let place = { (p: CGPoint) in CGPoint(x: p.x * size.width, y: (1 - p.y) * size.height) }
            ZStack {
                Path { path in
                    for i in 1..<4 {
                        let t = CGFloat(i) / 4
                        path.move(to: CGPoint(x: t * size.width, y: 0)); path.addLine(to: CGPoint(x: t * size.width, y: size.height))
                        path.move(to: CGPoint(x: 0, y: t * size.height)); path.addLine(to: CGPoint(x: size.width, y: t * size.height))
                    }
                }
                .stroke(.primary.opacity(0.15))
                Path { path in
                    let table = ColorScience.table(points)
                    path.addLines(table.enumerated().map { place(CGPoint(x: CGFloat($0.offset) / CGFloat(table.count - 1), y: CGFloat($0.element))) })
                }
                .stroke(color, lineWidth: 2)
                ForEach(points.indices, id: \.self) { index in
                    Circle().fill(index == active ? DS.Palette.active : .primary).frame(width: 14, height: 14).position(place(points[index]))
                }
            }
            .contentShape(.rect)
            .highPriorityGesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let raw = CGPoint(x: value.location.x / size.width, y: 1 - value.location.y / size.height)
                    if active == nil { active = grab(CGPoint(x: value.startLocation.x / size.width, y: 1 - value.startLocation.y / size.height), size) }
                    guard let active, points.indices.contains(active) else { return }
                    let isEnd = active == 0 || active == points.count - 1
                    if !isEnd, !(-0.18...1.18).contains(raw.y) {
                        points.remove(at: active)
                        self.active = -1 // 指を離すまで、ほかの点をつかまない。
                        return
                    }
                    let low = active == 0 ? 0 : points[active - 1].x + 0.02, high = active == points.count - 1 ? 1 : points[active + 1].x - 0.02
                    points[active] = CGPoint(x: min(high, max(low, raw.x)), y: min(1, max(0, raw.y)))
                }
                .onEnded { _ in active = nil; onCommit() })
            .padding(Self.inset)
            .glassEffect(.regular, in: .rect(cornerRadius: DS.Radius.medium))
        }
        .accessibilityElement().accessibilityLabel("トーンカーブ").accessibilityValue("点は\(points.count)個。形は「カーブの形」からも選べます。")
    }

    /// 近くの点をつかむ。なければ、その位置に点を足す。
    private func grab(_ point: CGPoint, _ size: CGSize) -> Int {
        let near = points.indices.min { distance(points[$0], point, size) < distance(points[$1], point, size) } ?? 0
        if distance(points[near], point, size) < 26 { return near }
        let index = points.firstIndex { $0.x > point.x } ?? points.count
        guard points.count < 10, index > 0, index < points.count, point.x - points[index - 1].x > 0.03, points[index].x - point.x > 0.03 else { return near }
        points.insert(point, at: index)
        return index
    }

    private func distance(_ a: CGPoint, _ b: CGPoint, _ size: CGSize) -> CGFloat { hypot((a.x - b.x) * size.width, (a.y - b.y) * size.height) }
}
