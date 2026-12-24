import CoreGraphics
import CoreVideo
import Foundation
import Vision

/// 触れた点から、1つのものの範囲を求める部品。点と枠は、左上を原点とする0〜1の割合で渡す。
protocol TouchSegmenting: Sendable {
    /// 初めて使う前に、Appleから受け取るデータがあるか。
    func needsDownload() async -> Bool
    func download() async throws
    /// 触れた場所に何もなければnil。
    func segment(_ image: CGImage, box: CGRect?, keep: [CGPoint], drop: [CGPoint]) async throws -> MaskImage?
}

/// iOS 27の、点から範囲を求める機能。画像は端末の中だけで処理する。
@available(iOS 27.0, *)
struct VisionTouchSegmenter: TouchSegmenting {
    private static func point(_ value: CGPoint) -> NormalizedPoint { NormalizedPoint(x: value.x, y: 1 - value.y) }

    func needsDownload() async -> Bool {
        if case .ready = await GenerateIterativeSegmentationRequest(seedPoint: NormalizedPoint(x: 0.5, y: 0.5)).assetStatus { false } else { true }
    }

    func download() async throws {
        do { try await GenerateIterativeSegmentationRequest(seedPoint: NormalizedPoint(x: 0.5, y: 0.5)).downloadAssets() } catch where error.isCancellation { throw error } catch { throw SubjectDetectionError.notDownloaded }
        try Task.checkCancellation()
    }

