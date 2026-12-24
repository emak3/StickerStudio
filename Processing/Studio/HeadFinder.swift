import CoreGraphics
import Foundation
import Vision

/// 写真から見つけた頭1つ。ポーズの体に乗せる。
struct DetectedHead: Sendable {
    /// 元画像の中で、頭として残す範囲。
    var mask: MaskImage
    /// 頭がまっすぐ立ち、ちょうど収まる切り取り方。
    var crop: CropParameters
    /// 肌や毛の色。手の色に使う。
    var tone: RGBAColor
    /// 両目の、元画像の中での位置（0〜1）。左から順。
    var eyes: [CGPoint] = []
}

/// 髪や耳を残し、首から下を落とす。すべて端末の中だけで処理する。
enum HeadFinder {
    /// 頭の位置と形の目安。長さはピクセル、向きはラジアンで、時計回りが正。
    struct Pose: Sendable, Equatable {
        var center: CGPoint
        var width: CGFloat
        var height: CGFloat
        var tilt: CGFloat = 0
        /// あごの輪郭。耳から耳まで。
        var jaw: [CGPoint] = []
        /// 両目。左から順。
        var eyes: [CGPoint] = []
        var isPet = false

        fileprivate var toImage: CGAffineTransform { CGAffineTransform(translationX: center.x, y: center.y).rotated(by: tilt) }

        /// 残す範囲。横に広がる髪や耳は残し、あごに向かって細くする。
        var region: CGPath {
            let path = CGMutablePath(), w = width, h = height
            if isPet {
                path.addEllipse(in: CGRect(x: -w * 0.5, y: -h * 0.62, width: w, height: h * 1.12))
            } else {
                let inside = jaw.map { $0.applying(toImage.inverted()) }.filter { $0.y > h * 0.12 }.sorted { $0.x < $1.x }
                let chin = max(h * 0.46, inside.map(\.y).max() ?? 0) + h * 0.03
                let left = min(-w * 0.3, inside.first?.x ?? -w * 0.42) * 1.05, right = max(w * 0.3, inside.last?.x ?? w * 0.42) * 1.05, level = h * 0.2
                path.move(to: CGPoint(x: left, y: level))
                if inside.count > 4 {
                    for point in inside.dropFirst().dropLast() { path.addLine(to: CGPoint(x: point.x * 1.05, y: point.y + h * 0.03)) }
                    path.addLine(to: CGPoint(x: right, y: level))
                } else {
                    path.addCurve(to: CGPoint(x: 0, y: chin), control1: CGPoint(x: left, y: chin * 0.75), control2: CGPoint(x: left * 0.5, y: chin))
                    path.addCurve(to: CGPoint(x: right, y: level), control1: CGPoint(x: right * 0.5, y: chin), control2: CGPoint(x: right, y: chin * 0.75))
                }
                // 頬の横の髪は、斜めに落として丸く見せる。
                path.addQuadCurve(to: CGPoint(x: w * 1.05, y: -h * 0.12), control: CGPoint(x: w * 0.98, y: h * 0.26))
                path.addCurve(to: CGPoint(x: 0, y: -h * 1.5), control1: CGPoint(x: w * 1.12, y: -h * 0.95), control2: CGPoint(x: w * 0.7, y: -h * 1.5))
                path.addCurve(to: CGPoint(x: -w * 1.05, y: -h * 0.12), control1: CGPoint(x: -w * 0.7, y: -h * 1.5), control2: CGPoint(x: -w * 1.12, y: -h * 0.95))
                path.addQuadCurve(to: CGPoint(x: left, y: level), control: CGPoint(x: -w * 0.98, y: h * 0.26))
            }
            path.closeSubpath()
            var turn = toImage
            return path.copy(using: &turn) ?? path
        }

        /// 肌や毛の色を調べる範囲。目や口を避けて、頬のあたりを見る。
        fileprivate var cheeks: CGPath {
            var turn = toImage
            let path = CGMutablePath()
            for side in [-1.0, 1.0] { path.addEllipse(in: CGRect(x: side * width * 0.24 - width * 0.09, y: height * 0.02, width: width * 0.18, height: height * 0.16)) }
            return path.copy(using: &turn) ?? path
        }
    }

    static func heads(in image: CGImage) async throws -> [DetectedHead] {
        let poses = try await poses(in: image)
        // 背景のない画像は、残っている部分をそのまま使う。
        if !image.isOpaque { return try heads(in: image, poses: poses, subjects: [MaskImage(alphaOf: image)]) }
        // 並んで写った人が混ざらないよう、人物は1人ずつ切り分けたものを使う。
        if poses.contains(where: { !$0.isPet }), let people = try? await SubjectDetector.detect(in: image, kind: .person) {
            try Task.checkCancellation()
            return try heads(in: image, poses: poses, subjects: people.map(\.mask))
        }
        return try heads(in: image, poses: poses, subjects: try await SubjectDetector.detect(in: image).map(\.mask))
    }

