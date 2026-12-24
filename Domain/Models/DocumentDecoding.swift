import CoreGraphics
import Foundation

// 以前の版で保存したレシピも開けるように、足りない項目は初期値で補う。
// 項目を足したときは、ここにも足す（`DocumentTests.everyFieldSurvivesARoundTrip` が漏れを見つける）。

/// 保存した項目の名前。プロパティと同じ名前にする。
private struct Field: CodingKey, ExpressibleByStringLiteral {
    let stringValue: String
    var intValue: Int? { nil }
    init(stringLiteral value: String) { stringValue = value }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

extension KeyedDecodingContainer {
    fileprivate func read<T: Decodable>(_ key: Key, into value: inout T) throws {
        if let new = try decodeIfPresent(T.self, forKey: key) { value = new }
    }
    fileprivate func read<T: Decodable>(_ key: Key, into value: inout T?) throws { value = try decodeIfPresent(T.self, forKey: key) }
}

extension EditFrame {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        try self.init(asset: c.decode(String.self, forKey: "asset"), width: c.decode(Int.self, forKey: "width"), height: c.decode(Int.self, forKey: "height"), contentHash: c.decode(String.self, forKey: "contentHash"))
        try c.read("id", into: &id)
        try c.read("assetIndex", into: &assetIndex)
        try c.read("delay", into: &delay)
        try c.read("crop", into: &crop)
        try c.read("background", into: &background)
        try c.read("eraserStrokes", into: &eraserStrokes)
        try c.read("retouches", into: &retouches)
        try c.read("motion", into: &motion)
    }
}

extension CropParameters {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        self.init()
        try c.read("rect", into: &rect)
        try c.read("quarterTurns", into: &quarterTurns)
        try c.read("flipsHorizontally", into: &flipsHorizontally)
        try c.read("flipsVertically", into: &flipsVertically)
        try c.read("angle", into: &angle)
        try c.read("aspect", into: &aspect)
    }
}

extension BackgroundRemovalSettings {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        self.init()
        try c.read("isEnabled", into: &isEnabled)
        try c.read("method", into: &method)
        try c.read("masks", into: &masks)
        try c.read("touches", into: &touches)
        try c.read("expansion", into: &expansion)
        try c.read("feather", into: &feather)
        try c.read("hair", into: &hair)
        try c.read("decontamination", into: &decontamination)
        try c.read("smoothing", into: &smoothing)
        try c.read("contrast", into: &contrast)
        try c.read("isInverted", into: &isInverted)
    }
}

extension EraserStroke {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        try self.init(mode: c.decode(Mode.self, forKey: "mode"), width: c.decode(Double.self, forKey: "width"), points: c.decode([CGPoint].self, forKey: "points"))
        try c.read("hardness", into: &hardness)
        try c.read("opacity", into: &opacity)
    }
}

extension CanvasSettings {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        self.init()
        try c.read("width", into: &width)
        try c.read("height", into: &height)
        try c.read("scale", into: &scale)
        try c.read("rotation", into: &rotation)
        try c.read("offset", into: &offset)
        try c.read("margin", into: &margin)
        try c.read("corners", into: &corners)
    }
}

extension StickerLayer {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        try self.init(content: c.decode(Content.self, forKey: "content"))
        try c.read("id", into: &id)
        try c.read("name", into: &name)
        try c.read("position", into: &position)
        try c.read("scale", into: &scale)
        try c.read("rotation", into: &rotation)
        try c.read("isFlipped", into: &isFlipped)
        try c.read("opacity", into: &opacity)
        try c.read("blend", into: &blend)
        try c.read("isVisible", into: &isVisible)
        try c.read("isLocked", into: &isLocked)
        try c.read("isClipped", into: &isClipped)
        try c.read("mask", into: &mask)
        try c.read("groupID", into: &groupID)
        try c.read("frameID", into: &frameID)
        try c.read("outline", into: &outline)
        try c.read("shadow", into: &shadow)
        try c.read("adjustments", into: &adjustments)
        try c.read("filter", into: &filter)
        try c.read("corners", into: &corners)
        try c.read("palette", into: &palette)
        try c.read("lettering", into: &lettering)
    }
}

extension LayerMask {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        self.init()
        try c.read("isEnabled", into: &isEnabled)
        try c.read("file", into: &file)
        try c.read("isFilled", into: &isFilled)
        try c.read("strokes", into: &strokes)
        try c.read("expansion", into: &expansion)
        try c.read("feather", into: &feather)
        try c.read("isInverted", into: &isInverted)
    }
}

extension TextStyle {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        self.init()
        try c.read("text", into: &text)
        try c.read("pictures", into: &pictures)
        try c.read("fontName", into: &fontName)
        try c.read("size", into: &size)
        try c.read("color", into: &color)
        try c.read("endColor", into: &endColor)
        try c.read("isBold", into: &isBold)
        try c.read("isItalic", into: &isItalic)
        try c.read("alignment", into: &alignment)
        try c.read("letterSpacing", into: &letterSpacing)
        try c.read("lineSpacing", into: &lineSpacing)
        try c.read("curve", into: &curve)
        try c.read("warp", into: &warp)
        try c.read("warpAmount", into: &warpAmount)
        try c.read("background", into: &background)
        try c.read("plate", into: &plate)
        try c.read("depth", into: &depth)
        try c.read("depthColor", into: &depthColor)
        try c.read("rim", into: &rim)
        try c.read("rimWidth", into: &rimWidth)
    }
}

