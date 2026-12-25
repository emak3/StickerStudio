import SwiftUI

/// スタンプを重ねて貼った絵。カードと、広げた画面の上部で同じものを使い、つながって見えるようにする。
struct StickerCollage: View {
    let collection: StickerCollection
    let main: StickerTemplate
    /// 見えたときに、1枚ずつ貼られるように現れるか。
    var isLanding = false
    /// 主役の動きを、休まずに再生するか。カードでは、ときどき動かす。
    var isPlaying = false
    @State private var isOnScreen = true
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.isPageVisible) private var isPageVisible

    /// 主役のまわりの位置と、傾きと、奥行き。端に少しかかるように置く。
    private static let places: [(x: Double, y: Double, size: Double, angle: Double, depth: Double)] = [
        (0.12, 0.13, 0.34, -16, 0.5), (0.90, 0.11, 0.36, 14, 0.6), (0.98, 0.45, 0.30, 20, 0.35), (0.01, 0.46, 0.31, -10, 0.4), (0.52, 0.03, 0.25, 6, 0.25)]

    private var isLow: Bool { verticalSizeClass == .compact && !typeSize.isAccessibilitySize }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height * (isLow ? 0.76 : 1)) // 低いカードでは、題名の分だけ絵を小さくする。
            ZStack {
                ForEach(Array(zip(Self.places, collection.companions).enumerated()), id: \.offset) { index, item in
                    CollageSticker(template: item.1, depth: item.0.depth, order: index, isLanding: isLanding, isVisible: isPageVisible)
                        .frame(width: side * item.0.size, height: side * item.0.size)
                        .rotationEffect(.degrees(item.0.angle))
                        .position(x: proxy.size.width * item.0.x, y: proxy.size.height * item.0.y)
                }
                CollageSticker(template: main, depth: 1, order: Self.places.count, isLanding: isLanding, isVisible: isPageVisible, playback: !(isOnScreen && isPageVisible) ? .none : isPlaying ? .always : .sometimes, side: 1_024)
                    .frame(width: side * 0.84, height: side * 0.84)
                    .id(main.id + main.art.rawValue)
                    .transition(.scale(scale: 1.25).combined(with: .opacity))
                    .position(x: proxy.size.width * 0.5, y: proxy.size.height * 0.41)
            }
        }
        .onScrollVisibilityChange(threshold: 0.2) { isOnScreen = $0 }
        .accessibilityHidden(true)
    }
}

extension StickerTemplate {
    /// 言葉のない、縁取りだけのスタンプ。
    static func plain(_ art: SampleArt) -> StickerTemplate {
        StickerTemplate(id: "plain", name: art.displayName, category: .minimal, art: art, backdrop: .white) { $0.outline = OutlineSettings(isEnabled: true, color: .white, width: 0.034) }
    }
}

private struct CollageSticker: View {
    enum Playback { case none, sometimes, always }

    let template: StickerTemplate
    /// 1が手前。手前ほど大きくずれる。
    let depth: Double
    let order: Int
    let isLanding: Bool
    let isVisible: Bool
    var playback = Playback.none
    var side = 512
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityPlayAnimatedImages) private var playsAnimatedImages
    @Environment(FaceStore.self) private var faces
    @State private var image: CGImage?
    @State private var hasLanded = false

    var body: some View {
        let look = faces.look, shown = image ?? TemplatePreviews.cached(template, look: look, side: side), isDown = !isLanding || reduceMotion || hasLanded, still = reduceMotion
        TiltingImage(image: shown, reach: reduceMotion ? 0 : 5 + 13 * depth, loop: loop)
        .scaleEffect(isDown ? 1 : 1.55).rotationEffect(.degrees(isDown ? 0 : 18)).opacity(isDown && shown != nil ? 1 : 0)
        // 手前のものほど速く流れ、重なりに奥行きが出る。
        .visualEffect { content, proxy in
            let frame = proxy.frame(in: .scrollView(axis: .vertical)), middle = proxy.bounds(of: .scrollView(axis: .vertical)).map { $0.height / 2 }
            return content.offset(y: still || middle == nil ? 0 : max(-1, min(1, (frame.midY - (middle ?? 0) * 0.7) / 600)) * 34 * (depth - 0.4))
        }
        .task(id: [template.id, template.art.rawValue, template.pose == nil ? "" : look.key] + template.texts) { if let new = await TemplatePreviews.image(template, look: look, side: side), !Task.isCancelled { image = new } }
        .onChange(of: isVisible && shown != nil, initial: true) { _, isReady in
            guard isReady, !hasLanded else { return }
            withAnimation(.spring(duration: 0.55, bounce: 0.32).delay(Double(order) * 0.055)) { hasLanded = true }
        }
    }

    private var plays: Bool { template.motion != nil && playback != .none && !reduceMotion && playsAnimatedImages && Preferences.shared.playsStickers }

    private var loop: MotionLoop? { plays ? template.motion.map { MotionLoop(preset: $0, isResting: playback == .sometimes) } : nil }
}

