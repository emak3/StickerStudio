import CoreGraphics
import Foundation

/// 1つの画素の色だけで決まる補正。sRGBの値（0〜1）をそのまま扱う。
struct ColorScience: Sendable {
    private let settings: AdjustmentSettings
    private let curves: [ToneCurves.Channel: [Float]]
    private static let weights = SIMD3<Float>(0.2126, 0.7152, 0.0722)

    init(_ settings: AdjustmentSettings) {
        self.settings = settings
        curves = Dictionary(uniqueKeysWithValues: ToneCurves.Channel.allCases.compactMap { channel in
            settings.curves[channel] == ToneCurves.straight ? nil : (channel, Self.table(settings.curves[channel]))
        })
    }

    /// `CIColorCube` に渡す表。赤がいちばん速く変わる順に並べる。
    static func cube(_ settings: AdjustmentSettings, side: Int = 40) -> Data {
        let science = ColorScience(settings), top = Float(side - 1)
        var values = [SIMD4<Float>](repeating: .one, count: side * side * side)
        values.withUnsafeMutableBufferPointer { values in
            nonisolated(unsafe) let target = values
            DispatchQueue.concurrentPerform(iterations: side) { b in
                for g in 0..<side { for r in 0..<side {
                    target[(b * side + g) * side + r] = SIMD4(science.apply(SIMD3(Float(r), Float(g), Float(b)) / top), 1)
                } }
            }
        }
        return values.withUnsafeBytes { Data($0) }
    }

    func apply(_ input: SIMD3<Float>) -> SIMD3<Float> {
        var c = input
        let levels = settings.levels
        if levels != Levels() {
            let range = max(0.004, Float(levels.white - levels.black))
            c = Self.clamp((c - Float(levels.black)) / range)
            let power = 1 / Float(max(0.1, levels.gamma))
            c = SIMD3(pow(c.x, power), pow(c.y, power), pow(c.z, power))
            c = Float(levels.outputBlack) + c * Float(levels.outputWhite - levels.outputBlack)
        }
        let light = Self.luminance(c), dark = 1 - light
        // どの補正も、効かせたい明るさのところで最も強く、反対側ではほとんど効かない。
        c += Float(settings.shadows) * 2.6 * light * dark * dark * dark
        c += Float(settings.highlights) * 2.6 * dark * light * light * light
        c += Float(settings.whites) * 0.25 * light * light
        c += Float(settings.blacks) * 0.25 * dark * dark
        c = Self.clamp(c)
        for (index, channel) in [ToneCurves.Channel.red, .green, .blue].enumerated() {
            if let table = curves[channel] { c[index] = Self.look(table, c[index]) }
        }
        if let table = curves[.master] { c = SIMD3(Self.look(table, c.x), Self.look(table, c.y), Self.look(table, c.z)) }
        c = hue(c)
        if settings.vibrance != 0 {
            // すでに鮮やかな色ほど、変化を小さくする。
            let gray = Self.luminance(c), saturation = c.max() - c.min()
            c = Self.clamp(gray + (c - gray) * (1 + Float(settings.vibrance) * (1 - saturation)))
        }
        c = balanced(selected(c))
        let map = settings.gradientMap
        if map.isEnabled {
            let t = Self.luminance(c), target = Self.vector(map.dark) * (1 - t) + Self.vector(map.light) * t
            c += (target - c) * Float(map.amount)
        }
        return Self.clamp(c)
    }

    private func hue(_ c: SIMD3<Float>) -> SIMD3<Float> {
        guard settings.hues.contains(where: { $0 != HueShift() }) else { return c }
        var (h, s, l) = Self.hsl(c)
        guard s > 0 else { return c }
        let bands = HueBand.allCases
        var shift = SIMD3<Float>.zero
        for (index, band) in bands.enumerated() {
            let next = bands[(index + 1) % bands.count].center, span = (next - band.center + 360).truncatingRemainder(dividingBy: 360)
            let place = (h - band.center + 360).truncatingRemainder(dividingBy: 360)
            guard place < span else { continue }
            func value(_ i: Int) -> SIMD3<Float> { let v = settings.hues[i % bands.count]; return SIMD3(Float(v.hue), Float(v.saturation), Float(v.lightness)) }
            shift = value(index) * (1 - place / span) + value(index + 1) * (place / span)
        }
        // 色のほとんどない画素の色相は当てにならないので、効果を弱める。
        let chroma = min(1, (c.max() - c.min()) * 6)
        h += shift.x * 30 * chroma
        s = min(1, s * (1 + shift.y * chroma))
        l = min(1, max(0, l + shift.z * 0.3 * chroma))
        return Self.rgb(h, s, l)
    }

