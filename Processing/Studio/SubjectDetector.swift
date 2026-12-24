import CoreGraphics
import Foundation
import Vision

enum SubjectDetectionError: LocalizedError {
    case noSubject, noPerson, unavailable, notDownloaded

    /// 起きたことだけの短い説明。次にできる操作は、画面のボタンで示す。
    var title: String {
        switch self {
        case .noSubject: "被写体を検出できませんでした"
        case .noPerson: "人物を検出できませんでした"
        case .unavailable: "自動で切り抜けませんでした"
        case .notDownloaded: "切り抜きの準備ができませんでした"
        }
    }

    var errorDescription: String? {
        switch self {
        case .noSubject: "被写体を検出できませんでした。「指で囲む」か「消しゴム」で切り抜けます。"
        case .noPerson: "人物を検出できませんでした。「自動」で探し直すか、「指で囲む」で切り抜けます。"
        case .notDownloaded: "初めて使うときは、インターネットに接続してください。"
        case .unavailable: "この環境では被写体を自動で検出できません。「指で囲む」か「消しゴム」で切り抜けます。"
        }
    }
}

struct DetectedSubject: Sendable {
    var mask: MaskImage
    var kind: SubjectKind
}

/// 切り抜く対象を見つける部品。別の認識方法に替えるときは、これに準拠した型を作る。
protocol SubjectSegmenting: Sendable {
    func subjects(in image: CGImage, kind: SubjectKind) async throws -> [DetectedSubject]
}

enum SubjectDetector {
    static let engine: any SubjectSegmenting = VisionSegmenter()

    /// 写っている被写体を1つずつのマスクにして返す。画像は端末の中だけで処理する。
    static func detect(in image: CGImage, kind: SubjectKind = .automatic) async throws -> [DetectedSubject] {
        let found = try await engine.subjects(in: image, kind: kind).compactMap { subject -> DetectedSubject? in
            let mask = subject.mask.removingSpecks()
            // ごく小さい範囲は、認識の誤りとみなす。
            return mask.coverage > 0.0015 ? DetectedSubject(mask: mask, kind: subject.kind) : nil
        }
        guard !found.isEmpty else { throw kind == .person ? SubjectDetectionError.noPerson : .noSubject }
        return found
    }
}

struct VisionSegmenter: SubjectSegmenting {
    func subjects(in image: CGImage, kind: SubjectKind) async throws -> [DetectedSubject] {
        let handler = ImageRequestHandler(image)
        do {
            // 人物用のマスクは、人がいない画像でも結果を返すことがある。人がいるかどうかは、体と顔の検出で確かめる。
            let hasPeople = kind == .object ? false : try await containsPeople(handler)
            let people = hasPeople ? try masks(await handler.perform(GeneratePersonInstanceMaskRequest()), handler) : []
            if kind == .person { return people.map { DetectedSubject(mask: $0, kind: .person) } }
            let things = try masks(await handler.perform(GenerateForegroundInstanceMaskRequest()), handler)
            return kind == .object ? things.map { DetectedSubject(mask: $0, kind: .object) } : Self.merge(things, people)
        } catch where error.isCancellation {
            throw error
        } catch let error as ImageError {
            throw error
        } catch {
            throw SubjectDetectionError.unavailable
        }
    }

    private func containsPeople(_ handler: ImageRequestHandler) async throws -> Bool {
        if try await !handler.perform(DetectFaceRectanglesRequest()).isEmpty { return true }
        var bodies = DetectHumanRectanglesRequest()
        bodies.upperBodyOnly = true
        return try await !handler.perform(bodies).isEmpty
    }

    private func masks(_ observation: InstanceMaskObservation?, _ handler: ImageRequestHandler) throws -> [MaskImage] {
        guard let observation else { return [] }
        return try observation.allInstances.map { index in
            try Task.checkCancellation()
            return try MaskImage(observation.generateScaledMask(for: IndexSet(integer: index), scaledToImageFrom: handler))
        }
    }

    /// 1つの前景に複数の人がまとまっていたら、1人ずつに分ける。人以外の残りも、選べるように別にする。
    static func merge(_ things: [MaskImage], _ people: [MaskImage]) -> [DetectedSubject] {
        var used = Set<Int>()
        var result = things.flatMap { thing -> [DetectedSubject] in
            let inside = people.indices.filter { !used.contains($0) && people[$0].overlap(with: thing) > 0.6 }
            used.formUnion(inside)
            guard inside.count > 1 else { return [DetectedSubject(mask: thing, kind: inside.isEmpty ? .object : .person)] }
            var rest = thing
            for index in inside { rest = rest.subtracting(people[index]) }
            let parts = inside.map { DetectedSubject(mask: people[$0], kind: .person) }
            return rest.coverage > 0.01 ? parts + [DetectedSubject(mask: rest, kind: .object)] : parts
        }
        // 前景に含まれなかった人も、選べるように加える。
        result += people.indices.filter { !used.contains($0) }.map { DetectedSubject(mask: people[$0], kind: .person) }
        return result
    }
}

extension MaskImage {
    /// 自分のうち、相手と重なっている割合。
    func overlap(with other: MaskImage) -> Double {
        guard width == other.width, height == other.height else { return 0 }
        var (shared, total) = (0, 0)
        for (a, b) in zip(pixels, other.pixels) { total += Int(a); shared += min(Int(a), Int(b)) }
        return total == 0 ? 0 : Double(shared) / Double(total)
    }

    func subtracting(_ other: MaskImage) -> MaskImage {
        guard width == other.width, height == other.height else { return self }
        return MaskImage(width: width, height: height, pixels: Data(zip(pixels, other.pixels).map { $0 > $1 ? $0 - $1 : 0 }))
    }
}
