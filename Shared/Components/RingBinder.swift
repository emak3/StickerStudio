import SwiftUI

extension EnvironmentValues {
    /// 見えているページか。重なって見えないページでは、スタンプを動かさない。
    @Entry var isPageVisible = true
}

/// リングで綴じた手帳。紙は、リングの中心を軸に回る。
///
/// どの画面でも見開きの手帳で、右の紙が180度回って左に重なる。縦向きでは左のページが画面の端で切れて見え、紙の裏には何も貼らない。
/// 重なりは下から、机、表紙、束ねた紙と付箋、開いているページ、回っている紙、リング。付箋は1枚ずつの紙に貼ってあり、紙と一緒に回る。
struct RingBinder<Page: View, Cover: View>: View {
    let frame: BinderFrame
    /// 左のページにもスタンプを貼るか。
    let isSpread: Bool
    let count: Int
    /// 表紙と裏表紙の色のもとにする画像。
    let tone: URL
    /// 閉じた表紙が開くところから見せる。
    let opensCover: Bool
    /// 中身のほかに束ねておく、白い紙の枚数。
    var spare = 0
    /// 付箋を並べ始める高さ。紙の上端から測る。
    var tabTop: CGFloat = 0
    @Binding var index: Int
    @ViewBuilder let page: (Int) -> Page
    @ViewBuilder let cover: Cover

    /// 回っている紙の、手前と奥。見開きは2ページで1つと数える。
    @State private var lower = 0
    @State private var upper = 0
    @State private var turn = BinderTurn()
    @State private var isTurning = false
    @State private var target = 0
    @State private var turnID = 0
    @State private var isOpened = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var unit: Int { isSpread ? 2 : 1 }
    private var leaves: Int { max(1, count / unit) }
    /// 表紙がまだ開ききっていないか。
    private var isOpening: Bool { opensCover && !isOpened && !reduceMotion }
    private var coverMove: BinderTurn.Move { isOpening ? .cover : .open }