    private func selected(_ c: SIMD3<Float>) -> SIMD3<Float> {
        guard settings.selective.contains(where: { $0 != InkShift() }) else { return c }
        let high = c.max(), low = c.min(), middle = c.sum() - high - low
        var weights = [Float](repeating: 0, count: ColorRange.allCases.count)
        let primary: ColorRange = high == c.x ? .red : high == c.y ? .green : .blue
        let secondary: ColorRange = low == c.x ? .cyan : low == c.y ? .magenta : .yellow
        weights[primary.rawValue] = high - middle
        weights[secondary.rawValue] = middle - low
        weights[ColorRange.white.rawValue] = max(0, low - 0.5) * 2
        weights[ColorRange.black.rawValue] = max(0, 0.5 - high) * 2
        weights[ColorRange.neutral.rawValue] = max(0, 1 - abs(high - 0.5) - abs(low - 0.5))
        var result = c
        for (weight, ink) in zip(weights, settings.selective) where weight > 0 {
            result -= weight * (SIMD3(Float(ink.cyan), Float(ink.magenta), Float(ink.yellow)) + Float(ink.black)) * 0.6
        }
        return Self.clamp(result)
    }

    private func balanced(_ c: SIMD3<Float>) -> SIMD3<Float> {
        guard settings.balance != ColorBalance() else { return c }
        let light = Self.luminance(c), dark = 1 - light
        func vector(_ s: ColorBalance.Shift) -> SIMD3<Float> { SIMD3(Float(s.red), Float(s.green), Float(s.blue)) }
        let shift = vector(settings.balance.shadows) * dark * dark + vector(settings.balance.midtones) * 4 * light * dark * 0.5
            + vector(settings.balance.highlights) * light * light
        return Self.clamp(c + shift * 0.3)
    }

    // MARK: 部品

    static func luminance(_ c: SIMD3<Float>) -> Float { (c * weights).sum() }
    static func vector(_ c: RGBAColor) -> SIMD3<Float> { SIMD3(Float(c.red), Float(c.green), Float(c.blue)) }
    private static func clamp(_ c: SIMD3<Float>) -> SIMD3<Float> { c.clamped(lowerBound: .zero, upperBound: .one) }

    static func hsl(_ c: SIMD3<Float>) -> (Float, Float, Float) {
        let high = c.max(), low = c.min(), delta = high - low, l = (high + low) / 2
        guard delta > 1e-5 else { return (0, 0, l) }
        let s = delta / (1 - abs(2 * l - 1))
        let h: Float = high == c.x ? (c.y - c.z) / delta : high == c.y ? (c.z - c.x) / delta + 2 : (c.x - c.y) / delta + 4
        return ((h * 60 + 360).truncatingRemainder(dividingBy: 360), min(1, s), l)
    }

    static func rgb(_ hue: Float, _ s: Float, _ l: Float) -> SIMD3<Float> {
        let chroma = (1 - abs(2 * l - 1)) * s
        func channel(_ n: Float) -> Float {
            let k = (n + hue / 30 + 24).truncatingRemainder(dividingBy: 12)
            return l - chroma / 2 * max(-1, min(k - 3, 9 - k, 1))
        }
        return SIMD3(channel(0), channel(8), channel(4))
    }

    /// 点を滑らかに結ぶ曲線を256個の値にする。点の間で行き過ぎない（単調3次補間）。
    static func table(_ points: [CGPoint]) -> [Float] {
        let points = points.sorted { $0.x < $1.x }
        guard let first = points.first, let last = points.last, points.count > 1 else { return (0..<256).map { Float($0) / 255 } }
        let slopes = zip(points, points.dropFirst()).map { ($1.y - $0.y) / max(1e-4, $1.x - $0.x) }
        var tangents = points.indices.map { i in
            i == 0 ? slopes[0] : i == points.count - 1 ? slopes[i - 1] : slopes[i - 1] * slopes[i] <= 0 ? 0 : (slopes[i - 1] + slopes[i]) / 2
        }
        for (i, slope) in slopes.enumerated() {
            guard slope != 0 else { tangents[i] = 0; tangents[i + 1] = 0; continue }
            let length = hypot(tangents[i] / slope, tangents[i + 1] / slope)
            if length > 3 { tangents[i] *= 3 / length; tangents[i + 1] *= 3 / length }
        }
        return (0..<256).map { step in
            let x = CGFloat(step) / 255
            if x <= first.x { return Float(first.y) }
            if x >= last.x { return Float(last.y) }
            let i = points.lastIndex { $0.x <= x }!, a = points[i], b = points[i + 1], width = max(1e-4, b.x - a.x), t = (x - a.x) / width
            let (t2, t3) = (t * t, t * t * t)
            let y = (2 * t3 - 3 * t2 + 1) * a.y + (t3 - 2 * t2 + t) * width * tangents[i] + (3 * t2 - 2 * t3) * b.y + (t3 - t2) * width * tangents[i + 1]
            return Float(min(1, max(0, y)))
        }
    }

    private static func look(_ table: [Float], _ x: Float) -> Float {
        let place = min(1, max(0, x)) * 255, index = min(254, Int(place))
        return table[index] + (table[index + 1] - table[index]) * (place - Float(index))
    }
}
