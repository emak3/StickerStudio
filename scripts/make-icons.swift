// iMessage用のアイコンを、本体のアイコンと同じ絵から作る: swift scripts/make-icons.swift
// 本体のアイコンは Resources/AppIcon.icon。Icon Composerで開いて編集する。iMessage拡張は横長の画像が要るので、ここで描く。
import AppKit

struct Icon: Decodable {
    struct Fill: Decodable {
        var solid: String?, gradient: [String]?
        enum CodingKeys: String, CodingKey { case solid, gradient = "linear-gradient" }
        var colors: [CGColor] { (gradient ?? [solid!]).map { text in
            let v = text.split(separator: ":")[1].split(separator: ",").map { CGFloat(Double($0)!) }
            return CGColor(srgbRed: v[0], green: v[1], blue: v[2], alpha: v[3])
        } }
    }
    struct Variant: Decodable { var value: Fill }
    struct Layer: Decodable {
        var image: String, fill: Fill?, variants: [Variant]?
        enum CodingKeys: String, CodingKey { case image = "image-name", fill, variants = "fill-specializations" }
        var base: Fill { fill ?? variants![0].value } // 先頭が標準の外観。
    }
    struct Group: Decodable { var layers: [Layer] }
    var variants: [Variant], groups: [Group]
    enum CodingKeys: String, CodingKey { case variants = "fill-specializations", groups }
}

let source = "Resources/AppIcon.icon", output = "MessagesExtension/Assets.xcassets/iMessage App Icon.stickersiconset"
let icon = try JSONDecoder().decode(Icon.self, from: Data(contentsOf: URL(fileURLWithPath: "\(source)/icon.json")))

func context(_ w: Int, _ h: Int, opaque: Bool) -> CGContext {
    CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
              bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)!
}

func fill(_ c: CGContext, _ fill: Icon.Fill) {
    let colors = fill.colors, size = CGSize(width: c.width, height: c.height)
    let gradient = CGGradient(colorsSpace: nil, colors: [colors[0], colors.last!] as CFArray, locations: nil)!
    c.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size.height), end: .zero, options: [])
}

func draw(_ w: Int, _ h: Int, to path: String) throws {
    let c = context(w, h, opaque: true), side = min(w, h)
    fill(c, icon.variants[0].value)
    // 奥から順に重ねる。icon.jsonは手前が先。
    for group in icon.groups.reversed() {
        for layer in group.layers.reversed() {
            let art = context(side, side, opaque: false), rect = NSRect(x: 0, y: 0, width: side, height: side)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: art, flipped: false)
            NSImage(contentsOfFile: "\(source)/Assets/\(layer.image)")!.draw(in: rect)
            art.setBlendMode(.sourceIn); fill(art, layer.base)
            c.saveGState()
            if !layer.image.contains("face") { c.setShadow(offset: CGSize(width: 0, height: -Double(side) * 0.012), blur: Double(side) * 0.03, color: CGColor(gray: 0, alpha: 0.18)) }
            c.draw(art.makeImage()!, in: rect.offsetBy(dx: Double(w - side) / 2, dy: Double(h - side) / 2))
            c.restoreGState()
        }
    }
    try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

struct Contents: Decodable { struct Image: Decodable { var filename: String }; var images: [Image] }
let contents = try JSONDecoder().decode(Contents.self, from: Data(contentsOf: URL(fileURLWithPath: "\(output)/Contents.json")))
for name in Set(contents.images.map(\.filename)) { // 例: icon-60x45@2x.png
    let n = name.split { !$0.isNumber }.compactMap { Int($0) }
    try draw(n[0] * n[2], n[1] * n[2], to: "\(output)/\(name)")
}
