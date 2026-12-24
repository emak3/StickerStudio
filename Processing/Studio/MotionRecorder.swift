import Foundation

/// 指の動きを、スタンプの動きとして記録する。画面の更新のたびに、指の今の位置を渡す。
struct MotionRecorder {
    /// 今の置き方。画面にそのまま映す。
    private(set) var current = FrameMotion()
    private(set) var elapsed = 0.0
    private var samples = [FrameMotion()]
    private var lean = 0.0

    var isFull: Bool { elapsed >= PartMotion.longestTrace }

    /// - Parameters:
    ///   - finger: つかんだところからのずれ。
    ///   - interval: 前回からの秒数。
    mutating func step(to finger: FrameMotion, by interval: Double) {
        let interval = min(interval, PartMotion.longestTrace - elapsed)
        guard interval > 0 else { return }
        let old = current, base = old.rotation - lean, follow = 1 - exp(-interval / 0.035)
        current.x += (finger.x - old.x) * follow
        current.y += (finger.y - old.y) * follow
        current.scale += (finger.scale - old.scale) * follow
        // 紙をつまんで振ったように、進む向きへ少し傾く。止まると戻る。
        let pull = min(14, max(-14, (current.x - old.x) / interval * 9))
        lean += (pull - lean) * (1 - exp(-interval / 0.09))
        current.rotation = base + (finger.rotation - base) * follow + lean
        let start = elapsed
        elapsed += interval
        // 画面の更新の間隔によらず、決まった間隔で残す。
        while Double(samples.count) * PartMotion.traceInterval <= elapsed + 1e-9 {
            samples.append(old.mixed(with: current, (Double(samples.count) * PartMotion.traceInterval - start) / interval))
        }
    }

    /// 記録を終える。繰り返したときに飛ばないよう、元の位置へ戻る動きを足す。ほとんど動いていなければ空。
    func finished() -> [FrameMotion] {
        guard samples.contains(where: { hypot($0.x, $0.y) > 0.015 || abs($0.rotation) > 2 || abs($0.scale - 1) > 0.03 }) else { return [] }
        // 何周も回したときは、いちばん近い向きへ戻す。
        let home = FrameMotion(rotation: (current.rotation / 360).rounded() * 360), steps = 7
        return samples + (1...steps).map { step in
            let t = Double(step) / Double(steps)
            return current.mixed(with: home, t * t * (3 - 2 * t))
        }
    }
}

extension FrameMotion {
    func mixed(with other: Self, _ amount: Double) -> Self {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * amount }
        return FrameMotion(x: mix(x, other.x), y: mix(y, other.y), scale: mix(scale, other.scale), rotation: mix(rotation, other.rotation))
    }

    /// 同じ点を中心に、続けて動かしたときの置き方。`self` を先に行う。
    func followed(by next: Self) -> Self {
        let angle = next.rotation * .pi / 180
        return FrameMotion(x: next.x + (x * cos(angle) - y * sin(angle)) * next.scale, y: next.y + (x * sin(angle) + y * cos(angle)) * next.scale,
                           scale: scale * next.scale, rotation: rotation + next.rotation)
    }
}