    var body: some View {
        ZStack(alignment: .topLeading) {
            boards
            stacks
            ForEach(mounted, id: \.self) { leaf($0) }
            looseTabs
            shades.zIndex(2)
            wires(.still).zIndex(2.5)
            if !isSpread {
                PageBack(rings: frame.rings).modifier(hinge(coverMove, .back, frame.leftLeaf)).zIndex(1)
                PageBack(rings: frame.rings).background(alignment: .topLeading) { sheetTabs(isLeft: true) }.modifier(hinge(.page, .back, frame.leftLeaf)).zIndex(3)
            }
            // 紙の穴から出て、軸の反対側へ渡る部分は、紙より手前に見える。
            wires(isOpening ? .cover : .page).zIndex(6)
            if isOpening { cover.modifier(hinge(.cover, .front, frame.right)).zIndex(5) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(.rect)
        .gesture(PagePan(canTurn: { $0 ? current < leaves - 1 : current > 0 }, onBegan: { begin(forward: $0) }, onChanged: drag, onEnded: release))
        .accessibilityElement(children: .contain)
        .accessibilityScrollAction { edge in
            if edge == .trailing, current < leaves - 1 { index = (current + 1) * unit } else if edge == .leading, current > 0 { index = (current - 1) * unit }
        }
        .onAppear {
            settle(index / unit)
            if opensCover, turn.cover == 0 { withAnimation(.smooth(duration: 0.8).delay(0.25)) { turn.cover = 1 } completion: { isOpened = true } }
        }
        .onChange(of: index / unit) { _, leaf in if leaf != target { jump(to: leaf) } }
        // スタンプが増減してページが変わったとき。
        .onChange(of: leaves) { if !isTurning { settle(index / unit) } }
    }

    // MARK: 重なり

    private var current: Int { min(target, leaves - 1) }

    private var mounted: [Int] {
        Set([lower, upper, isTurning ? lower : max(0, current - 1)]).filter { $0 < leaves }.sorted().flatMap { leaf in (0..<unit).map { leaf * unit + $0 } }.filter { $0 < count }
    }

    @ViewBuilder private func leaf(_ number: Int) -> some View {
        let leaf = number / unit, isLeft = isSpread && number.isMultiple(of: 2), isSheet = isLeft ? leaf == upper && upper != lower : leaf == lower
        let isShown = leaf == lower || leaf == upper
        page(number).environment(\.isPageVisible, isTurning ? isShown : leaf == current)
            .background(alignment: isLeft ? .topLeading : .topTrailing) { if isSheet { sheetTabs(isLeft: isLeft) } }
            // 開いている左のページは、表紙と一緒に開く。
            .modifier(hinge(isSheet ? .page : isLeft ? coverMove : .still, isLeft ? .back : .front, isLeft ? frame.leftLeaf : frame.leaf))
            .opacity(isShown ? 1 : 0).allowsHitTesting(isShown && !isTurning && leaf == current).accessibilityHidden(leaf != current)
            .zIndex(isSheet ? 3 : 1)
    }

    private func hinge(_ move: BinderTurn.Move, _ face: Hinge.Face, _ rect: CGRect) -> TurnHinge { TurnHinge(turn: turn, move: move, face: face, rect: rect, axis: frame.axis) }

    @ViewBuilder private var boards: some View {
        CoverBoard(tone: tone, form: .openRight).shadow(color: .black.opacity(0.22), radius: 10, y: 5).flattened(margin: 24).frame(width: frame.right.width, height: frame.right.height).offset(x: frame.right.minX, y: frame.right.minY)
        CoverBoard(tone: tone, form: .openLeft).shadow(color: .black.opacity(0.22), radius: 10, y: 5).flattened(margin: 24).modifier(hinge(coverMove, .back, frame.left))
    }

    /// 残りの紙の束。めくるほど右が薄く、左が厚くなる。
    @ViewBuilder private var stacks: some View {
        ForEach((0..<min(3, leaves - 1 - current + spare)).reversed(), id: \.self) { sheet($0, frame.leaf, 1) }
        ForEach((0..<min(3, current)).reversed(), id: \.self) { sheet($0, frame.leftLeaf, -1) }
    }

    private func sheet(_ depth: Int, _ rect: CGRect, _ side: CGFloat) -> some View {
        let shift = CGFloat(depth + 1) * 1.3
        return LeafShape(isLeft: side < 0).fill(Paper.underLeaf).shadow(color: .black.opacity(0.3), radius: 0.4, y: 0.4).frame(width: rect.width, height: rect.height).offset(x: rect.minX + shift * side, y: rect.minY + shift)
    }

    // MARK: 付箋

    /// 付箋を貼る紙。紙が多いときは、間を空けて貼る。
    private var tabbed: (leaves: [Int], pitch: CGFloat) {
        guard leaves > 1 else { return ([], 0) }
        let height = frame.leaf.height - tabTop - 20, room = max(1, Int(height / 40)), numbers = Array(stride(from: 0, to: leaves, by: (leaves + room - 1) / room))
        return (numbers, min(50, height / CGFloat(numbers.count)))
    }

    /// 回る紙に貼った付箋。離れたページへ移るときは、間の紙の分も一緒に回る。
    private func sheetTabs(isLeft: Bool) -> some View {
        ZStack(alignment: isLeft ? .topLeading : .topTrailing) {
            ForEach(tabbed.leaves.filter { $0 >= lower && $0 < max(upper, lower + 1) }, id: \.self) { tab($0, isLeft: isLeft) }
        }
    }

    /// 回っていない紙の付箋。めくる前は右、めくったあとは左に出る。縦向きの左側は画面の外なので描かない。
    private var looseTabs: some View {
        ForEach(tabbed.leaves.filter { $0 > lower && $0 >= upper || $0 < lower && isSpread }, id: \.self) { leaf in
            let isLeft = leaf < lower, rect = isLeft ? frame.leftLeaf : frame.leaf
            tab(leaf, isLeft: isLeft).frame(width: rect.width, height: rect.height, alignment: isLeft ? .topLeading : .topTrailing).offset(x: rect.minX, y: rect.minY)
                .opacity(isLeft && isOpening ? 0 : 1).zIndex(0.5)
        }
    }

    private func tab(_ leaf: Int, isLeft: Bool) -> some View {
        let tabbed = tabbed, slot = tabbed.leaves.firstIndex(of: leaf) ?? 0
        return PageTab(number: leaf + 1, isLeft: isLeft, isCurrent: leaf == current, height: tabbed.pitch - 6) { index = leaf * unit }
            .accessibilityLabel(isSpread ? "見開き\(leaf + 1)" : "\(leaf + 1)ページ")
            .offset(x: (isLeft ? -1 : 1) * PageTab.reach, y: tabTop + tabbed.pitch * CGFloat(slot))
    }

    /// 回っている紙が、下のページに落とす影。
    @ViewBuilder private var shades: some View {
        if isTurning {
            TurnShade(turn: turn, isLeft: false).frame(width: frame.leaf.width, height: frame.leaf.height).offset(x: frame.leaf.minX, y: frame.leaf.minY)
            TurnShade(turn: turn, isLeft: true).frame(width: frame.leaf.width, height: frame.leaf.height).offset(x: frame.leftLeaf.minX, y: frame.leaf.minY)
        }
    }

    private func wires(_ move: BinderTurn.Move) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(frame.rings, id: \.self) { y in RingWire(length: frame.ringRadius * 2 + 4).offset(x: 6, y: y) }
        }
        .frame(width: frame.ringRadius * 2 + 16, height: frame.leaf.height, alignment: .topLeading)
        .flattened(margin: 8)
        .modifier(TurnMask(turn: turn, move: move, radius: frame.ringRadius))
        .offset(x: frame.axis - frame.ringRadius - 8, y: frame.leaf.minY - 3)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    // MARK: めくる

    private func settle(_ leaf: Int) {
        turnID += 1
        let leaf = max(0, min(leaf, leaves - 1))
        (target, lower, upper, isTurning) = (leaf, leaf, min(leaf + 1, leaves - 1), false)
        turn.page = 0
    }

    private func begin(forward: Bool) {
        settle(target)
        guard !reduceMotion else { return }
        if forward { upper = target + 1 } else { (lower, upper) = (target - 1, target); turn.page = 1 }
        isTurning = true
    }

    /// 紙の端が指について来るように、指の動きを角度に直す。
    private func drag(_ distance: CGFloat, forward: Bool) {
        guard isTurning else { return }
        let reach = Double(distance / frame.leaf.width) * (isSpread ? 1.25 : 2), cosine = forward ? 1 + min(0, reach) : -1 + max(0, reach)
        withAnimation(.interactiveSpring(response: 0.16, dampingFraction: 0.9)) { turn.page = acos(max(-1, min(1, cosine))) / .pi }
    }

    private func release(_ distance: CGFloat, velocity: CGFloat, forward: Bool) {
        let projected = distance + velocity * 0.18, isDone = forward ? projected < -frame.leaf.width * 0.3 : projected > frame.leaf.width * 0.3, leaf = target + (isDone ? (forward ? 1 : -1) : 0)
        guard isTurning else {
            if isDone { withAnimation(.easeInOut(duration: 0.2)) { settle(leaf) }; index = leaf * unit }
            return
        }
        target = leaf
        if isDone { index = leaf * unit }
        finish(leaf)
    }

    private func jump(to leaf: Int) {
        guard !reduceMotion else { return withAnimation(.easeInOut(duration: 0.2)) { settle(leaf) } }
        let from = current
        settle(from)
        guard leaf != from, leaf < leaves else { return settle(leaf) }
        (lower, upper, target, isTurning) = (min(from, leaf), max(from, leaf), leaf, true)
        turn.page = leaf > from ? 0 : 1
        let id = turnID
        Task { // めくる前の形を一度描いてから動かす。
            try? await Task.sleep(for: .milliseconds(30))
            if id == turnID { finish(leaf) }
        }
    }

    private func finish(_ leaf: Int) {
        let id = turnID
        withAnimation(.smooth(duration: 0.5)) { turn.page = leaf == lower ? 0 : 1 } completion: { if id == turnID { settle(leaf) } }
    }
}

/// 紙の端の裏に貼った、透明なフィルムの付箋。根もとは必ず紙に隠れるので、めくっても見える幅が変わらない。
struct PageTab: View {
    /// 紙に隠れる幅と、表紙の外に出る幅。
    static let base: CGFloat = 10, tip: CGFloat = 29
    /// 紙の端から付箋の先まで。
    static let reach = BinderFrame.rim + tip
    let number: Int
    let isLeft: Bool
    let isCurrent: Bool
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("\(number)").font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(isCurrent ? Color.primary : DS.Palette.captionOnTone).minimumScaleFactor(0.7)
                .frame(width: Self.tip, height: height).padding(isLeft ? .trailing : .leading, Self.base + BinderFrame.rim)
                .pressable(.rect(cornerRadii: isLeft ? RectangleCornerRadii(topLeading: 11, bottomLeading: 11, bottomTrailing: 2, topTrailing: 2) : RectangleCornerRadii(topLeading: 2, bottomLeading: 2, bottomTrailing: 11, topTrailing: 11)), tint: isCurrent ? Paper.leaf : nil).contentShape(.rect)
        }
        .buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.xxLarge).accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// めくり具合。指の動きに合わせて何度も変わるので、手帳の本体ではなく、回る部品だけが読む。
