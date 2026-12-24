import CoreGraphics
import Foundation

/// 指で書いた文字を整える。形は変えず、手のぶれと、行の傾きと、線の太さのばらつきだけを直す。
enum Handwriting {
    static func tidy(_ strokes: [DrawingStroke], canvas: CGSize) -> [DrawingStroke] {
        let side = min(canvas.width, canvas.height), inks = strokes.filter { !$0.isEraser }
        guard side > 0, !inks.isEmpty else { return strokes }
        let widths = inks.map(\.width).sorted(), width = widths[widths.count / 2]
        // 縦と横で同じ長さになる座標で計算する。
        let scale = CGPoint(x: canvas.width / side, y: canvas.height / side)
        let paths = strokes.map { stroke in smooth(stroke.points.map { CGPoint(x: $0.x * scale.x, y: $0.y * scale.y) }) }
        let written = zip(strokes, paths).filter { !$0.0.isEraser }.map(\.1)
        let turn = tilt(written), middle = center(written)
        return zip(strokes, paths).map { stroke, path in
            var stroke = stroke
            stroke.points = path.map { point in
                let x = point.x - middle.x, y = point.y - middle.y
                return CGPoint(x: (middle.x + x * cos(turn) + y * sin(turn)) / scale.x, y: (middle.y - x * sin(turn) + y * cos(turn)) / scale.y)
            }
            if !stroke.isEraser { stroke.width = width }
            return stroke
        }
    }

    /// 等しい間隔で点を取り直し、角を残しながらならす。
    static func smooth(_ points: [CGPoint]) -> [CGPoint] {
        let step = 0.008, even = resampled(points, step: step)
        guard even.count > 4 else { return points }
        // はねや折れのような、急に曲がるところは動かさない。
        let reach = 4
        func turn(_ index: Int) -> Double {
            guard index >= reach, index + reach < even.count else { return 0 }
            let a = atan2(even[index].y - even[index - reach].y, even[index].x - even[index - reach].x), b = atan2(even[index + reach].y - even[index].y, even[index + reach].x - even[index].x)
            return abs((b - a).remainder(dividingBy: 2 * .pi))
        }
        let turns = even.indices.map(turn)
        var pinned = Set([0, even.count - 1])
        for index in even.indices where turns[index] > 1.1 && turns[index] == turns[max(0, index - reach)...min(even.count - 1, index + reach)].max() { pinned.insert(index) }
        var result = even
        for _ in 0..<14 {
            let old = result
            for index in 1..<(old.count - 1) where !pinned.contains(index) {
                result[index] = CGPoint(x: old[index].x * 0.5 + (old[index - 1].x + old[index + 1].x) * 0.25, y: old[index].y * 0.5 + (old[index - 1].y + old[index + 1].y) * 0.25)
            }
        }
        return result
    }

    private static func resampled(_ points: [CGPoint], step: Double) -> [CGPoint] {
        guard var last = points.first else { return [] }
        var result = [last], left = step
        for point in points.dropFirst() {
            var gap = hypot(point.x - last.x, point.y - last.y)
            while gap >= left, gap > 0 {
                last = CGPoint(x: last.x + (point.x - last.x) * left / gap, y: last.y + (point.y - last.y) * left / gap)
                result.append(last)
                gap = hypot(point.x - last.x, point.y - last.y)
                left = step
            }
            left -= gap
            last = point
        }
        if let end = points.last, result.last != end { result.append(end) }
        return result
    }

    private static func center(_ paths: [[CGPoint]]) -> CGPoint {
        let points = paths.joined(), xs = points.map(\.x), ys = points.map(\.y)
        return CGPoint(x: ((xs.min() ?? 0) + (xs.max() ?? 0)) / 2, y: ((ys.min() ?? 0) + (ys.max() ?? 0)) / 2)
    }

    /// 横書きの行の傾き（ラジアン）。1文字だけのときや、大きく傾けて書いたときは0。
    private static func tilt(_ paths: [[CGPoint]]) -> Double {
        let points = Array(paths.joined()), xs = points.map(\.x), ys = points.map(\.y)
        guard paths.count > 2, let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max(), right - left > (bottom - top) * 1.6 else { return 0 }
        // 画ごとの形に左右されないよう、横に区切った範囲ごとの中心を結ぶ。
        let count = 6
        let middles = (0..<count).compactMap { index -> CGPoint? in
            let from = left + (right - left) * Double(index) / Double(count), to = left + (right - left) * Double(index + 1) / Double(count)
            let part = points.filter { $0.x >= from && $0.x <= to }.map(\.y)
            return part.min().flatMap { low in part.max().map { CGPoint(x: (from + to) / 2, y: (low + $0) / 2) } }
        }
        guard middles.count > 2 else { return 0 }
        let x = middles.map(\.x).reduce(0, +) / Double(middles.count), y = middles.map(\.y).reduce(0, +) / Double(middles.count)
        let slope = middles.reduce(0) { $0 + ($1.x - x) * ($1.y - y) } / max(1e-9, middles.reduce(0) { $0 + ($1.x - x) * ($1.x - x) })
        return abs(slope) < 0.36 ? atan(slope) : 0
    }
}
