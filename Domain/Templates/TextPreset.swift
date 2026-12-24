import CoreGraphics
import Foundation

/// 文字の見た目の組み合わせ。文字、大きさ、揃え方、位置は変えない。
struct TextPreset: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    private let style: TextStyle
    private let outline: OutlineSettings
    private let shadow: ShadowSettings

    private init(_ id: String, _ name: String, font: String = "", _ color: UInt32, edge: UInt32? = nil, width: Double = 0.015, shadow: ShadowSettings = ShadowSettings(), _ change: (inout TextStyle) -> Void = { _ in }) {
        var style = TextStyle(fontName: font, color: .hex(color), isBold: !TextRenderer.isBundled(font))
        change(&style)
        (self.id, self.name, self.style, self.shadow) = (id, name, style, shadow)
        outline = OutlineSettings(isEnabled: edge != nil, color: .hex(edge ?? 0xFFFFFF), width: width)
    }

    func apply(to layer: inout StickerLayer) {
        // 手描きには書体がないので、色や縁だけを使う。
        if layer.strokes != nil { layer.lettering = styled(TextStyle(text: "")) } else if let text = layer.text { layer.content = .text(styled(text)) } else { return }
        (layer.outline, layer.shadow) = (outline, shadow)
    }

    func matches(_ layer: StickerLayer) -> Bool {
        guard let text = layer.strokes == nil ? layer.text : layer.lettering else { return false }
        return styled(text) == text && layer.outline == outline && layer.shadow == shadow
    }

    private func styled(_ text: TextStyle) -> TextStyle {
        var next = style
        (next.text, next.pictures, next.size, next.alignment, next.lineSpacing) = (text.text, text.pictures, text.size, text.alignment, text.lineSpacing)
        return next
    }

    /// 一覧に出す見本。
    func sample() throws -> CGImage {
        let canvas = CGSize(width: 300, height: 204)
        var layer = StickerLayer.text(TextStyle(text: "あA", size: 0.52), at: CGPoint(x: 0.5, y: 0.5))
        apply(to: &layer)
        // 背景の形は文字より大きいので、見本からはみ出さないように縮める。
        if let plate = layer.text?.background == nil ? nil : layer.text?.plate { layer.resize(by: plate == .rounded ? 0.8 : plate == .bubble ? 0.68 : 0.5) }
        layer.outline.width *= 2.4 // 文字の大きさに対する太さを、編集画面での見え方にそろえる。
        layer.shadow.blur *= 2.4
        layer.shadow.distance *= 2.4
        return try Raster(size: canvas) { if let text = layer.text { try TextRenderer.draw(layer, text, in: $0, canvas: canvas) } }.cgImage()
    }

    /// 書いた線に付けたときの見本。
    func sample(of drawing: StickerLayer) throws -> CGImage {
        let canvas = CGSize(width: 300, height: 204), points = (drawing.strokes ?? []).filter { !$0.isEraser }.flatMap(\.points)
        let xs = points.map(\.x), ys = points.map(\.y), width = (drawing.strokes ?? []).map(\.width).max() ?? 0
        guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max() else { throw ImageError.encodingFailed }
        // 書いた範囲を、見本の中央に大きく写す。
        let scale = min(210 / max(1, (right - left + width) * 300), 130 / max(1, (bottom - top + width) * 300))
        var layer = StickerLayer(content: .drawing((drawing.strokes ?? []).map { stroke in
            var stroke = stroke
            stroke.points = stroke.points.map { CGPoint(x: 0.5 + ($0.x - (left + right) / 2) * scale, y: 0.5 + ($0.y - (top + bottom) / 2) * scale * 300 / 204) }
            stroke.width *= scale * 300 / 204
            return stroke
        }))
        apply(to: &layer)
        layer.outline.width *= 2.4
        let image = try TextRenderer.decorated(layer, layer.lettering ?? TextStyle(), Raster(size: canvas) { LayerArtist.draw(layer.strokes ?? [], in: $0, canvas: canvas) })
        let outlined = try Silhouette.outlined(image, layer.outline, shortSide: 204).cgImage()
        layer.shadow.blur *= 2.4
        layer.shadow.distance *= 2.4
        return try Raster(size: canvas) { context in context.withShadow(layer.shadow, shortSide: 204) { context.drawUpright(outlined, in: CGRect(origin: .zero, size: canvas)) } }.cgImage()
    }

    private static func glow(_ hex: UInt32) -> ShadowSettings { ShadowSettings(isEnabled: true, color: .hex(hex), opacity: 1, blur: 0.03, distance: 0) }
    private static let drop = ShadowSettings(isEnabled: true, opacity: 0.4, blur: 0.008, distance: 0.012, angle: 60)

    static let all: [TextPreset] = [
        TextPreset("plain", "くっきり", 0x101012, edge: 0xFFFFFF),
        TextPreset("mochi", "もちもち", font: "MochiyPopOne-Regular", 0xFF5C94, edge: 0xFFFFFF, width: 0.02),
        TextPreset("impact", "ドーン", font: "DelaGothicOne-Regular", 0xFFD40A, edge: 0x101012, width: 0.014) { $0.depth = 0.12; $0.depthColor = .hex(0xE8262B) },
        TextPreset("candy", "キャンディ", font: "MochiyPopOne-Regular", 0xFF8AC2, edge: 0xFFFFFF, width: 0.018) { $0.endColor = .hex(0x7C6BFF) },
        TextPreset("neonPink", "ネオン", font: "TrainOne-Regular", 0xFFFFFF, edge: 0xFF3DBE, width: 0.005, shadow: glow(0xFF3DBE)),
        TextPreset("magic", "手書き", font: "YuseiMagic-Regular", 0x1F2A44, edge: 0xFFFFFF),
        TextPreset("rock", "ロック", font: "RocknRollOne-Regular", 0xFFFFFF, edge: 0x2F6BFF, width: 0.02, shadow: drop),
        TextPreset("fire", "メラメラ", font: "ReggaeOne-Regular", 0xFFE14D, edge: 0x5A0D0D, width: 0.014) { $0.endColor = .hex(0xF0321E) },
        TextPreset("game", "ゲーム", font: "DotGothic16-Regular", 0xFFFFFF) { $0.background = .hex(0x1B2A6B); $0.isBold = true },
        TextPreset("block", "立体", font: "RampartOne-Regular", 0x2F6BFF, edge: 0xFFFFFF, width: 0.012),
        TextPreset("drip", "ぽってり", font: "PottaOne-Regular", 0x7A3E1D, edge: 0xFFF1D6, width: 0.022),
        TextPreset("hachi", "まるもじ", font: "HachiMaruPop-Regular", 0xE5246B, edge: 0xFFFFFF, width: 0.02) { $0.isBold = true },
        TextPreset("ghost", "ひんやり", font: "Yomogi-Regular", 0x2A6F97, edge: 0xE3F6FF, width: 0.02) { $0.isBold = true },
        TextPreset("cherry", "ぷっくり", font: "CherryBombOne-Regular", 0xFFE45C, edge: 0xFFFFFF, width: 0.012) { $0.endColor = .hex(0xFF8A1F); $0.depth = 0.14; $0.depthColor = .hex(0xB3261E) },
        TextPreset("comicBubble", "ふきだし", font: "RocknRollOne-Regular", 0x101012) { $0.background = .hex(0xFFFFFF); $0.plate = .bubble },
        TextPreset("shout", "さけび", font: "DelaGothicOne-Regular", 0xE8262B) { $0.background = .hex(0xFFE14D); $0.plate = .burst },
        TextPreset("cloud", "もくもく", font: "MochiyPopOne-Regular", 0x3E7BFA) { $0.background = .hex(0xE6F2FF); $0.plate = .cloud },
        TextPreset("label", "ラベル", font: "DelaGothicOne-Regular", 0xFFFFFF) { $0.background = .hex(0xD7263D) },
        TextPreset("mint", "ミント", font: "PottaOne-Regular", 0xFFFFFF, edge: 0x14A37A, width: 0.022),
        TextPreset("gold", "ゴールド", font: "DelaGothicOne-Regular", 0xFFF3B0, edge: 0x6B4300, width: 0.012) { $0.endColor = .hex(0xD99A1C) },
        TextPreset("ice", "ブルーネオン", font: "TrainOne-Regular", 0xFFFFFF, edge: 0x1BA7FF, width: 0.005, shadow: glow(0x29C7FF)),
        TextPreset("chalk", "チョーク", font: "YuseiMagic-Regular", 0xFFFFFF) { $0.background = .hex(0x2F5D50) },
        TextPreset("daruma", "らくがき", font: "DarumadropOne-Regular", 0x14B87A, edge: 0xFFFFFF, width: 0.02),
        TextPreset("mosaic", "モザイク", font: "PaletteMosaic-Regular", 0x7C5CFF, edge: 0xFFFFFF, width: 0.012),
        TextPreset("stick", "カクカク", font: "Stick-Regular", 0x101012, edge: 0xFFD40A, width: 0.018) { $0.isBold = true },
        TextPreset("wave", "なみなみ", font: "CherryBombOne-Regular", 0x2FB4FF, edge: 0xFFFFFF, width: 0.02) { $0.warp = .wave; $0.warpAmount = 0.22 },
        TextPreset("arch", "アーチ", font: "MochiyPopOne-Regular", 0xFF7A1A, edge: 0xFFFFFF, width: 0.02) { $0.warp = .arch; $0.warpAmount = 0.3 },
        TextPreset("rise", "右上がり", font: "ReggaeOne-Regular", 0xFFFFFF, edge: 0xE8262B, width: 0.022) { $0.warp = .rise; $0.warpAmount = 0.35 },
    ]
}

extension RGBAColor {
    static func hex(_ value: UInt32) -> RGBAColor {
        RGBAColor(red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}