    /// 頭の位置が分からない被写体は、全体を頭として使う。
    static func heads(in image: CGImage, poses: [Pose], subjects: [MaskImage]) throws -> [DetectedHead] {
        guard let first = subjects.first else { throw SubjectDetectionError.noSubject }
        let everything = subjects.dropFirst().reduce(first) { $0.union($1) }
        let colors = try Raster(size: CGSize(width: first.width, height: first.height)) { $0.drawUpright(image, in: CGRect(x: 0, y: 0, width: first.width, height: first.height)) }.colors
        let scale = CGFloat(first.width) / CGFloat(image.width)
        let found = try poses.compactMap { pose -> DetectedHead? in
            try Task.checkCancellation()
            func area(_ path: CGPath) throws -> MaskImage {
                try MaskImage(width: first.width, height: first.height) { context in
                    context.scaleBy(x: scale, y: scale)
                    context.setFillColor(gray: 1, alpha: 1)
                    context.addPath(path)
                    context.fillPath()
                }
            }
            let region = try area(pose.region)
            // 頭がいちばん多く入っている被写体だけを使い、隣の人が混ざるのを防ぐ。
            let owner = subjects.max { $0.shared(with: region) < $1.shared(with: region) }.flatMap { $0.shared(with: region) > 0 ? $0 : nil } ?? everything
            let mask = owner.multiplied(by: region).removingSpecks()
            guard mask.coverage > 0.0008, let crop = crop(mask, tilt: pose.tilt) else { return nil }
            return DetectedHead(mask: mask, crop: crop, tone: tone(colors, in: try mask.multiplied(by: area(pose.cheeks))) ?? tone(colors, in: mask) ?? .hex(0xFFE4D1),
                                eyes: pose.eyes.map { CGPoint(x: $0.x / CGFloat(image.width), y: $0.y / CGFloat(image.height)) })
        }
        if !found.isEmpty { return found }
        return subjects.compactMap { mask in crop(mask, tilt: 0).map { DetectedHead(mask: mask, crop: $0, tone: tone(colors, in: mask) ?? .hex(0xFFE4D1)) } }
    }

    // MARK: 頭の位置

    static func poses(in image: CGImage) async throws -> [Pose] {
        let handler = ImageRequestHandler(image), size = CGSize(width: image.width, height: image.height)
        do {
            let faces = try await handler.perform(DetectFaceLandmarksRequest()).filter { $0.confidence > 0.4 }.map { face in
                let box = face.boundingBox.toImageCoordinates(size, origin: .upperLeft)
                let eyes = [face.landmarks?.leftEye, face.landmarks?.rightEye].compactMap { $0?.pointsInImageCoordinates(size, origin: .upperLeft).middle }.sorted { $0.x < $1.x }
                return Pose(center: CGPoint(x: box.midX, y: box.midY), width: box.width, height: box.height, tilt: -face.roll.converted(to: .radians).value,
                            jaw: face.landmarks?.faceContour.pointsInImageCoordinates(size, origin: .upperLeft) ?? [], eyes: eyes.count == 2 ? eyes : [])
            }
            if !faces.isEmpty { return faces.sorted { $0.center.x < $1.center.x } }
            return try await handler.perform(DetectAnimalBodyPoseRequest()).compactMap { pet($0, size) }
        } catch where error.isCancellation { throw error } catch { return [] }
    }

    /// 両目と鼻の位置から、犬や猫の頭の大きさを決める。
    private static func pet(_ body: AnimalBodyPoseObservation, _ size: CGSize) -> Pose? {
        func point(_ name: AnimalBodyPoseObservation.JointName) -> CGPoint? {
            body.joint(for: name).flatMap { $0.confidence > 0.3 ? $0.location.toImageCoordinates(size, origin: .upperLeft) : nil }
        }
        guard let left = point(.leftEye), let right = point(.rightEye), let nose = point(.nose) else { return nil }
        return pet(eyes: left.x < right.x ? (left, right) : (right, left), nose: nose, ears: [point(.leftEarTop), point(.rightEarTop)].compactMap(\.self))
    }

    static func pet(eyes: (CGPoint, CGPoint), nose: CGPoint, ears: [CGPoint]) -> Pose? {
        let gap = hypot(eyes.1.x - eyes.0.x, eyes.1.y - eyes.0.y)
        guard gap > 4 else { return nil }
        let middle = CGPoint(x: (eyes.0.x + eyes.1.x) / 2, y: (eyes.0.y + eyes.1.y) / 2)
        let reach = max(gap, hypot(nose.x - middle.x, nose.y - middle.y))
        var pose = Pose(center: middle, width: gap * 3.6, height: reach * 3.6, tilt: atan2(eyes.1.y - eyes.0.y, eyes.1.x - eyes.0.x), eyes: [eyes.0, eyes.1], isPet: true)
        // 耳の先まで入るようにする。
        let up = pose.toImage.inverted(), tips = ears.map { $0.applying(up) }
        pose.width = max(pose.width, (tips.map { abs($0.x) }.max() ?? 0) * 2.3)
        let top = min(-reach * 1.6, (tips.map(\.y).min() ?? 0) - reach * 0.7), bottom = nose.applying(up).y + reach * 0.95
        pose.height = (bottom - top) / 1.12
        pose.center = CGPoint(x: 0, y: top + pose.height * 0.62).applying(pose.toImage)
        return pose
    }

