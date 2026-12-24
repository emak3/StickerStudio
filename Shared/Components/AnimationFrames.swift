import ImageIO
import UIKit

/// 表示の大きさに展開した、動く画像の全部のコマ。一度だけ展開し、あとは画面の仕組みに渡して繰り返す。
/// 1周ごとに展開し直すと、スタンプが並ぶページで処理が続いて端末が熱くなる。
nonisolated final class AnimationFrames: Sendable {
    let images: [CGImage]
    let delays: [Double]
    var duration: Double { delays.reduce(0, +) }

    init(images: [CGImage], delays: [Double]) { (self.images, self.delays) = (images, delays) }

    /// 1つの画像に使うメモリの上限。超えるものは展開せず、1コマずつ再生する。
    static let limit = 32 * 1_024 * 1_024

    private struct Cache: @unchecked Sendable { // NSCacheはどのスレッドからでも使える。
        let store = NSCache<NSString, AnimationFrames>()
        init() { store.totalCostLimit = 96 * 1_024 * 1_024 }
    }
    private static let cache = Cache()
    /// 同時に展開する数を抑え、操作をじゃましない。
    private static let queue = {
        let queue = OperationQueue()
        (queue.maxConcurrentOperationCount, queue.qualityOfService) = (2, .userInitiated)
        return queue
    }()

    static func cached(_ key: String) -> AnimationFrames? { cache.store.object(forKey: key as NSString) }

    /// 上書きされたファイルを見分けられるよう、更新日時も含める。
    static func key(_ url: URL, side: Int) -> String {
        let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        return "\(url.path)#\(side)#\(date?.timeIntervalSinceReferenceDate ?? 0)"
    }

    /// 最初のコマができたら `onFirst`、全部できたら `completion` をメインスレッドで呼ぶ。大きすぎるか読めないときはnil。
    static func load(_ url: URL, side: Int, key: String, onFirst: @escaping @MainActor @Sendable (CGImage) -> Void, completion: @escaping @MainActor @Sendable (AnimationFrames?) -> Void) -> Operation {
        let operation = BlockOperation()
        operation.addExecutionBlock { [weak operation] in
            let frames = decode(url, side: side, isCancelled: { operation?.isCancelled ?? true }) { first in DispatchQueue.main.async { onFirst(first) } }
            if let frames { cache.store.setObject(frames, forKey: key as NSString, cost: frames.images.reduce(0) { $0 + $1.bytesPerRow * $1.height }) }
            DispatchQueue.main.async { completion(frames) }
        }
        queue.addOperation(operation)
        return operation
    }

    static func decode(_ url: URL, side: Int, isCancelled: () -> Bool = { false }, onFirst: (CGImage) -> Void = { _ in }) -> AnimationFrames? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        var images: [CGImage] = []
        for index in 0..<count {
            guard !isCancelled(), let frame = CGImageSourceCreateImageAtIndex(source, index, nil), let image = fitted(frame, side: side) else { return nil }
            guard image.bytesPerRow * image.height * count <= limit else { return nil }
            if index == 0 { onFirst(image) }
            images.append(image)
        }
        guard !images.isEmpty, let info = try? ImageInspector.inspect(url) else { return nil }
        return AnimationFrames(images: images, delays: info.frameDelays.count == images.count ? info.frameDelays : images.map { _ in 0.1 })
    }

    /// 画面にそのまま出せる形にする。拡大はしない。
    private static func fitted(_ image: CGImage, side: Int) -> CGImage? {
        let scale = min(1, Double(side) / Double(max(image.width, image.height, 1))), width = max(1, Int((Double(image.width) * scale).rounded())), height = max(1, Int((Double(image.height) * scale).rounded()))
        let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
