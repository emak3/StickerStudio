import Foundation

/// 切り抜きの境界を、画像の色から求め直す。
///
/// Visionのマスクはほぼ白か黒で、髪や毛の細い部分がつぶれる。境界の近くだけ、確かな前景の色Fと背景の色Bを
/// 周りから推定し、画素の色CがF側とB側のどちらに近いかで透明度を決める（C = αF + (1−α)B を解く）。
/// ぼかしは使わないので、輪郭の鋭さは元の画像のまま残る。
enum Matting {
    struct Result: Sendable {
        /// 0〜1の透明度。
        var alpha: [Float]
        /// 背景の色が混ざる前の、推定した前景の色（0〜1）。
        var foreground: [SIMD4<Float>]
    }

    /// - Parameters:
    ///   - colors: 左上から並べた画素（0〜1、w成分は元の画像の透明度）。
    ///   - mask: 大まかなマスク（0〜1）。
    ///   - reach: マスクの境界から、髪や毛を探す距離（ピクセル）。
    ///   - extra: 筆でなぞった、境界から離れていても探し直す部分（0〜1）。
    static func refine(_ colors: [SIMD4<Float>], mask: [Float], width: Int, height: Int, reach: Int, extra: [Float]? = nil) -> Result {
        let count = width * height
        let reach = max(1, min(reach, min(width, height) / 4))
        let inner = max(1, reach * 2 / 3)
        var near = boxMean(mask, width, height, radius: inner), wide = boxMean(mask, width, height, radius: reach)
        if let extra {
            for i in 0..<count where extra[i] > 0.3 {
                near[i] = min(near[i], 0.5)
                wide[i] = max(wide[i], 0.5)
            }
        }

        // 確かな前景と背景の色だけを、境界の中へ広げる。
        var front = [SIMD4<Float>](repeating: .zero, count: count), back = front
        for i in 0..<count {
            var color = colors[i]
            guard color.w > 0.5 else { continue }
            color.w = 1
            if near[i] > 0.995 { front[i] = color } else if wide[i] < 0.005 { back[i] = color }
        }
        front = spread(front, width, height)
        back = spread(back, width, height)

        var alpha = mask
        for i in 0..<count {
            if near[i] > 0.995 { alpha[i] = 1; continue }
            if wide[i] < 0.005 { alpha[i] = 0; continue }
            guard front[i].w > 0, back[i].w > 0 else { continue }
            var axis = front[i] - back[i], offset = colors[i] - back[i]
            axis.w = 0
            offset.w = 0
            let length = (axis * axis).sum()
            let value = min(1, max(0, (axis * offset).sum() / max(length, 1e-5)))
            // 前景と背景の色が似ている場所や、どちらを混ぜても作れない色の場所（くちばしの先など、中と違う色の部分）では、
            // 色から決められないので元のマスクを信じる。
            var rest = offset - value * axis
            rest *= rest
            let trust = length / (length + 0.02) * exp(-rest.sum() / 0.012)
            alpha[i] = trust * value + (1 - trust) * mask[i]
        }
        alpha = guided(colors, alpha, width, height, radius: max(1, reach / 8), epsilon: 1e-4)

        for i in 0..<count {
            if near[i] > 0.995 { alpha[i] = 1; continue }
            if wide[i] < 0.005 { alpha[i] = 0; continue }
            // マスクから離れた場所の薄い値は、背景の模様であることが多い。離れるほど厳しく見る。
            let doubt = max(0, 0.5 - wide[i]) * 2
            let low = 0.06 + 0.14 * doubt, high: Float = 0.94
            alpha[i] = min(1, max(0, (alpha[i] - low) / (high - low))) * min(1, wide[i] * 12)
        }

        var foreground = colors
        for i in 0..<count where alpha[i] > 0.003 && alpha[i] < 0.997 && front[i].w > 0 && back[i].w > 0 {
            let a = alpha[i]
            // 混ざった背景の色を引く。透明に近い画素は誤差が大きくなるので、周りの前景の色に寄せる。
            let solved = ((colors[i] - (1 - a) * back[i]) / max(a, 0.15)).clamped(lowerBound: .zero, upperBound: .one)
            var color = a * solved + (1 - a) * front[i]
            color.w = colors[i].w
            foreground[i] = color
        }
        return Result(alpha: alpha, foreground: foreground)
    }

    // MARK: 部品

