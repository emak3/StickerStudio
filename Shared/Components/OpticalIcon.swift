import Accelerate
import SwiftUI

/// 見た目の重さが真ん中に来るように置いたアイコン。円や四角の中央に、アイコンだけを置くときに使う。
/// 外枠の中心ではなく、強くぼかして細部を消した形の重心を基準にする。
struct OpticalIcon: View {
    let symbol: String

    init(_ symbol: String) { self.symbol = symbol }

    var body: some View {
        let shift = OpticalCenter.shift(of: symbol)
        Image(systemName: symbol).visualEffect { content, proxy in
            content.offset(x: shift.width * proxy.size.height, y: shift.height * proxy.size.height)
        }
    }
}

/// 名前を読み上げに残したまま、位置を整えたアイコンを出すラベル。
struct OpticalLabel: View {
    let title: String
    let symbol: String

    init(_ title: String, symbol: String) { (self.title, self.symbol) = (title, symbol) }

    var body: some View { Label { Text(title) } icon: { OpticalIcon(symbol) } }
}

@MainActor
enum OpticalCenter {
    /// 重心までのずれのうち、戻す割合。すべて戻すと、細い部分が端に寄って見える。
    static let strength: CGFloat = 0.7
    /// ずらす量の上限。アイコンの高さに対する割合。
    static let limit: CGFloat = 0.1
    private static var cache: [String: CGSize] = [:]

    /// アイコンをずらす量。アイコンの高さを1とする。同じアイコンは一度だけ測る。
    static func shift(of symbol: String) -> CGSize {
        if let known = cache[symbol] { return known }
        let shift = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 56, weight: .medium)).flatMap(measure).map { center in
            // ごくわずかなずれは、輪郭がにじむだけなので動かさない。
            let clamp = { (value: CGFloat) in abs(value) < 0.012 ? 0 : min(max(-value * strength, -limit), limit) }
            return CGSize(width: clamp(center.width), height: clamp(center.height))
        } ?? .zero
        cache[symbol] = shift
        return shift
    }

    /// 見た目の重心が、配置の中心からどれだけずれているか。画像の高さを1とする。
    static func measure(_ image: UIImage) -> CGSize? {
        let side = 128, height = Float(image.size.height)
        guard height > 0, let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue),
              let data = context.data else { return nil }
        context.translateBy(x: 0, y: CGFloat(side)) // UIKitと同じく、上を原点にする。
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        // SwiftUIは、左右に張り出したバッジなどを除いた幅で中央に置く。
        let insets = image.alignmentRectInsets
        image.draw(at: CGPoint(x: (CGFloat(side) - image.size.width - insets.left + insets.right) / 2, y: (CGFloat(side) - image.size.height) / 2))
        UIGraphicsPopContext()
        let shape = blurred(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: side * side).map(Float.init), side: side)
        guard let peak = shape.max(), peak > 0 else { return nil }
        var total: Float = 0, x: Float = 0, y: Float = 0
        for row in 0..<side {
            for column in 0..<side {
                let weight = min(shape[row * side + column] / (peak * 0.5), 1) // 濃い部分をならし、ひとかたまりの形として扱う。
                total += weight; x += weight * (Float(column) + 0.5); y += weight * (Float(row) + 0.5)
            }
        }
        let middle = Float(side) / 2
        let dx: Float = (x / total - middle) / height, dy: Float = (y / total - middle) / height
        return CGSize(width: CGFloat(dx), height: CGFloat(dy))
    }

    /// 縦と横に分けてかける、強いガウスぼかし。
    private static func blurred(_ pixels: [Float], side: Int) -> [Float] {
        let sigma: Float = 7, radius = 20
        var kernel = (-radius...radius).map { exp(-Float($0 * $0) / (2 * sigma * sigma)) }
        let sum = kernel.reduce(0, +)
        kernel = kernel.map { $0 / sum }
        var source = pixels, result = [Float](repeating: 0, count: pixels.count)
        let row = side * MemoryLayout<Float>.stride
        source.withUnsafeMutableBytes { input in
            result.withUnsafeMutableBytes { output in
                var from = vImage_Buffer(data: input.baseAddress, height: vImagePixelCount(side), width: vImagePixelCount(side), rowBytes: row)
                var to = vImage_Buffer(data: output.baseAddress, height: vImagePixelCount(side), width: vImagePixelCount(side), rowBytes: row)
                _ = vImageSepConvolve_PlanarF(&from, &to, nil, 0, 0, kernel, UInt32(kernel.count), kernel, UInt32(kernel.count), 0, 0, vImage_Flags(kvImageBackgroundColorFill))
            }
        }
        return result
    }
}