    // MARK: 切り取り方と色

    /// 頭をまっすぐにしたときに、残る部分がちょうど収まる範囲。
    static func crop(_ mask: MaskImage, tilt: CGFloat) -> CropParameters? {
        let size = CGSize(width: mask.width, height: mask.height)
        var crop = CropParameters()
        // わずかな傾きは、そのままのほうが自然に見える。
        if abs(tilt) > 0.05 { crop.angle = -tilt * 180 / .pi }
        let turn = StickerGeometry(source: size, crop: crop, canvas: CanvasSettings(), inset: 0).sourceToOriented
        var (low, high) = (CGPoint(x: CGFloat.infinity, y: .infinity), CGPoint(x: -CGFloat.infinity, y: -.infinity))
        mask.pixels.withUnsafeBytes { pixels in
            for y in 0..<mask.height {
                let row = y * mask.width
                guard let first = (0..<mask.width).first(where: { pixels[row + $0] > 96 }), let last = (0..<mask.width).last(where: { pixels[row + $0] > 96 }) else { continue }
                for point in [CGPoint(x: first, y: y), CGPoint(x: last + 1, y: y), CGPoint(x: first, y: y + 1), CGPoint(x: last + 1, y: y + 1)] {
                    let point = point.applying(turn)
                    (low.x, low.y, high.x, high.y) = (min(low.x, point.x), min(low.y, point.y), max(high.x, point.x), max(high.y, point.y))
                }
            }
        }
        guard high.x > low.x, high.y > low.y else { return nil }
        let space = max(high.x - low.x, high.y - low.y) * 0.015
        crop.rect = CGRect(x: (low.x - space) / size.width, y: (low.y - space) / size.height, width: (high.x - low.x + space * 2) / size.width, height: (high.y - low.y + space * 2) / size.height)
        return crop
    }

    /// 選んだ範囲の、中くらいの色。影や照り返しに引っ張られないよう、平均は使わない。
    static func tone(_ colors: [SIMD4<Float>], in mask: MaskImage) -> RGBAColor? {
        let picked = zip(colors, mask.pixels).filter { $1 > 200 && $0.w > 0.9 }.map(\.0)
        guard picked.count > 12 else { return nil }
        let middle = { (value: (SIMD4<Float>) -> Float) in Double(picked.map(value).sorted()[picked.count / 2]) }
        return RGBAColor(red: middle(\.x), green: middle(\.y), blue: middle(\.z)).brightened
    }
}

extension RGBAColor {
    /// 暗い場所で撮った写真でも手が汚れて見えないよう、色味を保って少し明るくする。
    fileprivate var brightened: RGBAColor {
        let top = max(red, green, blue)
        guard top > 0.01 else { return self }
        let gain = min(1.35, max(1, (top * 0.6 + 0.4) / top))
        return RGBAColor(red: min(1, red * gain), green: min(1, green * gain), blue: min(1, blue * gain))
    }
}

extension [CGPoint] {
    fileprivate var middle: CGPoint? { isEmpty ? nil : CGPoint(x: map(\.x).reduce(0, +) / CGFloat(count), y: map(\.y).reduce(0, +) / CGFloat(count)) }
}

extension MaskImage {
    /// 透けていない部分を残すマスク。
    fileprivate init(alphaOf image: CGImage) throws {
        let scale = min(1, 1_024 / CGFloat(Swift.max(image.width, image.height))), size = CGSize(width: Swift.max(1, (CGFloat(image.width) * scale).rounded()), height: Swift.max(1, (CGFloat(image.height) * scale).rounded()))
        self = try Raster(size: size) { $0.drawUpright(image, in: CGRect(origin: .zero, size: size)) }.alphaMask
    }

    func union(_ other: MaskImage) -> MaskImage {
        guard width == other.width, height == other.height else { return self }
        return MaskImage(width: width, height: height, pixels: Data(zip(pixels, other.pixels).map { max($0, $1) }))
    }

    /// 重なっている部分の量。
    fileprivate func shared(with other: MaskImage) -> Int {
        width == other.width && height == other.height ? zip(pixels, other.pixels).reduce(0) { $0 + min(Int($1.0), Int($1.1)) } : 0
    }
}
