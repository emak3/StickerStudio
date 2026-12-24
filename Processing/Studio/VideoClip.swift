@preconcurrency import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum VideoClipError: LocalizedError {
    case unreadable, severalVideos
    var errorDescription: String? {
        switch self {
        case .unreadable: "この動画は読み込めませんでした。"
        case .severalVideos: "動画は1本だけ選んでください。"
        }
    }
}

/// スタンプにする動画。使う場面だけを、画像にして取り出す。
struct VideoClip: Sendable {
    /// 1秒あたりのコマ数。なめらかさと、WhatsAppの容量の両方を考えて決めた。
    static let rate = 12.0
    /// 選べる長さ。
    static let lengths = [1.0, 2, 3]
    /// 取り出す画像の長辺。スタンプは512ピクセルなので、少し拡大しても粗くならない大きさにする。
    static let side = 1_024.0

    let url: URL
    let duration: Double

    init(_ url: URL) async throws {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration).seconds, duration.isFinite, duration > 0, try await !asset.loadTracks(withMediaType: .video).isEmpty else { throw VideoClipError.unreadable }
        (self.url, self.duration) = (url, duration)
    }

    static func isVideo(_ url: URL) -> Bool { UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true }

    private func generator(side: Double, tolerance: Double) -> AVAssetImageGenerator {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: side, height: side)
        let slack = CMTime(seconds: tolerance, preferredTimescale: 600)
        (generator.requestedTimeToleranceBefore, generator.requestedTimeToleranceAfter) = (slack, slack)
        return generator
    }

    /// 場面を選ぶための、小さな見本。
    func thumbnails(_ count: Int) async -> [CGImage] {
        let generator = generator(side: 160, tolerance: 1)
        var images: [CGImage] = []
        for index in 0..<count {
            guard !Task.isCancelled else { return images }
            if let image = try? await generator.image(at: CMTime(seconds: duration * (Double(index) + 0.5) / Double(count), preferredTimescale: 600)).image { images.append(image) }
        }
        return images
    }

    /// 取り出す時点。動画の終わりをはみ出さない。
    static func times(from start: Double, length: Double, duration: Double) -> [Double] {
        let length = min(length, duration), start = max(0, min(start, duration - length)), count = max(2, Int((length * rate).rounded()))
        return (0..<count).map { min(start + Double($0) / rate, max(0, duration - 0.02)) }
    }

    /// 端末が混み合っていると一時的に失敗することがあるので、1回だけやり直す。
    private func picture(at time: Double, from generator: AVAssetImageGenerator) async throws -> CGImage {
        let time = CMTime(seconds: time, preferredTimescale: 600)
        do { return try await generator.image(at: time).image } catch is AVError {
            try Task.checkCancellation()
            return try await self.generator(side: Self.side, tolerance: 0.5 / Self.rate).image(at: time).image
        }
    }

    /// 使う場面を画像のファイルにする。使い終わったら `ImagePicking.discard` で消す。
    func write(from start: Double, length: Double, progress: @Sendable (Double) -> Void = { _ in }) async throws -> [URL] {
        let generator = generator(side: Self.side, tolerance: 0.5 / Self.rate), times = Self.times(from: start, length: length, duration: duration)
        let folder = ImagePicking.folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var files: [URL] = []
        do {
            for (index, time) in times.enumerated() {
                try Task.checkCancellation()
                let image = try await picture(at: time, from: generator)
                let file = folder.appending(path: "\(index).jpg")
                guard let target = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { throw ImageError.encodingFailed }
                CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
                guard CGImageDestinationFinalize(target) else { throw ImageError.encodingFailed }
                files.append(file)
                progress(Double(index + 1) / Double(times.count))
            }
            return files
        } catch {
            try? FileManager.default.removeItem(at: folder)
            if error is AVError { throw VideoClipError.unreadable }
            throw error
        }
    }
}

/// 続いたコマの中で、同じ被写体を選び、縁のちらつきを抑える。
enum SubjectTracker {
    /// 最初に出てきた、大きな被写体を選ぶ。次からは、前のコマと重なるものを選ぶ。
    static func choose(_ found: [DetectedSubject], after previous: MaskImage?) -> MaskImage? {
        let picked: [MaskImage]
        if let previous {
            let near = found.map(\.mask).filter { $0.overlap(with: previous) > 0.3 || previous.overlap(with: $0) > 0.5 }
            picked = near
        } else {
            let largest = found.map(\.mask.coverage).max() ?? 0
            picked = found.map(\.mask).filter { $0.coverage > largest * 0.3 }
        }
        guard let first = picked.first else { return nil }
        return picked.dropFirst().reduce(first) { $0.union($1) }
    }

    /// 見つからなかったコマは隣の範囲で補い、前後のコマとの中央の値を使う。1コマだけの欠けやはみ出しが消え、動きの跡は残らない。
    static func steady(_ masks: [MaskImage?]) -> [MaskImage]? {
        guard masks.contains(where: { $0 != nil }) else { return nil }
        let filled = masks.indices.map { index in masks[index] ?? (masks.indices.filter { masks[$0] != nil }.min { abs($0 - index) < abs($1 - index) }).flatMap { masks[$0] }! }
        guard filled.count > 2, filled.allSatisfy({ $0.width == filled[0].width && $0.height == filled[0].height }) else { return filled }
        return filled.indices.map { index in
            guard index > 0, index < filled.count - 1 else { return filled[index] }
            let (a, b, c) = (filled[index - 1].pixels, filled[index].pixels, filled[index + 1].pixels)
            var result = Data(count: b.count)
            result.withUnsafeMutableBytes { out in a.withUnsafeBytes { a in b.withUnsafeBytes { b in c.withUnsafeBytes { c in
                for i in 0..<b.count { out[i] = max(min(a[i], b[i]), min(max(a[i], b[i]), c[i])) }
            } } } }
            return MaskImage(width: filled[index].width, height: filled[index].height, pixels: result)
        }
    }
}
