import CoreGraphics
import Foundation

/// 絵を描く紙。動きで枠の中に入ってくる部分のために、枠の外側にも余分に描ける。座標は、いつも枠の左上が原点。
struct Sheet: Hashable, Sendable {
    let canvas: CGSize
    /// 枠の外側に足す幅（ピクセル）。
    var bleed = 0

    var bounds: CGRect { CGRect(origin: .zero, size: canvas).insetBy(dx: -Double(bleed), dy: -Double(bleed)) }

    func raster(_ draw: (CGContext) throws -> Void) throws -> Raster {
        try Raster(size: bounds.size) { context in
            context.translateBy(x: Double(bleed), y: Double(bleed))
            try draw(context)
        }
    }

    /// 枠の中だけを取り出す。
    func trimmed(_ raster: Raster) -> Raster {
        guard bleed > 0 else { return raster }
        let width = Int(canvas.width), height = Int(canvas.height)
        var pixels = Data(capacity: width * height * 4)
        for row in 0..<height {
            let start = ((row + bleed) * raster.width + bleed) * 4
            pixels.append(raster.pixels[start..<(start + width * 4)])
        }
        return Raster(width: width, height: height, pixels: pixels)
    }

    /// 枠の範囲で作ったマスクを、紙の大きさに広げる。外側は、いちばん近い端と同じ値にする。
    func extended(_ mask: MaskImage) -> MaskImage {
        guard bleed > 0 else { return mask }
        let width = mask.width + bleed * 2, height = mask.height + bleed * 2
        var pixels = Data(count: width * height)
        pixels.withUnsafeMutableBytes { out in mask.pixels.withUnsafeBytes { source in
            for y in 0..<height {
                let row = min(mask.height - 1, max(0, y - bleed)) * mask.width
                for x in 0..<width { out[y * width + x] = source[row + min(mask.width - 1, max(0, x - bleed))] }
            }
        } }
        return MaskImage(width: width, height: height, pixels: pixels)
    }
}

extension StickerEditDocument {
    /// 動きを付けたときに、重ねる紙。
    var sheet: Sheet { Sheet(canvas: canvas.size, bleed: layers.filter(\.isVisible).map { sheet(for: $0).bleed }.max() ?? 0) }

    /// 1枚のレイヤーを描く紙。動かないときや、枠からはみ出していないときは、枠と同じ大きさにする。
    func sheet(for layer: StickerLayer) -> Sheet {
        let size = canvas.size
        guard animation.movesParts || frames.contains(where: { $0.motion != FrameMotion() }) else { return Sheet(canvas: size) }
        var over = 0.0
        let line = layer.isSubject ? outline : layer.outline, shade = layer.isSubject ? shadow : layer.shadow
        let edge = ((line.isEnabled ? line.width : 0) + (shade.isEnabled ? shade.blur * 2 + shade.distance : 0)) * canvas.shortSide
        for frame in layer.isSubject ? frames : [frames[0]] {
            for point in LayerBounds.quad(layer, self, frame: frame) ?? [] {
                over = max(over, edge - point.x, edge - point.y, point.x + edge - size.width, point.y + edge - size.height)
            }
        }
        // 大きく拡大した絵でも、描く量は増やしすぎない。
        return Sheet(canvas: size, bleed: over < 1 ? 0 : Int(min(over, max(size.width, size.height) * 0.5).rounded(.up)))
    }
}