@Observable @MainActor final class BinderTurn {
    enum Move {
        /// めくっている紙、開いている途中の表紙。
        case page, cover
        /// 動かない右側、開ききった左側。
        case still, open
    }
    /// 0で右、1でめくり終わり。
    var page = 0.0
    var cover = 0.0

    func angle(_ move: Move) -> Double {
        switch move { case .page: page * 180; case .cover: cover * 180; case .still: 0; case .open: 180 }
    }
}

private struct TurnHinge: ViewModifier {
    let turn: BinderTurn
    let move: BinderTurn.Move
    let face: Hinge.Face
    let rect: CGRect
    let axis: CGFloat
    func body(content: Content) -> some View { content.modifier(Hinge(angle: turn.angle(move), face: face, rect: rect, axis: axis)) }
}

private struct TurnShade: View {
    let turn: BinderTurn
    let isLeft: Bool
    var body: some View { LeafShade(angle: turn.angle(.page), isLeft: isLeft) }
}

private struct TurnMask: ViewModifier {
    let turn: BinderTurn
    let move: BinderTurn.Move
    let radius: CGFloat
    func body(content: Content) -> some View { content.modifier(WireMask(angle: turn.angle(move), radius: radius)) }
}

/// リングの軸で回る面。表は90度まで、裏は90度を過ぎてから見える。
private struct Hinge: ViewModifier, Animatable {
    enum Face { case front, back }
    nonisolated var angle: Double
    let face: Face
    let rect: CGRect
    let axis: CGFloat
    nonisolated var animatableData: Double { get { angle } set { angle = newValue } }