    /// 一辺 2r+1 の正方形の平均。端では、画像の中にある画素だけで平均する。
    static func boxMean(_ input: [Float], _ width: Int, _ height: Int, radius: Int) -> [Float] {
        var rows = [Float](repeating: 0, count: input.count), output = rows
        input.withUnsafeBufferPointer { source in
            rows.withUnsafeMutableBufferPointer { rows in
                output.withUnsafeMutableBufferPointer { output in
                    for y in 0..<height {
                        let start = y * width
                        var sum: Float = 0
                        for x in 0..<min(radius, width) { sum += source[start + x] }
                        for x in 0..<width {
                            if x + radius < width { sum += source[start + x + radius] }
                            if x > radius { sum -= source[start + x - radius - 1] }
                            rows[start + x] = sum / Float(min(width - 1, x + radius) - max(0, x - radius) + 1)
                        }
                    }
                    var sums = [Float](repeating: 0, count: width)
                    for y in 0..<min(radius, height) { for x in 0..<width { sums[x] += rows[y * width + x] } }
                    for y in 0..<height {
                        if y + radius < height { for x in 0..<width { sums[x] += rows[(y + radius) * width + x] } }
                        if y > radius { for x in 0..<width { sums[x] -= rows[(y - radius - 1) * width + x] } }
                        let scale = 1 / Float(min(height - 1, y + radius) - max(0, y - radius) + 1)
                        for x in 0..<width { output[y * width + x] = sums[x] * scale }
                    }
                }
            }
        }
        return output
    }

    /// 色のない画素（w = 0）を、近くの色のある画素から順に埋める。
    static func spread(_ input: [SIMD4<Float>], _ width: Int, _ height: Int) -> [SIMD4<Float>] {
        guard width > 1 || height > 1 else { return input }
        let (w, h) = ((width + 1) / 2, (height + 1) / 2)
        var small = [SIMD4<Float>](repeating: .zero, count: w * h)
        input.withUnsafeBufferPointer { input in
            small.withUnsafeMutableBufferPointer { small in
                for y in 0..<height { for x in 0..<width { small[(y / 2) * w + x / 2] += input[y * width + x] } }
                for i in 0..<small.count where small[i].w > 1 { small[i] /= small[i].w }
            }
        }
        small = spread(small, w, h)
        var output = input
        output.withUnsafeMutableBufferPointer { output in
            small.withUnsafeBufferPointer { small in
                for y in 0..<height {
                    let v = max(0, (Float(y) - 0.5) / 2), y0 = min(h - 1, Int(v)), y1 = min(h - 1, y0 + 1), fy = v - Float(y0)
                    for x in 0..<width where output[y * width + x].w < 1 {
                        let u = max(0, (Float(x) - 0.5) / 2), x0 = min(w - 1, Int(u)), x1 = min(w - 1, x0 + 1), fx = u - Float(x0)
                        let top = small[y0 * w + x0] * (1 - fx) + small[y0 * w + x1] * fx
                        let bottom = small[y1 * w + x0] * (1 - fx) + small[y1 * w + x1] * fx
                        let coarse = top * (1 - fy) + bottom * fy
                        let i = y * width + x
                        output[i] += coarse * (1 - output[i].w)
                        if output[i].w > 0 { output[i] /= output[i].w }
                    }
                }
            }
        }
        return output
    }

    /// 画像の輪郭に沿って値をならす（He et al. のガイド付きフィルター、明るさを案内に使う）。
    static func guided(_ colors: [SIMD4<Float>], _ input: [Float], _ width: Int, _ height: Int, radius: Int, epsilon: Float) -> [Float] {
        let guide = colors.map { $0.x * 0.299 + $0.y * 0.587 + $0.z * 0.114 }
        func mean(_ values: [Float]) -> [Float] { boxMean(values, width, height, radius: radius) }
        let meanGuide = mean(guide), meanInput = mean(input)
        var a = mean(zip(guide, input).map { $0 * $1 }), b = mean(guide.map { $0 * $0 })
        for i in a.indices {
            let slope = (a[i] - meanGuide[i] * meanInput[i]) / (b[i] - meanGuide[i] * meanGuide[i] + epsilon)
            a[i] = slope
            b[i] = meanInput[i] - slope * meanGuide[i]
        }
        a = mean(a)
        b = mean(b)
        for i in a.indices { a[i] = min(1, max(0, a[i] * guide[i] + b[i])) }
        return a
    }
}
