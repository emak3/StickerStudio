import CoreGraphics
import Foundation

extension PartMotion {
    /// 動きを付けたときのコマ数。現れて、読んで、消えるまでに足りる長さにする。
    static let frameCount = 24
    /// 1文字ずつ動かす数の上限。長い言葉は、何文字かをまとめて動かす。
    static let maxPieces = 12
    /// 指の動きを残す間隔と、記録できる長さ（秒）。
    static let traceInterval = 0.05, longestTrace = 3.0
    /// 指の動きがあるときの、1コマの時間。細かい動きが残るように短くする。
    static let traceDelay = 0.0625
    /// 1文字ずつ動かすとき、最後の文字が最初の文字から遅れる時間。
    static let trail = 0.35

    /// 動きに要る長さ（秒）。
    func length(trails: Bool) -> Double {
        max(usesPreset ? Double(Self.frameCount) * MotionPreset.delay : 0, traced.isEmpty ? 0 : Double(traced.count - 1) * Self.traceInterval + (trails ? Self.trail : 0))
    }

    /// 指で付けた動きの、ある時点での置き方。全体が短いときは、収まるように速める。
    /// - Parameter order: 何番目の文字か。0から1まで。あとの文字ほど、遅れてついてくる。
    private func traced(at time: Double, length: Double, order: Double, trails: Bool) -> FrameMotion {
        guard traced.count > 1 else { return traced.first ?? FrameMotion() }
        let span = Double(traced.count - 1) * Self.traceInterval + (trails ? Self.trail : 0)
        let place = max(0, (time * max(span, length) - order * Self.trail) / Self.traceInterval), index = Int(place)
        return index >= traced.count - 1 ? FrameMotion() : traced[index].mixed(with: traced[index + 1], place - Double(index))
    }

    /// ある時点での、置き方と濃さ。
    struct State: Hashable, Sendable {
        var motion = FrameMotion()
        var opacity = 1.0
        var isResting: Bool { self == State() }
    }

    /// 最初のコマは、すべて見えている状態にする。止めて表示するアプリや、一覧の見本で、空の絵にならないようにするため。
    /// - Parameters:
    ///   - time: 全体を1としたときの、今の時点。
    ///   - length: 全体の秒数。
    ///   - piece: 何番目の文字か。
    func state(at time: Double, length: Double = Double(frameCount) * MotionPreset.delay, piece: Int = 0, of count: Int = 1) -> State {
        guard !isStill else { return State() }
        // 順番は、見えている、消える、現れる、見えている。
        let order = count > 1 ? Double(piece) / Double(count - 1) : 0, t = time - floor(time)
        var state = State()
        if sways {
            let turn = (t * 2 - order * 0.5) * 2 * .pi, settle = count > 1 ? 1 : 0.85
            state.motion.rotation = sin(t * 4 * .pi) * 6 * settle
            if count > 1 { (state.motion.rotation, state.motion.y) = (sin(turn) * 5, (cos(turn) - 1) * 0.012) }
        }
        let leaving = 0.4 + order * 0.12, entering = 0.64 + order * 0.17, gone = leaving + 0.1
        if leaves, t >= leaving, t < entering || !enters, t < 0.94 {
            let done = min(1, (t - leaving) / (gone - leaving))
            // 少しふくらんでから、縮んで消える。
            state.motion.scale = max(0.001, done < 0.35 ? 1 + done * 0.35 : 1.12 * (1 - (done - 0.35) / 0.65))
            state.opacity = done >= 1 ? 0 : 1
        }
        if enters, t >= (leaves ? entering : 0.5) {
            let start = leaves ? entering : 0.5 + order * 0.24, done = min(1, (t - start) / 0.17)
            if done <= 0 { (state.motion.scale, state.opacity) = (0.001, 0) } else if done < 1 {
                // 行きすぎてから戻る。
                let back = done - 1, size = 1 + 2.6 * back * back * back + 1.6 * back * back
                state.motion.scale = max(0.001, size)
                state.motion.y += (1 - min(1, size)) * 0.05
                state.opacity = min(1, done * 4)
            }
        }
        if !traced.isEmpty { state.motion = state.motion.followed(by: traced(at: t, length: length, order: order, trails: count > 1)) }
        return state
    }
}