    func body(content: Content) -> some View {
        let isVisible = (angle < 90) == (face == .front)
        content.frame(width: rect.width, height: rect.height)
            // 立ち上がるほど、光が当たらなくなる。
            .overlay { Color.black.opacity(0.13 * abs(sin(angle * .pi / 180))).clipShape(LeafShape(isLeft: face == .back)).allowsHitTesting(false) }
            .rotation3DEffect(.degrees(face == .front ? -angle : 180 - angle), axis: (x: 0, y: 1, z: 0), anchor: UnitPoint(x: (axis - rect.minX) / rect.width, y: 0.5), perspective: 0.15)
            .offset(x: rect.minX, y: rect.minY)
            .opacity(isVisible ? 1 : 0)
            // 表と裏は一瞬で入れ替える。溶け合わせると、下のページが透ける。
            .transaction { $0.animation = nil }
    }
}

/// 回っている紙が、下のページに落とす影。
private struct LeafShade: View, Animatable {
    nonisolated var angle: Double
    let isLeft: Bool
    nonisolated var animatableData: Double { get { angle } set { angle = newValue } }

    var body: some View {
        let depth = max(0, cos(angle * .pi / 180) * (isLeft ? -1 : 1))
        LinearGradient(colors: [.black.opacity(0.34), .black.opacity(0.08)], startPoint: isLeft ? .trailing : .leading, endPoint: isLeft ? .leading : .trailing).clipShape(LeafShape(isLeft: isLeft)).opacity(depth).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// 回っている紙に隠れるところで、リングを切る。
private struct WireMask: ViewModifier, Animatable {
    nonisolated var angle: Double
    let radius: CGFloat
    nonisolated var animatableData: Double { get { angle } set { angle = newValue } }

    func body(content: Content) -> some View {
        let hole = radius * cos(angle * .pi / 180) + radius + 8, width = radius * 2 + 16
        content.mask(alignment: .topLeading) { Rectangle().frame(width: angle < 90 ? hole + 3 : width - hole + 3).offset(x: angle < 90 ? 0 : hole - 3) }
            .transaction { $0.animation = nil }
    }
}

/// 横に払ったときだけ始まる、ページをめくる操作。縦の動きや、最初のページで「戻る」操作はじゃましない。
private struct PagePan: UIGestureRecognizerRepresentable {
    let canTurn: (_ forward: Bool) -> Bool
    let onBegan: (_ forward: Bool) -> Void
    let onChanged: (CGFloat, _ forward: Bool) -> Void
    let onEnded: (CGFloat, _ velocity: CGFloat, _ forward: Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        context.coordinator.canTurn = canTurn
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) { context.coordinator.canTurn = canTurn }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let distance = pan.translation(in: pan.view).x, forward = context.coordinator.isForward
        switch pan.state {
        case .began: onBegan(forward)
        case .changed: onChanged(distance, forward)
        case .ended: onEnded(distance, pan.velocity(in: pan.view).x, forward)
        case .cancelled, .failed: onEnded(0, 0, forward)
        default: break
        }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var canTurn: (Bool) -> Bool = { _ in false }
        private(set) var isForward = true

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            guard abs(velocity.x) > abs(velocity.y) else { return false }
            isForward = velocity.x < 0
            return canTurn(isForward)
        }

        /// 画面のどこからでも戻れる操作は、ページをめくれないときだけ始める。
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            var responder: UIResponder? = recognizer.view
            while let next = responder, !(next is UINavigationController) { responder = next.next }
            return (responder as? UINavigationController)?.interactiveContentPopGestureRecognizer === other
        }
    }
}
