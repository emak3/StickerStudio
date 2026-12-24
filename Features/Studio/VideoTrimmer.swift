import AVFoundation
import SwiftUI

/// 動画のうち、スタンプにする場面。
struct VideoSelection: Equatable {
    var start = 0.0
    var length = 2.0
    var cutsOut = true
}

/// 動画から使う場面を選ぶ。選んだところを、その場で繰り返し再生する。
struct VideoTrimmer: View {
    let clip: VideoClip
    @Binding var selection: VideoSelection

    var body: some View {
        Section {
            LoopingVideo(url: clip.url, start: selection.start, length: length).frame(maxWidth: .infinity).frame(height: 240)
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets()).accessibilityLabel("選んだ場面")
        }
        Section {
            if clip.duration > length + 0.05 { VideoStrip(clip: clip, start: $selection.start, length: length) }
            if choices.count > 1 {
                Picker("長さ", selection: Binding(get: { length }, set: { selection.length = $0; selection.start = min(selection.start, clip.duration - $0) })) {
                    ForEach(choices, id: \.self) { Text("\(Int($0))秒").tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Toggle("背景を削除", isOn: $selection.cutsOut)
        }
    }

    /// 動画より長いものは選べない。
    private var choices: [Double] { VideoClip.lengths.filter { $0 <= clip.duration + 0.05 } }
    private var length: Double { choices.contains(selection.length) ? selection.length : choices.last ?? clip.duration }
}

/// 動画の全体を並べた帯。枠を動かして、使う場面を選ぶ。
private struct VideoStrip: View {
    let clip: VideoClip
    @Binding var start: Double
    let length: Double
    @State private var images: [CGImage] = []
    @State private var grabbed: Double?
    private let count = 8

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width, window = max(DS.Size.touch, width * length / clip.duration), room = max(1, width - window)
            let range = max(0.001, clip.duration - length), x = room * start / range
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { index in
                        Color(uiColor: .tertiarySystemFill).overlay { if images.indices.contains(index) { Image(decorative: images[index], scale: 1).resizable().scaledToFill() } }
                            .frame(width: width / Double(count), height: proxy.size.height).clipped()
                    }
                }
                .overlay { HStack(spacing: 0) { Color.black.opacity(0.5).frame(width: x); Color.clear.frame(width: window); Color.black.opacity(0.5) } }
                .clipShape(.rect(cornerRadius: DS.Radius.small))
                RoundedRectangle(cornerRadius: DS.Radius.small).strokeBorder(DS.Palette.signal, lineWidth: 4).frame(width: window).offset(x: x)
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                // 枠の外を押したら、そこへ枠を動かす。
                if grabbed == nil { grabbed = (x...x + window).contains(value.startLocation.x) ? value.startLocation.x - x : window / 2 }
                start = min(range, max(0, (value.location.x - (grabbed ?? 0)) / room * range))
            }.onEnded { _ in grabbed = nil })
        }
        .frame(height: 56).environment(\.layoutDirection, .leftToRight)
        .task(id: clip.url) { images = await clip.thumbnails(count) }
        .accessibilityElement().accessibilityLabel("使う場面").accessibilityValue("\(start.formatted(.number.precision(.fractionLength(1))))秒から")
        .accessibilityAdjustableAction { direction in start = min(clip.duration - length, max(0, start + (direction == .increment ? 0.5 : -0.5))) }
    }
}

/// 決めた範囲だけを、音を出さずに繰り返す。
private struct LoopingVideo: UIViewRepresentable {
    let url: URL
    let start: Double
    let length: Double

    func makeUIView(context: Context) -> PlayerView { PlayerView(url: url) }
    func updateUIView(_ view: PlayerView, context: Context) { view.play(from: start, length: length) }
    static func dismantleUIView(_ view: PlayerView, coordinator: ()) { view.stop() }

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        private let player: AVPlayer
        private var range = 0.0...0.0
        private var observer: Any?

        init(url: URL) {
            player = AVPlayer(url: url)
            super.init(frame: .zero)
            player.isMuted = true
            try? AVAudioSession.sharedInstance().setCategory(.ambient) // 聞いている音楽を止めない。
            player.preventsDisplaySleepDuringVideoPlayback = false
            player.actionAtItemEnd = .none
            (layer as? AVPlayerLayer)?.player = player
            observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
                MainActor.assumeIsolated { if let self, time.seconds >= self.range.upperBound - 0.03 { self.restart() } }
            }
        }

        required init?(coder: NSCoder) { nil }

        func play(from start: Double, length: Double) {
            guard range != start...(start + length) else { return }
            range = start...(start + length)
            restart()
        }

        private func restart() {
            player.seek(to: CMTime(seconds: range.lowerBound, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            player.play()
        }

        func stop() {
            player.pause()
            if let observer { player.removeTimeObserver(observer) }
            observer = nil
        }
    }
}
