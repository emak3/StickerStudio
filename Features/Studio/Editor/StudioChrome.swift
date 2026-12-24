import SwiftUI

/// 下から出るシートの高さ。
enum StudioSheet {
    /// タブバーだけを残して、しまった状態。
    static let collapsed = PresentationDetent.height(92)
    static let half = PresentationDetent.fraction(halfRatio)
    static let tall = PresentationDetent.fraction(0.75)
    static let halfRatio = 0.46
}

/// ツールのタブと、その設定。縦向きでは標準のシートに、横向きでは画面の右に置く。
struct StudioPanel<Content: View>: View {
    @Bindable var model: StickerEditorModel
    /// 横向きでは高さが足りないため、タブバーの代わりに上で切り替える。
    var usesTabBar = true
    /// タブを押したときに、しまってあるシートを引き上げる。
    var onOpen: () -> Void = {}
    @ViewBuilder let content: (EditorTool) -> Content
    @State private var height: CGFloat = 400

    private var group: Binding<StudioTool> { Binding(get: { model.tool.group }, set: { model.open($0); onOpen() }) }

    var body: some View {
        Group {
            if usesTabBar {
                TabView(selection: group) {
                    ForEach(StudioTool.allCases) { group in
                        Tab(group.title, systemImage: group.symbolName, value: group) {
                            page(model.tool.group == group ? model.tool : group.members[0])
                                .opacity(min(1, max(0, (height - 110) / 90))) // しまう途中で、中身をタブバーの後ろへ消す。
                        }
                    }
                }
                .tabBarMinimizeBehavior(.never)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            } else { page(model.tool) }
        }
        .disabled(!model.isLoaded || model.activity != nil)
    }

    private func page(_ tool: EditorTool) -> some View {
        VStack(spacing: 0) {
            if !usesTabBar {
                Picker("ツール", selection: group) { ForEach(StudioTool.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                    .padding(.horizontal, DS.Space.s).padding(.top, DS.Space.m)
            }
            header(tool).buttonStyle(StudioButtonStyle())
                .frame(minHeight: DS.Size.touch).padding(.top, usesTabBar ? DS.Space.l : DS.Space.m).padding(.bottom, DS.Space.xs)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            content(tool).id(tool).transition(.opacity)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(ClearTabBackground())
        .animation(DS.Motion.quick, value: tool)
    }

    /// 左に切り替え、右にその設定全体への操作を置く。形を決める操作の間は、キャンセルと完了だけにする。
    @ViewBuilder private func header(_ tool: EditorTool) -> some View {
        if tool.needsConfirmation {
            ZStack {
                Text(tool.title).font(.headline).accessibilityAddTraits(.isHeader)
                HStack {
                    Button("キャンセル") { model.finishSession(cancels: true) }
                    Spacer()
                    Button { model.finishSession(cancels: false) } label: { Text("完了").foregroundStyle(DS.Palette.active) }
                }
            }
            .padding(.horizontal, DS.Space.l)
        } else {
            let members = model.members(of: tool.group)
            HStack(spacing: DS.Space.s) {
                if members.count > 1 {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal) {
                            HStack(spacing: DS.Space.s) {
                                ForEach(members) { member in Toggle(member.title, isOn: Binding(get: { tool == member }, set: { _ in model.use(member) })).id(member) }
                            }
                            .toggleStyle(.chip).padding(.vertical, DS.Space.s) // ガラスの縁が、スクロールの枠で切れないようにする。
                        }
                        .fadesTrailingEdge().padding(.vertical, -DS.Space.s)
                        .contentMargins(.leading, DS.Space.l, for: .scrollContent).scrollIndicators(.hidden)
                        .onChange(of: tool, initial: true) { _, tool in withAnimation(DS.Motion.quick) { proxy.scrollTo(tool) } }
                    }
                } else {
                    Text(tool == .layers ? tool.group.title : tool.title).font(.title3.bold()).lineLimit(1).padding(.leading, DS.Space.l).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                }
                Group {
                    if tool == .layers { AddMenu(model: model) } else if tool.hasReset {
                        Button("リセット") { withAnimation(DS.Motion.quick) { model.resetTool() } }.disabled(!model.canReset)
                            .accessibilityHint("\(tool.title)の設定を初期値に戻します")
                    }
                }
                .padding(.trailing, DS.Space.l)
            }
        }
    }
}

/// タブの標準の背景は不透明なので外し、シートのガラスを見せる。
private struct ClearTabBackground: UIViewRepresentable {
    final class Probe: UIView {
        override func didMoveToWindow() { super.didMoveToWindow(); clear() }
        override func layoutSubviews() { super.layoutSubviews(); clear() }

        private func clear() {
            var responder: UIResponder? = self
            while let current = responder {
                if let controller = current as? UIViewController { controller.viewIfLoaded?.backgroundColor = .clear }
                if current is UITabBarController { return }
                responder = current.next
            }
        }
    }

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        return probe
    }

    func updateUIView(_ view: Probe, context: Context) { view.setNeedsLayout() }
}

/// 選んでいるものの、よく使う操作。画像の上に浮かせる。
struct SelectionBar: View {
    let model: StickerEditorModel
    let layer: StickerLayer

    var body: some View {
        HStack(spacing: 0) {
            if layer.text != nil, !layer.isLocked {
                Button { model.editText() } label: { name("文字を編集") }
            } else if model.canSwap(layer) {
                Menu { SwapButtons(model: model, layer: layer) } label: { name("画像を変更") }.menuOrder(.fixed)
            }
            if layer.isLocked { button(.lock) } else {
                if !layer.isSubject {
                    button(.duplicate)
                    button(.delete)
                }
            }
            Menu { LayerMenu(model: model, layer: layer, hidden: shown) } label: { StudioIcon(title: "\(layer.title)のその他の操作", symbol: "ellipsis") }
        }
        .buttonStyle(.plain).tint(.primary).glassEffect(.regular.interactive(), in: .capsule)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// 隣のボタンか、下のパネルに出ているもの。
    private var shown: [LayerAction] { (layer.isLocked ? [.lock] : [.duplicate, .delete]) + (model.tool == .canvas ? [.flip] : []) }

    private func name(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).padding(.leading, DS.Space.l).padding(.trailing, DS.Space.s).frame(minHeight: DS.Size.touch).contentShape(.rect)
    }

    private func button(_ action: LayerAction) -> some View {
        Button { withAnimation(DS.Motion.panel) { action.perform(layer, model) } } label: { StudioIcon(title: action.title(layer), symbol: action.symbol(layer)) }
    }
}