extension AnimationSettings {
    var hasTrace: Bool { !picture.traced.isEmpty || !text.traced.isEmpty }
    /// 絵と文字の動きに要る長さ（秒）。
    var partLength: Double { max(picture.length(trails: false), text.length(trails: text.isByLetter)) }
}

extension StickerEditDocument {
    /// 再生の速度を変える前の、全体の長さ（秒）。
    var length: Double { frames.reduce(0) { $0 + $1.delay } }

    /// 全体の長さを1としたときの、このコマの時点。
    func time(of frame: UUID) -> Double {
        let total = length
        guard total > 0, let index = frames.firstIndex(where: { $0.id == frame }) else { return 0 }
        return frames[..<index].reduce(0) { $0 + $1.delay } / total
    }

    /// 絵と文字の動きを付ける前の状態。編集している間は、動かない位置で見せる。
    var resting: Self {
        guard animation.movesParts else { return self }
        var copy = self
        (copy.animation.picture, copy.animation.text) = (PartMotion(), PartMotion())
        return copy
    }

    /// 1枚の画像から作った動きで、コマに違う絵がないか。
    var repeatsOnePicture: Bool { frames.allSatisfy { $0.asset == frames[0].asset && $0.assetIndex == frames[0].assetIndex } }

    /// 絵か文字に動きを付ける。止まっているスタンプには、必要な数のコマを足す。
    mutating func setMotion(_ path: WritableKeyPath<AnimationSettings, PartMotion>, _ motion: PartMotion) {
        let hadTrace = animation.hasTrace
        animation[keyPath: path] = motion
        guard repeatsOnePicture else { return }
        let isWhole = frames.contains { $0.motion != FrameMotion() }
        if !animation.movesParts {
            // 動きがすべてなくなったら、1枚に戻す。
            if !isWhole { frames = [frames[0]] } else if hadTrace { frames = Array(frames.prefix(PartMotion.frameCount)) }
            return
        }
        let needed = animation.partLength, hasTrace = animation.hasTrace
        guard isWhole ? length < needed - 0.001 : hasTrace || hadTrace || frames.count < PartMotion.frameCount else { return }
        // 全体の動きがあれば、同じ動きを繰り返して長くする。
        let loop = isWhole ? frames : [frames[0]], delay = hasTrace ? PartMotion.traceDelay : MotionPreset.delay
        let count = isWhole ? loop.count * Int((needed / length - 0.001).rounded(.up)) : Int((needed / delay - 0.001).rounded(.up))
        frames = (0..<count).map { index in
            var frame = loop[index % loop.count]
            if index >= loop.count { frame.id = UUID() }
            if !isWhole { frame.delay = delay }
            return frame
        }
        for index in layers.indices { layers[index].frameID = nil }
        animation.loopCount = 0
    }
}

extension Raster {
    /// 決めた点を中心に、動かす、傾ける、縮める。`own` は、この絵を描いた紙。
    func moved(_ state: PartMotion.State, around pivot: CGPoint, from own: Sheet, on sheet: Sheet) throws -> Raster {
        guard !state.isResting || own != sheet else { return self }
        let size = sheet.canvas, motion = state.motion
        guard state.opacity > 0, motion.scale > 0.01 else { return try sheet.raster { _ in } }
        let image = try cgImage()
        return try sheet.raster { context in
            context.setAlpha(state.opacity)
            context.translateBy(x: pivot.x + motion.x * size.width, y: pivot.y + motion.y * size.height)
            context.rotate(by: motion.rotation * .pi / 180)
            context.scaleBy(x: motion.scale, y: motion.scale)
            context.translateBy(x: -pivot.x, y: -pivot.y)
            context.drawUpright(image, in: own.bounds)
        }
    }
}
