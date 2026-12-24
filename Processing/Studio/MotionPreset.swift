import Foundation

/// 1枚の画像から、繰り返し動くコマを作る。作ったあとは、ふつうのコマとして編集できる。
enum MotionPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case bounce, hop, shake, jitter, pulse, beat, swing, dance, nod, walk, roll, orbit, spin, float
    var id: Self { self }

    var displayName: String {
        switch self {
        case .bounce: "はねる"
        case .shake: "ふるえる"
        case .pulse: "どきどき"
        case .swing: "ゆらゆら"
        case .spin: "まわる"
        case .float: "ふわふわ"
        case .hop: "ぴょこぴょこ"
        case .jitter: "がたがた"
        case .beat: "ドクンドクン"
        case .dance: "ダンス"
        case .nod: "うなずく"
        case .walk: "とことこ"
        case .roll: "ころころ"
        case .orbit: "ぐるぐる"
        }
    }

    var symbolName: String {
        switch self {
        case .bounce: "arrow.up.and.down"
        case .shake: "waveform"
        case .pulse: "heart"
        case .swing: "metronome"
        case .spin: "arrow.clockwise"
        case .float: "cloud"
        case .hop: "hare"
        case .jitter: "iphone.radiowaves.left.and.right"
        case .beat: "waveform.path.ecg"
        case .dance: "figure.dance"
        case .nod: "arrow.turn.right.down"
        case .walk: "figure.walk"
        case .roll: "arrow.left.and.right"
        case .orbit: "circle.dashed"
        }
    }

    static let frameCount = 12
    static let delay = 0.08

    /// 最初と最後がつながるように、1周分の動きを等分する。
    func motion(_ index: Int, of count: Int = frameCount, strength: Double = 1) -> FrameMotion { motion(at: Double(index) / Double(count), step: Double(index), strength: strength) }

    /// - Parameter t: 1周を1としたときの、今の時点。
    func motion(at t: Double, step: Double, strength: Double = 1) -> FrameMotion {
        let turn = t * 2 * .pi
        switch self {
        case .bounce: return FrameMotion(y: -abs(sin(t * .pi)) * 0.12 * strength + 0.04 * strength, scale: 1 - 0.08 * strength)
        case .shake: return FrameMotion(x: sin(turn * 3) * 0.025 * strength, scale: 1 - 0.05 * strength, rotation: cos(turn * 3) * 3 * strength)
        case .pulse: return FrameMotion(scale: 1 - (0.5 + 0.5 * cos(turn)) * 0.14 * strength)
        case .swing: return FrameMotion(scale: 1 - 0.1 * strength, rotation: sin(turn) * 11 * strength)
        case .hop: return FrameMotion(y: 0.03 - abs(sin(turn)) * 0.09 * strength, scale: 1 - 0.1 * strength, rotation: (t < 0.5 ? -1 : 1) * abs(sin(turn)) * 9 * strength)
        case .jitter:
            // 毎回同じになる、ばらばらな揺れ。
            return FrameMotion(x: sin(step * 2.4) * 0.03 * strength, y: cos(step * 3.7) * 0.03 * strength, scale: 1 - 0.07 * strength, rotation: sin(step * 5.1) * 4 * strength)
        case .beat:
            // 「ドクン」と2回続けてふくらみ、少し休む。
            let swell = exp(-pow((t - 0.2) / 0.07, 2)) + 0.6 * exp(-pow((t - 0.45) / 0.07, 2))
            return FrameMotion(scale: 1 - 0.16 * strength + 0.16 * swell * strength)
        case .dance: return FrameMotion(x: sin(turn) * 0.05 * strength, y: 0.02 - abs(cos(turn)) * 0.05 * strength, scale: 1 - 0.14 * strength, rotation: sin(turn) * 14 * strength)
        case .nod: return FrameMotion(y: (1 - cos(turn * 2)) * 0.025 * strength, scale: 1 - 0.08 * strength, rotation: (1 - cos(turn * 2)) * 4 * strength)
        case .walk: return FrameMotion(x: sin(turn) * 0.09 * strength, y: 0.02 - abs(sin(turn * 2)) * 0.035 * strength, scale: 1 - 0.18 * strength, rotation: sin(turn * 2) * 5 * strength)
        case .roll: return FrameMotion(x: sin(turn) * 0.13 * strength, scale: 1 - 0.28 * min(1, strength), rotation: sin(turn) * 60 * strength)
        case .orbit: return FrameMotion(x: cos(turn) * 0.06 * strength, y: sin(turn) * 0.06 * strength, scale: 1 - 0.13 * strength)
        case .spin: return FrameMotion(scale: 1 - 0.18 * min(1, strength), rotation: t * 360)
        case .float: return FrameMotion(x: sin(turn) * 0.012 * strength, y: sin(turn * 2) * 0.012 * strength + cos(turn) * 0.03 * strength, scale: 1 - 0.07 * strength, rotation: sin(turn) * 2.5 * strength)
        }
    }

    /// 今のコマを元にして、動きの付いたコマに置き換える。文字が全部のコマに出るよう、コマの指定は外す。
    func apply(to document: inout StickerEditDocument, strength: Double = 1) {
        guard var base = document.frames.first else { return }
        // もともと動く画像なら、コマはそのままにして動きだけを重ねる。
        if document.frames.contains(where: { $0.asset != base.asset || $0.assetIndex != base.assetIndex }) {
            let count = document.frames.count
            for index in document.frames.indices { document.frames[index].motion = motion(index, of: count, strength: strength) }
            return
        }
        base.motion = FrameMotion()
        // 絵や文字にも動きがあるときは、同じ動きを繰り返して長さをそろえる。
        document.frames = (0..<Self.frameCount * max(1, Int((document.animation.partLength / (Double(Self.frameCount) * Self.delay) - 0.001).rounded(.up)))).map { index in
            var frame = base
            if index > 0 { frame.id = UUID() }
            frame.delay = Self.delay
            frame.motion = motion(index % Self.frameCount, strength: strength)
            return frame
        }
        for index in document.layers.indices { document.layers[index].frameID = nil }
        document.animation.loopCount = 0
    }
}
