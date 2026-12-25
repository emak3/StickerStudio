import ImageIO
import SwiftUI

/// ローカルの画像を、表示に必要な大きさで非同期に読み込む。
struct StickerThumbnail: View {
    let url: URL
    /// 大きく見せるときの長辺のピクセル数。nilならファイルをそのまま使う。
    var maxPixel: Int?
    /// 白い縁の付いたシールに見せるか。画像のファイルは変えない。
    var isDieCut = false
    @State private var image: UIImage?
    @State private var isBroken = false

    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 120 * 1_024 * 1_024
        return cache
    }()

    var body: some View {
        ZStack {
            Color.clear
            // スタンプがまだないパックには、アイコンになる画像もない。
            if url.pathExtension.isEmpty { Image(systemName: "face.dashed").font(.largeTitle).foregroundStyle(.tertiary) }
            if let image { Image(uiImage: image).resizable().scaledToFit() } else if isBroken { Image(systemName: "photo.badge.exclamationmark").font(.title2).foregroundStyle(.tertiary) }
        }
        .task(id: url) {
            let key = "\(url.path)#\(maxPixel ?? 0)\(isDieCut ? "cut" : "")" as NSString, side = maxPixel, isDieCut = isDieCut
            if let cached = Self.cache.object(forKey: key) { image = cached; return }
            let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                let image = Self.load(url, side: side)
                return isDieCut ? image?.cgImage.flatMap { try? $0.dieCut() }.map { UIImage(cgImage: $0) } ?? image : image
            }.value
            guard !Task.isCancelled else { return }
            isBroken = loaded == nil && !url.pathExtension.isEmpty
            guard let loaded else { return }
            Self.cache.setObject(loaded, forKey: key, cost: Int(loaded.size.width * loaded.scale * loaded.size.height * loaded.scale) * 4)
            image = loaded
        }
        .accessibilityHidden(true)
    }

    private nonisolated static func load(_ url: URL, side: Int?) -> UIImage? {
        guard let side else { return UIImage(contentsOfFile: url.path)?.preparingForDisplay() }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options).map { UIImage(cgImage: $0) }
    }
}

/// APNG / GIFを再生する。コマを表示の大きさに展開してから、画面の仕組みに繰り返しを任せる。
/// 展開すると大きすぎるものだけ、ImageIOで1コマずつ再生する。
struct AnimatedStickerView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.contentMode = .scaleAspectFit
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) { view.url = url }

    static func dismantleUIView(_ view: PlayerView, coordinator: ()) { view.url = nil }

    final class PlayerView: UIImageView {
        private final class Token { var isCancelled = false }
        private var token: Token?
        private var loading: Operation?
        /// 展開した大きさ。小さな変化では展開し直さない。
        private var side = 0

        var url: URL? { didSet { if url != oldValue { restart() } } }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            restart()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if neededSide > side { restart() }
        }

        private var neededSide: Int { Int((max(bounds.width, bounds.height) * traitCollection.displayScale / 64).rounded(.up)) * 64 }

        private func restart() {
            token?.isCancelled = true
            loading?.cancel()
            (token, loading) = (nil, nil)
            layer.removeAnimation(forKey: "frames")
            side = neededSide
            guard let url, window != nil, side > 0 else { return }
            let token = Token(), key = AnimationFrames.key(url, side: side)
            self.token = token
            if let frames = AnimationFrames.cached(key) { return play(frames) }
            loading = AnimationFrames.load(url, side: side, key: key) { [weak self] first in
                if let self, self.token === token { image = UIImage(cgImage: first) }
            } completion: { [weak self] frames in
                guard let self, self.token === token else { return }
                loading = nil
                if let frames { play(frames) } else { stream(url, token) }
            }
        }

        private func play(_ frames: AnimationFrames) {
            image = UIImage(cgImage: frames.images[0])
            guard frames.images.count > 1, frames.duration > 0 else { return }
            var time = 0.0
            let animation = CAKeyframeAnimation(keyPath: "contents")
            animation.values = frames.images
            animation.keyTimes = frames.delays.map { delay in defer { time += delay }; return NSNumber(value: time / frames.duration) } + [1]
            (animation.calculationMode, animation.duration, animation.repeatCount, animation.isRemovedOnCompletion) = (.discrete, frames.duration, .infinity, false)
            // 絵の動きに足りる回数だけ画面を更新する。
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 30)
            layer.add(animation, forKey: "frames")
        }

        private func stream(_ url: URL, _ token: Token) {
            let options = [kCGImageAnimationLoopCount: kCFNumberPositiveInfinity as Any] as CFDictionary
            // コールバックはメインスレッドで呼ばれる。
            CGAnimateImageAtURLWithBlock(url as CFURL, options) { [weak self] _, frame, stop in
                MainActor.assumeIsolated {
                    guard let self, !token.isCancelled else { stop.pointee = true; return }
                    self.image = UIImage(cgImage: frame)
                }
            }
        }
    }
}

/// アニメーションなら再生し、そうでなければ静止画を出す。
/// 「アニメーション画像の自動再生」をオフにしている場合は再生しない。
struct StickerImage: View {
    let sticker: Sticker
    let location: LocatedPack
    @Environment(\.accessibilityPlayAnimatedImages) private var playsAnimatedImages

    var body: some View {
        if sticker.isAnimated && playsAnimatedImages && Preferences.shared.playsStickers {
            AnimatedStickerView(url: location.originalURL(sticker)).accessibilityHidden(true)
        } else {
            StickerThumbnail(url: location.thumbnailURL(sticker))
        }
    }
}