/// 主役の動きの1周分。先に全部決めて画面の仕組みに任せ、1コマごとの処理をなくす。
private struct MotionLoop: Equatable {
    let preset: MotionPreset
    /// 2周動いて、少し休む。
    let isResting: Bool
    private static let turn = Double(MotionPreset.frameCount) * MotionPreset.delay
    var duration: Double { isResting ? 4.6 : Self.turn }

    var steps: [FrameMotion] {
        let count = Int((duration * 30).rounded())
        return (0...count).map { index in
            let time = Double(index) / Double(count) * duration / Self.turn, place = time - floor(time)
            var strength = 1.0
            if isResting {
                guard time < 2 else { return FrameMotion() }
                // 動き始めと終わりは、なめらかにつなぐ。
                let edge = min(1, min(time, 2 - time) / 0.35)
                strength = edge * edge * (3 - 2 * edge)
            }
            return preset.motion(at: place, step: (place * Double(MotionPreset.frameCount)).rounded(.down), strength: strength)
        }
    }
}

/// iPhoneの傾きに合わせて、わずかにずれる画像。システムの標準の動きを使うので、「視差効果を減らす」にも従う。
private struct TiltingImage: UIViewRepresentable {
    let image: CGImage?
    let reach: Double
    let loop: MotionLoop?

    func makeUIView(context: Context) -> LoopingView {
        let view = LoopingView(), picture = view.picture
        picture.contentMode = .scaleAspectFit
        picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        picture.layer.shadowColor = UIColor.black.cgColor
        (picture.layer.shadowOpacity, picture.layer.shadowRadius, picture.layer.shadowOffset) = (0.24, 9, CGSize(width: 0, height: 6))
        // 影を毎回計算し直さず、スクロールを軽くする。
        (picture.layer.shouldRasterize, picture.layer.rasterizationScale) = (true, 3)
        view.isUserInteractionEnabled = false
        let effects = [("center.x", UIInterpolatingMotionEffect.EffectType.tiltAlongHorizontalAxis), ("center.y", .tiltAlongVerticalAxis)].map { key, type in
            let effect = UIInterpolatingMotionEffect(keyPath: key, type: type)
            (effect.minimumRelativeValue, effect.maximumRelativeValue) = (-reach, reach)
            return effect
        }
        let group = UIMotionEffectGroup()
        group.motionEffects = effects
        if reach > 0 { picture.addMotionEffect(group) }
        return view
    }

    func updateUIView(_ view: LoopingView, context: Context) {
        view.loop = loop
        if view.picture.image?.cgImage !== image { view.picture.image = image.map { UIImage(cgImage: $0) } }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: LoopingView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }

    final class LoopingView: UIView {
        let picture = UIImageView()
        var loop: MotionLoop? { didSet { if loop != oldValue { restart() } } }
        private var width: CGFloat = 0

        override init(frame: CGRect) {
            super.init(frame: frame)
            addSubview(picture)
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            restart()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if bounds.width != width { restart() }
        }

        private func restart() {
            width = bounds.width
            picture.layer.removeAnimation(forKey: "loop")
            guard let loop, window != nil, width > 0 else { return }
            let animation = CAKeyframeAnimation(keyPath: "transform")
            animation.values = loop.steps.map { step in
                NSValue(caTransform3D: CATransform3DMakeAffineTransform(CGAffineTransform(translationX: step.x * width, y: step.y * width).rotated(by: step.rotation * .pi / 180).scaledBy(x: step.scale, y: step.scale)))
            }
            (animation.duration, animation.repeatCount, animation.isRemovedOnCompletion) = (loop.duration, .infinity, false)
            // 時刻から決まる位置で始めるので、カードを広げても動きがつながる。
            animation.beginTime = picture.layer.convertTime(CACurrentMediaTime(), from: nil) - Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: loop.duration)
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            picture.layer.add(animation, forKey: "loop")
        }
    }
}