extension ShapeStyle {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        self.init()
        try c.read("kind", into: &kind)
        try c.read("width", into: &width)
        try c.read("height", into: &height)
        try c.read("fill", into: &fill)
        try c.read("endColor", into: &endColor)
        try c.read("strokeColor", into: &strokeColor)
        try c.read("strokeWidth", into: &strokeWidth)
        try c.read("cornerRadius", into: &cornerRadius)
        try c.read("pointCount", into: &pointCount)
        try c.read("points", into: &points)
    }
}

extension DrawingStroke {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        try self.init(color: c.decode(RGBAColor.self, forKey: "color"), width: c.decode(Double.self, forKey: "width"), points: c.decode([CGPoint].self, forKey: "points"))
        try c.read("isEraser", into: &isEraser)
        try c.read("brush", into: &brush)
    }
}

extension RetouchStroke {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        try self.init(kind: c.decode(Kind.self, forKey: "kind"), width: c.decode(Double.self, forKey: "width"), points: c.decode([CGPoint].self, forKey: "points"))
        try c.read("hardness", into: &hardness)
        try c.read("opacity", into: &opacity)
        try c.read("offset", into: &offset)
    }
}

extension FrameMotion {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        self.init()
        try c.read("x", into: &x)
        try c.read("y", into: &y)
        try c.read("scale", into: &scale)
        try c.read("rotation", into: &rotation)
    }
}

extension AdjustmentSettings {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        self.init()
        try c.read("brightness", into: &brightness)
        try c.read("contrast", into: &contrast)
        try c.read("saturation", into: &saturation)
        try c.read("temperature", into: &temperature)
        try c.read("tint", into: &tint)
        try c.read("exposure", into: &exposure)
        try c.read("sharpness", into: &sharpness)
        try c.read("blur", into: &blur)
        try c.read("opacity", into: &opacity)
        try c.read("highlights", into: &highlights)
        try c.read("shadows", into: &shadows)
        try c.read("whites", into: &whites)
        try c.read("blacks", into: &blacks)
        try c.read("vibrance", into: &vibrance)
        try c.read("clarity", into: &clarity)
        try c.read("noiseReduction", into: &noiseReduction)
        try c.read("vignette", into: &vignette)
        try c.read("grain", into: &grain)
        try c.read("curves", into: &curves)
        try c.read("levels", into: &levels)
        try c.read("hues", into: &hues)
        try c.read("balance", into: &balance)
        try c.read("selective", into: &selective)
        try c.read("gradientMap", into: &gradientMap)
    }
}

extension AnimationSettings {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        self.init()
        try c.read("speed", into: &speed)
        try c.read("loopCount", into: &loopCount)
        try c.read("picture", into: &picture)
        try c.read("text", into: &text)
    }
}

extension PartMotion {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        self.init()
        try c.read("enters", into: &enters)
        try c.read("sways", into: &sways)
        try c.read("leaves", into: &leaves)
        try c.read("isByLetter", into: &isByLetter)
        try c.read("traced", into: &traced)
    }
}

extension FilterSettings {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        self.init()
        try c.read("kind", into: &kind)
        try c.read("intensity", into: &intensity)
        try c.read("customColor", into: &customColor)
    }
}

extension StickerEditDocument {
    /// 版1の文字。版2で `StickerLayer` に置き換えた。
    private struct OldText: Decodable {
        let id: UUID, text: String, fontName: String, size: Double, color: RGBAColor, isBold: Bool, isItalic: Bool, alignment: TextStyle.Alignment
        let position: CGPoint, rotation: Double, outline: OutlineSettings, shadow: ShadowSettings, background: RGBAColor?, frameID: UUID?

        var layer: StickerLayer {
            let style = TextStyle(text: text, fontName: fontName, size: size, color: color, isBold: isBold, isItalic: isItalic, alignment: alignment, background: background)
            return StickerLayer(id: id, content: .text(style), position: position, rotation: rotation, frameID: frameID, outline: outline, shadow: shadow)
        }
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        try self.init(frames: c.decode([EditFrame].self, forKey: "frames"))
        try c.read("name", into: &name)
        try c.read("outline", into: &outline)
        try c.read("shadow", into: &shadow)
        try c.read("adjustments", into: &adjustments)
        try c.read("filter", into: &filter)
        try c.read("canvas", into: &canvas)
        try c.read("animation", into: &animation)
        try c.read("sample", into: &sample)
        try c.read("lastModified", into: &lastModified)
        if let layers = try c.decodeIfPresent([StickerLayer].self, forKey: "layers") { self.layers = layers } else {
            let old = try c.decodeIfPresent([OldText].self, forKey: "textLayers") ?? []
            layers = [.subject] + old.map(\.layer)
        }
        if !layers.contains(where: \.isSubject) { layers.insert(.subject, at: 0) }
    }
}
