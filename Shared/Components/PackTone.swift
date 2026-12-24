import ImageIO
import SwiftUI

/// パックの画像から取った色合い。背景に淡く敷いて、名前を読まなくても見分けられるようにする。
struct PackTone: Sendable, Equatable {
    /// 0〜1。ほぼ無彩色の画像ではnil。
    var hue: Double?

    func color(_ scheme: ColorScheme) -> Color {
        guard let hue else { return DS.Palette.quiet }
        return scheme == .dark ? Color(hue: hue, saturation: 0.42, brightness: 0.24) : Color(hue: hue, saturation: 0.17, brightness: 0.97)
    }

    /// 鮮やかな画素ほど重く数え、いちばん多い色相を選ぶ。
    static func measure(_ url: URL) -> PackTone {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 32] as CFDictionary),
              let raster = try? Raster(image, width: 32, height: 32) else { return PackTone() }
        var bins = [Double](repeating: 0, count: 24), total = 0.0
        for index in stride(from: 0, to: raster.pixels.count, by: 4) {
            let alpha = Double(raster.pixels[index + 3]) / 255
            guard alpha > 0.5 else { continue }
            let (r, g, b) = (Double(raster.pixels[index]), Double(raster.pixels[index + 1]), Double(raster.pixels[index + 2]))
            let high = max(r, g, b), low = min(r, g, b), range = high - low
            total += alpha
            guard high > 30, range / high > 0.2 else { continue }
            let sector = high == r ? (g - b) / range : high == g ? (b - r) / range + 2 : (r - g) / range + 4
            let hue = (sector / 6 + 1).truncatingRemainder(dividingBy: 1)
            bins[min(23, Int(hue * 24))] += alpha * range / high
        }
        guard let best = bins.indices.max(by: { bins[$0] < bins[$1] }), bins[best] > total * 0.03 else { return PackTone() }
        return PackTone(hue: (Double(best) + 0.5) / 24)
    }
}

/// パックの色合いで塗った面。
struct PackBackdrop: View {
    let url: URL
    @State private var tone: PackTone?
    @Environment(\.colorScheme) private var colorScheme
    @MainActor private static var cache: [URL: PackTone] = [:]

    var body: some View {
        (tone ?? Self.cache[url] ?? PackTone()).color(colorScheme)
            .task(id: url) {
                if let cached = Self.cache[url] { tone = cached; return }
                let measured = await Task.detached(priority: .utility) { [url] in PackTone.measure(url) }.value
                Self.cache[url] = measured
                withAnimation(DS.Motion.quick) { tone = measured }
            }
    }
}