    func segment(_ image: CGImage, box: CGRect?, keep: [CGPoint], drop: [CGPoint]) async throws -> MaskImage? {
        do {
            let request: GenerateIterativeSegmentationRequest, more: ArraySlice<CGPoint>
            if let box {
                request = GenerateIterativeSegmentationRequest(seedBox: NormalizedRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
                more = keep[...]
            } else {
                guard let first = keep.first else { return nil }
                request = GenerateIterativeSegmentationRequest(seedPoint: Self.point(first))
                more = keep.dropFirst()
            }
            request.qualityLevel = .accurate
            for point in more { try request.addIncludedPoint(Self.point(point)) }
            for point in drop { try request.addExcludedPoint(Self.point(point)) }
            guard let found = try await request.perform(on: image) else { return nil }
            let mask = try found.cgImage
            return try MaskImage(width: image.width, height: image.height) { context in
                context.interpolationQuality = .high
                context.drawUpright(mask, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            }
        } catch where error.isCancellation { throw error } catch let error as ImageError { throw error } catch { throw SubjectDetectionError.unavailable }
    }
}

/// 触れた跡を順に反映して、残す範囲を決める。
enum TouchCutout {
    /// 一度に渡せる点の数。最初の点に、あと13個まで足せる（枠から始めるときは11個）。
    static let maxPoints = 14

    /// この端末で使える部品。iOS 26ではnil。
    static let engine: (any TouchSegmenting)? = if #available(iOS 27.0, *) { VisionTouchSegmenter() } else { nil }

    /// - Parameters:
    ///   - touches: これまでに触れた跡。最後が、いま触れたもの。
    ///   - current: いま残している範囲。
    ///   - restarts: 跡の最初から求め直せるか。falseなら `current` に、最後の跡だけを足す。
    static func mask(in image: CGImage, touches: [CutoutTouch], current: MaskImage?, restarts: Bool, engine: any TouchSegmenting) async throws -> MaskImage {
        guard let last = touches.last else { throw SubjectDetectionError.noSubject }
        let keep = touches.filter(\.keeps).flatMap(\.samples), drop = touches.filter { !$0.keeps }.flatMap(\.samples)
        var result: MaskImage?, checks = [last]
        if restarts, !keep.isEmpty, keep.count + drop.count <= maxPoints {
            result = try await engine.segment(image, box: nil, keep: keep, drop: drop)
            checks = touches
        }
        var mask = result ?? current
        // 離れたものは1回では選べないので、反映されなかった跡を1つずつ足し引きする。
        for touch in checks where mask.map({ $0.contains(touch.samples) }) != touch.keeps {
            try Task.checkCancellation()
            guard let part = try await engine.segment(image, box: nil, keep: touch.samples, drop: []) else { continue }
            if touch.keeps { mask = mask?.union(part) ?? part } else if let whole = mask {
                let rest = whole.subtracting(part)
                // 消したい部分だけを選べず、ほとんどが消えるときは、何もしない。
                if rest.coverage > whole.coverage * 0.3 { mask = rest }
            }
        }
        guard let finished = mask?.removingSpecks(), finished.coverage > 0.0003 else { throw SubjectDetectionError.noSubject }
        return finished
    }

    /// 隣のコマで選んだものを、このコマでも探す。
    static func follow(_ mask: MaskImage, in image: CGImage, engine: any TouchSegmenting) async throws -> MaskImage {
        guard let box = mask.box, let core = mask.core else { throw SubjectDetectionError.noSubject }
        let wide = box.insetBy(dx: -0.03, dy: -0.03).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard let found = try await engine.segment(image, box: wide, keep: [core], drop: [])?.removingSpecks(), found.coverage > 0.0003 else { throw SubjectDetectionError.noSubject }
        return found
    }
}

extension CutoutTouch {
    /// なぞった線を代表する点。認識に渡せる数に限りがあるため、等間隔に選ぶ。
    var samples: [CGPoint] {
        guard let first = points.first, let last = points.last else { return [] }
        let length = zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        guard length > 0.03 else { return [points[points.count / 2]] }
        let count = min(4, 2 + Int(length / 0.12))
        var result = [first], walked = 0.0
        for (a, b) in zip(points, points.dropFirst()) {
            walked += hypot(b.x - a.x, b.y - a.y)
            if result.count < count - 1, walked >= length * Double(result.count) / Double(count - 1) { result.append(b) }
        }
        return result + [last]
    }
}

extension MaskImage {
    func value(at point: CGPoint) -> UInt8 {
        let x = Int(point.x * CGFloat(width)), y = Int(point.y * CGFloat(height))
        return x >= 0 && y >= 0 && x < width && y < height ? pixels[pixels.startIndex + y * width + x] : 0
    }

    /// 点の半分より多くが、範囲に入っているか。
    func contains(_ points: [CGPoint]) -> Bool { points.count { value(at: $0) > 127 } * 2 > points.count }

    /// 範囲を囲む枠。左上を原点とする0〜1の割合。
    var box: CGRect? {
        var (left, right, top, bottom) = (width, -1, height, -1)
        pixels.withUnsafeBytes { bytes in
            for y in 0..<height {
                let row = y * width
                for x in 0..<width where bytes[row + x] > 127 { left = min(left, x); right = max(right, x); top = min(top, y); bottom = y }
            }
        }
        guard right >= 0 else { return nil }
        return CGRect(x: Double(left) / Double(width), y: Double(top) / Double(height), width: Double(right - left + 1) / Double(width), height: Double(bottom - top + 1) / Double(height))
    }

    /// 縁からいちばん遠い点。少し動いても、同じものの中に残りやすい。
    var core: CGPoint? {
        let side = 64
        var depth = [Int](repeating: 0, count: side * side)
        for y in 0..<side { for x in 0..<side where value(at: CGPoint(x: (Double(x) + 0.5) / Double(side), y: (Double(y) + 0.5) / Double(side))) > 127 { depth[y * side + x] = side } }
        func near(_ x: Int, _ y: Int) -> Int { x < 0 || y < 0 || x >= side || y >= side ? 0 : depth[y * side + x] }
        for y in 0..<side { for x in 0..<side { depth[y * side + x] = min(near(x, y), near(x - 1, y) + 1, near(x, y - 1) + 1) } }
        for y in (0..<side).reversed() { for x in (0..<side).reversed() { depth[y * side + x] = min(near(x, y), near(x + 1, y) + 1, near(x, y + 1) + 1) } }
        guard let best = depth.indices.max(by: { depth[$0] < depth[$1] }), depth[best] > 0 else { return nil }
        return CGPoint(x: (Double(best % side) + 0.5) / Double(side), y: (Double(best / side) + 0.5) / Double(side))
    }
}
