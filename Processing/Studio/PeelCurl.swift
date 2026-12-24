import Foundation
import simd

/// シールをはがすときの、丸まり方。座標は、シールの中心を原点とするポイントで、下に向かって増える。
struct PeelCurl {
    /// つまんだ点。
    var grab: SIMD2<Double>
    /// めくれていく向き。
    var direction: SIMD2<Double>
    /// つまんだ点から、まだ貼り付いているところの端までの長さ。
    var contact = 0.0
    var radius = 1.0
    /// 丸まりきったあとの、面の傾き。180度で平らに折り返す。
    var angle = PeelCurl.fullAngle

    static let fullAngle = 150 * Double.pi / 180
    static let largestRadius = 42.0

    struct Point {
        var position: SIMD3<Double>
        var normal: SIMD3<Double>
    }

    init(grab: SIMD2<Double>, direction: SIMD2<Double>, contact: Double = 0, radius: Double = 1, angle: Double = fullAngle) {
        (self.grab, self.direction, self.contact, self.radius, self.angle) = (grab, direction, contact, radius, angle)
    }

    /// つまんだ点が、指の動いた分だけ動くように丸める。
    init(grab: SIMD2<Double>, pulledBy delta: SIMD2<Double>) {
        let distance = simd_length(delta), angle = Self.fullAngle
        guard distance > 0.01 else { self.init(grab: grab, direction: SIMD2(0, 1)); return }
        let radius = min(Self.largestRadius, distance / 2.4)
        self.init(grab: grab, direction: delta / distance, contact: (distance + radius * sin(angle) - radius * angle * cos(angle)) / (1 - cos(angle)), radius: radius, angle: angle)
    }

    /// シールの上の点が、どこへ動くか。`z` は台紙からの高さ。
    func point(_ p: SIMD2<Double>) -> Point {
        let along = simd_dot(p - grab, direction), free = contact - along
        guard contact > 0, free > 0 else { return Point(position: SIMD3(p, 0), normal: SIMD3(0, 0, 1)) }
        let turn = min(free / radius, angle), rest = max(0, free - radius * angle)
        let place = contact - radius * sin(turn) - rest * cos(angle), height = radius * (1 - cos(turn)) + rest * sin(angle)
        return Point(position: SIMD3(p + direction * (place - along), height), normal: SIMD3(direction * sin(turn), cos(turn)))
    }
}

/// シールの絵がある点。めくり始める端を探すのに使う。
struct PeelOutline {
    let points: [SIMD2<Double>]

    /// - Parameter size: 画面での大きさ（ポイント）。
    init(_ mask: MaskImage, size: CGSize) {
        let steps = 56
        points = mask.pixels.withUnsafeBytes { pixels in
            (0..<steps * steps).compactMap { index in
                let u = (Double(index % steps) + 0.5) / Double(steps), v = (Double(index / steps) + 0.5) / Double(steps)
                return pixels[Int(v * Double(mask.height)) * mask.width + Int(u * Double(mask.width))] > 127 ? SIMD2((u - 0.5) * size.width, (v - 0.5) * size.height) : nil
            }
        }
    }

    /// `direction` へめくるときに、最初にはがれる点。
    func start(_ direction: SIMD2<Double>) -> SIMD2<Double> { points.min { simd_dot($0, direction) < simd_dot($1, direction) } ?? .zero }

    /// 始めの点から、最後にはがれる点までの長さ。
    func reach(from grab: SIMD2<Double>, _ direction: SIMD2<Double>) -> Double { max(1, points.map { simd_dot($0 - grab, direction) }.max() ?? 1) }
}
