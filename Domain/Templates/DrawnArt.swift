import CoreGraphics
import Foundation

/// コードで描く絵。透明な背景に、512四方の座標で描く。新しい絵は `scripts/make-art.py` に足す。
enum DrawnArt: String {
    case flower, cat, fish, mushroom, cherry, cup
    case bear, rabbit, chick, frog, ghost, onigiri, sun, cake, dog, panda, penguin, pig, octopus, star, strawberry, ramen
    // 気持ちを表すマンガの記号。
    case anger, sweat, tears, blush, notes, sleepy, idea, gloom

    func draw(_ c: CGContext) {
        switch self {
        case .flower: flower(c)
        case .cat: cat(c)
        case .fish: fish(c)
        case .mushroom: mushroom(c)
        case .cherry: cherry(c)
        case .cup: cup(c)
        case .bear: bear(c)
        case .rabbit: rabbit(c)
        case .chick: chick(c)
        case .frog: frog(c)
        case .ghost: ghost(c)
        case .onigiri: onigiri(c)
        case .sun: sun(c)
        case .cake: cake(c)
        case .dog: dog(c)
        case .panda: panda(c)
        case .penguin: penguin(c)
        case .pig: pig(c)
        case .octopus: octopus(c)
        case .star: star(c)
        case .strawberry: strawberry(c)
        case .ramen: ramen(c)
        case .anger: anger(c)
        case .sweat: for (x, y, r) in [(170, 150, 60), (330, 250, 84), (180, 380, 48)] as [(CGFloat, CGFloat, CGFloat)] { drop(c, x, y, r) }
        case .tears: for side in [-1.0, 1.0] as [CGFloat] { for (x, y, r) in [(90, 150, 50), (150, 290, 62), (100, 420, 40)] as [(CGFloat, CGFloat, CGFloat)] { drop(c, 256 + side * x, y, r) } }
        case .blush: blush(c)
        case .notes: notes(c)
        case .sleepy: sleepy(c)
        case .idea: idea(c)
        case .gloom: for (i, length) in [250, 340, 200, 400, 280, 360, 220].enumerated() { line(c, 0x5B5F97, 16) { $0.move(to: CGPoint(x: 76 + CGFloat(i) * 60, y: 56)); $0.addLine(to: CGPoint(x: 76 + CGFloat(i) * 60, y: 56 + CGFloat(length))) } }
        }
    }

    // MARK: 部品

    private func fill(_ c: CGContext, _ hex: UInt32, _ path: CGPath) {
        c.setFillColor(CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1))
        c.addPath(path)
        c.fillPath()
    }

    private func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ ry: CGFloat? = nil) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x - r, y: y - (ry ?? r), width: r * 2, height: (ry ?? r) * 2), transform: nil)
    }

    private func shape(_ build: (CGMutablePath) -> Void) -> CGPath {
        let path = CGMutablePath()
        build(path)
        path.closeSubpath()
        return path
    }

    private func line(_ c: CGContext, _ hex: UInt32, _ width: CGFloat, _ build: (CGMutablePath) -> Void) {
        let path = CGMutablePath()
        build(path)
        fill(c, hex, path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1))
    }

    private func face(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ gap: CGFloat, _ hex: UInt32 = 0x1B1B1F) {
        fill(c, hex, circle(x - gap, y, 10, 14))
        fill(c, hex, circle(x + gap, y, 10, 14))
        line(c, hex, 9) { $0.addArc(center: CGPoint(x: x, y: y + 10), radius: gap * 0.55, startAngle: 0.35, endAngle: .pi - 0.35, clockwise: false) }
    }

    // MARK: 絵

    private func flower(_ c: CGContext) {
        for index in 0..<8 {
            let angle = CGFloat(index) * .pi / 4
            var turn = CGAffineTransform(translationX: 256, y: 256).rotated(by: angle)
            fill(c, index.isMultiple(of: 2) ? 0xFF5A36 : 0xFF7A4D, circle(0, -140, 66, 88).copy(using: &turn)!)
        }
        fill(c, 0xFFD23C, circle(256, 256, 96))
        face(c, 256, 246, 34)
        fill(c, 0xFF9E3D, circle(200, 272, 14, 10))
        fill(c, 0xFF9E3D, circle(312, 272, 14, 10))
    }

    private func cat(_ c: CGContext) {
        for side in [-1.0, 1.0] as [CGFloat] {
            fill(c, 0x2B2A33, shape { $0.move(to: CGPoint(x: 256 + side * 180, y: 60)); $0.addLine(to: CGPoint(x: 256 + side * 60, y: 140)); $0.addLine(to: CGPoint(x: 256 + side * 176, y: 240)) })
            fill(c, 0xFF9DB5, shape { $0.move(to: CGPoint(x: 256 + side * 160, y: 100)); $0.addLine(to: CGPoint(x: 256 + side * 96, y: 146)); $0.addLine(to: CGPoint(x: 256 + side * 158, y: 200)) })
        }
        fill(c, 0x2B2A33, circle(256, 286, 196, 172))
        for side in [-1.0, 1.0] as [CGFloat] {
            fill(c, 0xFFE066, circle(256 + side * 82, 268, 42, 46))
            fill(c, 0x16151B, circle(256 + side * 78, 270, 15, 36))
            fill(c, 0xFFFFFF, circle(256 + side * 78 + 14, 250, 9))
            for step in [-1.0, 0.0, 1.0] as [CGFloat] {
                line(c, 0xF4F1EA, 6) { $0.move(to: CGPoint(x: 256 + side * 108, y: 338 + step * 12)); $0.addLine(to: CGPoint(x: 256 + side * 184, y: 332 + step * 28)) }
            }
        }
        fill(c, 0xF4F1EA, circle(230, 350, 34, 28))
        fill(c, 0xF4F1EA, circle(282, 350, 34, 28))
        fill(c, 0xFF7E9D, circle(256, 326, 18, 13))
    }

    private func fish(_ c: CGContext) {
        fill(c, 0xFF7A1A, shape { p in
            p.move(to: CGPoint(x: 350, y: 256))
            p.addCurve(to: CGPoint(x: 484, y: 130), control1: CGPoint(x: 400, y: 190), control2: CGPoint(x: 440, y: 130))
            p.addQuadCurve(to: CGPoint(x: 484, y: 382), control: CGPoint(x: 420, y: 256))
            p.addCurve(to: CGPoint(x: 350, y: 256), control1: CGPoint(x: 440, y: 382), control2: CGPoint(x: 400, y: 322))
        })
        fill(c, 0xE85A0C, shape { $0.move(to: CGPoint(x: 150, y: 150)); $0.addQuadCurve(to: CGPoint(x: 330, y: 160), control: CGPoint(x: 250, y: 50)) })
        fill(c, 0xFF8F2E, circle(214, 256, 184, 132))
        c.saveGState()
        c.addPath(circle(214, 256, 184, 132))
        c.clip()
        for x in [214, 314] as [CGFloat] { fill(c, 0xFFF6E6, CGPath(rect: CGRect(x: x, y: 100, width: 42, height: 320), transform: nil)) }
        c.restoreGState()
        fill(c, 0xE85A0C, shape { $0.move(to: CGPoint(x: 176, y: 280)); $0.addQuadCurve(to: CGPoint(x: 256, y: 340), control: CGPoint(x: 180, y: 350)); $0.addQuadCurve(to: CGPoint(x: 176, y: 280), control: CGPoint(x: 240, y: 270)) })
        fill(c, 0xFFFFFF, circle(116, 226, 34))
        fill(c, 0x1B1B1F, circle(110, 228, 18))
        fill(c, 0xFFFFFF, circle(104, 220, 6))
        line(c, 0x9E3C06, 9) { $0.move(to: CGPoint(x: 62, y: 300)); $0.addQuadCurve(to: CGPoint(x: 124, y: 304), control: CGPoint(x: 96, y: 326)) }
    }

    private func mushroom(_ c: CGContext) {
        fill(c, 0xFBEBD3, CGPath(roundedRect: CGRect(x: 170, y: 250, width: 172, height: 222), cornerWidth: 76, cornerHeight: 76, transform: nil))
        fill(c, 0xE5322D, shape { p in
            p.move(to: CGPoint(x: 40, y: 286))
            p.addCurve(to: CGPoint(x: 256, y: 40), control1: CGPoint(x: 40, y: 130), control2: CGPoint(x: 140, y: 40))
            p.addCurve(to: CGPoint(x: 472, y: 286), control1: CGPoint(x: 372, y: 40), control2: CGPoint(x: 472, y: 130))
            p.addQuadCurve(to: CGPoint(x: 40, y: 286), control: CGPoint(x: 256, y: 350))
        })
        for (x, y, r) in [(170, 150, 38), (300, 110, 30), (376, 210, 40), (252, 226, 34), (104, 246, 24)] as [(CGFloat, CGFloat, CGFloat)] { fill(c, 0xFFF7EC, circle(x, y, r, r * 0.88)) }
        face(c, 256, 376, 36, 0x4A2B20)
    }

    private func cherry(_ c: CGContext) {
        line(c, 0x3FA35B, 14) { p in
            p.move(to: CGPoint(x: 160, y: 300)); p.addQuadCurve(to: CGPoint(x: 312, y: 74), control: CGPoint(x: 190, y: 150))
            p.move(to: CGPoint(x: 360, y: 316)); p.addQuadCurve(to: CGPoint(x: 312, y: 74), control: CGPoint(x: 366, y: 170))
        }
        fill(c, 0x5CCB7A, shape { $0.move(to: CGPoint(x: 306, y: 84)); $0.addQuadCurve(to: CGPoint(x: 476, y: 96), control: CGPoint(x: 400, y: 4)); $0.addQuadCurve(to: CGPoint(x: 306, y: 84), control: CGPoint(x: 400, y: 160)) })
        for (x, y) in [(152, 366), (354, 378)] as [(CGFloat, CGFloat)] {
            fill(c, 0xF02B52, circle(x, y, 102, 96))
            fill(c, 0xFF8FA6, circle(x - 40, y - 42, 20, 14))
            face(c, x, y - 2, 30, 0x5B0A1D)
        }
    }

    private func cup(_ c: CGContext) {
        line(c, 0x2F7F86, 30) { $0.addArc(center: CGPoint(x: 376, y: 312), radius: 62, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false) }
        fill(c, 0x3FA7AF, shape { p in
            p.move(to: CGPoint(x: 96, y: 210)); p.addLine(to: CGPoint(x: 388, y: 210))
            p.addCurve(to: CGPoint(x: 300, y: 456), control1: CGPoint(x: 388, y: 370), control2: CGPoint(x: 370, y: 456))
            p.addLine(to: CGPoint(x: 184, y: 456))
            p.addCurve(to: CGPoint(x: 96, y: 210), control1: CGPoint(x: 114, y: 456), control2: CGPoint(x: 96, y: 370))
        })
        fill(c, 0x2F7F86, circle(242, 210, 146, 36))
        fill(c, 0x5B3422, circle(242, 212, 124, 26))
        for x in [190, 246, 302] as [CGFloat] {
            line(c, 0xB9A99A, 13) { $0.move(to: CGPoint(x: x, y: 160)); $0.addCurve(to: CGPoint(x: x, y: 60), control1: CGPoint(x: x - 34, y: 126), control2: CGPoint(x: x + 34, y: 96)) }
        }
        face(c, 242, 326, 42, 0x0F3B40)
    }

    private func bear(_ c: CGContext) {
        for side in [-1.0, 1.0] as [CGFloat] { fill(c, 0x8A5A36, circle(256 + side * 136, 126, 66)); fill(c, 0xE9BE93, circle(256 + side * 136, 130, 34)) }
        fill(c, 0x8A5A36, circle(256, 272, 200, 186))
        fill(c, 0xF1D4B2, circle(256, 342, 88, 70))
        for side in [-1.0, 1.0] as [CGFloat] { fill(c, 0x1B1B1F, circle(256 + side * 82, 246, 16, 20)); fill(c, 0xFFFFFF, circle(256 + side * 82 + 6, 239, 6)); fill(c, 0xE58C7A, circle(256 + side * 136, 312, 28, 20)) }
        fill(c, 0x2B1B12, circle(256, 312, 26, 18))
        line(c, 0x2B1B12, 9) { $0.move(to: CGPoint(x: 220, y: 354)); $0.addQuadCurve(to: CGPoint(x: 256, y: 350), control: CGPoint(x: 240, y: 376)); $0.addQuadCurve(to: CGPoint(x: 292, y: 354), control: CGPoint(x: 272, y: 376)) }
    }

    private func rabbit(_ c: CGContext) {
        for side in [-1.0, 1.0] as [CGFloat] {
            var turn = CGAffineTransform(translationX: 256 + side * 78, y: 138).rotated(by: side * 0.16)
            fill(c, 0xFFF4F7, circle(0, 0, 48, 118).copy(using: &turn)!)
            fill(c, 0xFFB3C9, circle(0, 8, 23, 84).copy(using: &turn)!)
        }
        fill(c, 0xFFF4F7, circle(256, 336, 178, 146))
        face(c, 256, 326, 66, 0x5A3147)
        for side in [-1.0, 1.0] as [CGFloat] { fill(c, 0xFFB3C9, circle(256 + side * 116, 364, 30, 20)) }
        fill(c, 0xFF7E9D, circle(256, 338, 13, 9))
    }

    private func chick(_ c: CGContext) {
        line(c, 0xF28C1B, 14) { p in for x in [204, 308] as [CGFloat] { p.move(to: CGPoint(x: x, y: 420)); p.addLine(to: CGPoint(x: x, y: 482)); p.move(to: CGPoint(x: x - 24, y: 484)); p.addLine(to: CGPoint(x: x + 24, y: 484)) } }
        line(c, 0xF5B921, 16) { $0.move(to: CGPoint(x: 256, y: 90)); $0.addQuadCurve(to: CGPoint(x: 220, y: 30), control: CGPoint(x: 256, y: 50)); $0.move(to: CGPoint(x: 256, y: 90)); $0.addQuadCurve(to: CGPoint(x: 296, y: 38), control: CGPoint(x: 260, y: 56)) }
        fill(c, 0xFFD83D, circle(256, 262, 190, 182))
        for side in [-1.0, 1.0] as [CGFloat] {
            fill(c, 0xF5B921, circle(256 + side * 176, 292, 36, 62))
            fill(c, 0x1B1B1F, circle(256 + side * 74, 226, 15, 20))
            fill(c, 0xFFA08A, circle(256 + side * 112, 276, 26, 18))
        }
        fill(c, 0xF27A1B, shape { $0.move(to: CGPoint(x: 216, y: 262)); $0.addQuadCurve(to: CGPoint(x: 296, y: 262), control: CGPoint(x: 256, y: 226)); $0.addQuadCurve(to: CGPoint(x: 216, y: 262), control: CGPoint(x: 256, y: 322)) })
    }

    private func frog(_ c: CGContext) {
        for side in [-1.0, 1.0] as [CGFloat] { fill(c, 0x4FBF5B, circle(256 + side * 106, 140, 72)) }
        fill(c, 0x4FBF5B, circle(256, 296, 212, 162))
        fill(c, 0xD9F5C4, circle(256, 372, 146, 76))
        for side in [-1.0, 1.0] as [CGFloat] {
            fill(c, 0xFFFFFF, circle(256 + side * 106, 136, 48))
            fill(c, 0x1B1B1F, circle(256 + side * 102, 140, 25))
            fill(c, 0xFFFFFF, circle(256 + side * 102 + 9, 130, 8))
            fill(c, 0xFF9DA5, circle(256 + side * 160, 290, 28, 18))
        }
        line(c, 0x1D5E2A, 11) { $0.move(to: CGPoint(x: 142, y: 272)); $0.addQuadCurve(to: CGPoint(x: 370, y: 272), control: CGPoint(x: 256, y: 366)) }
    }

    private func ghost(_ c: CGContext) {
        fill(c, 0xF5F3FF, shape { p in
            p.move(to: CGPoint(x: 86, y: 440))
            p.addLine(to: CGPoint(x: 86, y: 220))
            p.addCurve(to: CGPoint(x: 426, y: 220), control1: CGPoint(x: 86, y: -8), control2: CGPoint(x: 426, y: -8))
            p.addLine(to: CGPoint(x: 426, y: 440))
            for i in 0..<4 { let x = 426 - CGFloat(i) * 85; p.addQuadCurve(to: CGPoint(x: x - 85, y: 440), control: CGPoint(x: x - 42, y: i.isMultiple(of: 2) ? 510 : 380)) }
        })
        for side in [-1.0, 1.0] as [CGFloat] { fill(c, 0x2B2440, circle(256 + side * 64, 210, 22, 32)); fill(c, 0xFFB8D2, circle(256 + side * 112, 264, 28, 18)) }
        fill(c, 0x2B2440, circle(256, 296, 28, 36))
        fill(c, 0xFF6B8B, circle(256, 314, 17, 15))
    }

    private func onigiri(_ c: CGContext) {
        let rice = shape { p in
            p.move(to: CGPoint(x: 200, y: 86))
            p.addQuadCurve(to: CGPoint(x: 312, y: 86), control: CGPoint(x: 256, y: 24))
            p.addLine(to: CGPoint(x: 462, y: 362))
            p.addQuadCurve(to: CGPoint(x: 406, y: 456), control: CGPoint(x: 496, y: 452))
            p.addLine(to: CGPoint(x: 106, y: 456))
            p.addQuadCurve(to: CGPoint(x: 50, y: 362), control: CGPoint(x: 16, y: 452))
        }
        fill(c, 0xFDFBF4, rice)
        c.saveGState()
        c.addPath(rice)
        c.clip()
        fill(c, 0x23352C, CGPath(roundedRect: CGRect(x: 172, y: 346, width: 168, height: 130), cornerWidth: 12, cornerHeight: 12, transform: nil))
        c.restoreGState()
        face(c, 256, 256, 62)
        for side in [-1.0, 1.0] as [CGFloat] { fill(c, 0xFFB0A3, circle(256 + side * 108, 292, 26, 17)) }
    }

    private func sun(_ c: CGContext) {
        for index in 0..<12 {
            var turn = CGAffineTransform(translationX: 256, y: 256).rotated(by: CGFloat(index) * .pi / 6)
            fill(c, 0xFF9A1F, shape { $0.move(to: CGPoint(x: -36, y: -150)); $0.addLine(to: CGPoint(x: 0, y: -240)); $0.addLine(to: CGPoint(x: 36, y: -150)) }.copy(using: &turn)!)
        }
        fill(c, 0xFFC928, circle(256, 256, 160))
        face(c, 256, 240, 58, 0x5B2A06)
        for side in [-1.0, 1.0] as [CGFloat] { fill(c, 0xFF8A5C, circle(256 + side * 102, 278, 24, 16)) }
    }

    private func cake(_ c: CGContext) {
        fill(c, 0xF6C98B, CGPath(roundedRect: CGRect(x: 80, y: 236, width: 352, height: 226), cornerWidth: 26, cornerHeight: 26, transform: nil))
        fill(c, 0xFF7E9D, CGPath(rect: CGRect(x: 80, y: 344, width: 352, height: 30), transform: nil))
        fill(c, 0xFFF7F0, shape { p in
            p.move(to: CGPoint(x: 70, y: 226)); p.addQuadCurve(to: CGPoint(x: 442, y: 226), control: CGPoint(x: 256, y: 150))
            for i in 0..<5 { let x = 442 - CGFloat(i) * 74.4; p.addQuadCurve(to: CGPoint(x: x - 74.4, y: 252), control: CGPoint(x: x - 37, y: i.isMultiple(of: 2) ? 344 : 306)) }
        })
        fill(c, 0xF02B3F, shape { $0.move(to: CGPoint(x: 256, y: 196)); $0.addCurve(to: CGPoint(x: 256, y: 72), control1: CGPoint(x: 150, y: 140), control2: CGPoint(x: 190, y: 66)); $0.addCurve(to: CGPoint(x: 256, y: 196), control1: CGPoint(x: 322, y: 66), control2: CGPoint(x: 362, y: 140)) })
        line(c, 0x3FA35B, 14) { $0.move(to: CGPoint(x: 222, y: 72)); $0.addQuadCurve(to: CGPoint(x: 290, y: 72), control: CGPoint(x: 256, y: 92)); $0.move(to: CGPoint(x: 256, y: 80)); $0.addLine(to: CGPoint(x: 256, y: 46)) }
        for (x, y) in [(230, 112), (280, 112), (256, 146)] as [(CGFloat, CGFloat)] { fill(c, 0xFFD9A0, circle(x, y, 5, 7)) }
    }

    private func dog(_ c: CGContext) {
        fill(c, 0xE9B872, circle(256, 270, 186, 180))
        fill(c, 0xFFF3DF, circle(256, 346, 104, 84))
        fill(c, 0xFFF3DF, circle(256, 170, 34, 78))
        for side in [-1.0, 1.0] as [CGFloat] {
            var turn = CGAffineTransform(translationX: 256 + side * 172, y: 240).rotated(by: side * -0.22)
            fill(c, 0x9C6433, circle(0, 0, 50, 116).copy(using: &turn)!)
            fill(c, 0x1B1B1F, circle(256 + side * 74, 250, 17, 21))
            fill(c, 0xFFFFFF, circle(256 + side * 74 + 6, 242, 6))
        }
        fill(c, 0x2B1B12, circle(256, 312, 30, 21))
        fill(c, 0xFF7E8E, circle(256, 384, 24, 32))
        line(c, 0x2B1B12, 9) { $0.move(to: CGPoint(x: 206, y: 350)); $0.addQuadCurve(to: CGPoint(x: 256, y: 352), control: CGPoint(x: 232, y: 380)); $0.addQuadCurve(to: CGPoint(x: 306, y: 350), control: CGPoint(x: 280, y: 380)) }
    }

    private func panda(_ c: CGContext) {
        for side in [-1.0, 1.0] as [CGFloat] { fill(c, 0x26262C, circle(256 + side * 138, 122, 62)) }
        fill(c, 0xFFFFFF, circle(256, 276, 200, 184))
        for side in [-1.0, 1.0] as [CGFloat] {
            var turn = CGAffineTransform(translationX: 256 + side * 82, y: 262).rotated(by: side * 0.5)
            fill(c, 0x26262C, circle(0, 0, 42, 54).copy(using: &turn)!)
            fill(c, 0xFFFFFF, circle(256 + side * 78, 254, 15, 18))
            fill(c, 0x101012, circle(256 + side * 76, 256, 8, 10))
            fill(c, 0xFFB3C1, circle(256 + side * 136, 334, 28, 18))
        }
        fill(c, 0x26262C, circle(256, 326, 22, 15))
        line(c, 0x26262C, 9) { $0.move(to: CGPoint(x: 222, y: 356)); $0.addQuadCurve(to: CGPoint(x: 290, y: 356), control: CGPoint(x: 256, y: 390)) }
    }

    private func penguin(_ c: CGContext) {
        for side in [-1.0, 1.0] as [CGFloat] {
            fill(c, 0xFFA31A, circle(256 + side * 62, 462, 50, 22))
            var turn = CGAffineTransform(translationX: 256 + side * 166, y: 300).rotated(by: side * -0.42)
            fill(c, 0x24406E, circle(0, 0, 34, 98).copy(using: &turn)!)
        }
        fill(c, 0x2F5597, circle(256, 262, 170, 206))
        fill(c, 0xFFFFFF, circle(256, 326, 122, 130))
        for side in [-1.0, 1.0] as [CGFloat] {
            fill(c, 0xFFFFFF, circle(256 + side * 56, 200, 62, 66))
            fill(c, 0x101012, circle(256 + side * 52, 204, 14, 19))
            fill(c, 0xFFB3C1, circle(256 + side * 88, 252, 22, 14))
        }
        fill(c, 0xFFA31A, shape { $0.move(to: CGPoint(x: 222, y: 236)); $0.addQuadCurve(to: CGPoint(x: 290, y: 236), control: CGPoint(x: 256, y: 212)); $0.addQuadCurve(to: CGPoint(x: 222, y: 236), control: CGPoint(x: 256, y: 290)) })
    }

    private func pig(_ c: CGContext) {
        for side in [-1.0, 1.0] as [CGFloat] { fill(c, 0xF07C9B, shape { $0.move(to: CGPoint(x: 256 + side * 70, y: 126)); $0.addQuadCurve(to: CGPoint(x: 256 + side * 186, y: 70), control: CGPoint(x: 256 + side * 120, y: 60)); $0.addQuadCurve(to: CGPoint(x: 256 + side * 166, y: 210), control: CGPoint(x: 256 + side * 206, y: 150)) }) }
        fill(c, 0xFFAFC5, circle(256, 280, 200, 180))
        fill(c, 0xF07C9B, circle(256, 316, 80, 56))
        for side in [-1.0, 1.0] as [CGFloat] {
            fill(c, 0x9E3557, circle(256 + side * 28, 316, 12, 20))
            fill(c, 0x1B1B1F, circle(256 + side * 92, 238, 15, 20))
            fill(c, 0xFF8AA8, circle(256 + side * 148, 312, 26, 18))
        }
        line(c, 0x9E3557, 9) { $0.move(to: CGPoint(x: 218, y: 396)); $0.addQuadCurve(to: CGPoint(x: 294, y: 396), control: CGPoint(x: 256, y: 426)) }
    }

    private func octopus(_ c: CGContext) {
        for (x, bend) in [(116, -46), (188, -20), (256, 0), (324, 20), (396, 46)] as [(CGFloat, CGFloat)] {
            line(c, 0xE8432E, 58) { $0.move(to: CGPoint(x: 256 + (x - 256) * 0.7, y: 340)); $0.addQuadCurve(to: CGPoint(x: x + bend, y: 446), control: CGPoint(x: x, y: 440)) }
        }
        fill(c, 0xFF5A45, circle(256, 226, 178, 176))
        face(c, 256, 230, 68, 0x4A0F0A)
        fill(c, 0xFFB09C, circle(256, 292, 34, 28))
        fill(c, 0x7A1A12, circle(256, 292, 17, 14))
        for side in [-1.0, 1.0] as [CGFloat] { fill(c, 0xFF9A85, circle(256 + side * 118, 272, 28, 19)) }
    }

    private func star(_ c: CGContext) {
        let points = (0..<10).map { i -> CGPoint in
            let angle = CGFloat(i) * .pi / 5 - .pi / 2, reach: CGFloat = i.isMultiple(of: 2) ? 196 : 112
            return CGPoint(x: 256 + cos(angle) * reach, y: 268 + sin(angle) * reach)
        }
        let body = shape { $0.addLines(between: points) }
        fill(c, 0xFFCF24, body.union(body.copy(strokingWithWidth: 62, lineCap: .round, lineJoin: .round, miterLimit: 1)))
        face(c, 256, 262, 50, 0x5B3A06)
        for side in [-1.0, 1.0] as [CGFloat] { fill(c, 0xFF9B3D, circle(256 + side * 92, 296, 23, 15)) }
    }

    private func strawberry(_ c: CGContext) {
        fill(c, 0xF5304A, shape { p in
            p.move(to: CGPoint(x: 256, y: 474))
            p.addCurve(to: CGPoint(x: 256, y: 136), control1: CGPoint(x: 30, y: 392), control2: CGPoint(x: 22, y: 86))
            p.addCurve(to: CGPoint(x: 256, y: 474), control1: CGPoint(x: 490, y: 86), control2: CGPoint(x: 482, y: 392))
        })
        for (x, y) in [(126, 214), (386, 214), (160, 340), (352, 340), (212, 410), (300, 410), (206, 196), (306, 196)] as [(CGFloat, CGFloat)] { fill(c, 0xFFE08A, circle(x, y, 7, 11)) }
        for index in 0..<5 {
            var turn = CGAffineTransform(translationX: 256, y: 126).rotated(by: CGFloat(index - 2) * 0.62)
            fill(c, 0x45B05A, circle(0, -4, 28, 74).copy(using: &turn)!)
        }
        line(c, 0x2F8A45, 16) { $0.move(to: CGPoint(x: 256, y: 100)); $0.addQuadCurve(to: CGPoint(x: 280, y: 40), control: CGPoint(x: 254, y: 60)) }
        face(c, 256, 280, 56, 0x5B0A1D)
    }

    private func ramen(_ c: CGContext) {
        for side in [0, 1] as [CGFloat] { line(c, 0xA8622E, 13) { $0.move(to: CGPoint(x: 300 + side * 34, y: 230)); $0.addLine(to: CGPoint(x: 410 + side * 46, y: 40 + side * 22)) } }
        fill(c, 0xD7352E, shape { p in p.move(to: CGPoint(x: 40, y: 236)); p.addLine(to: CGPoint(x: 472, y: 236)); p.addCurve(to: CGPoint(x: 330, y: 446), control1: CGPoint(x: 466, y: 350), control2: CGPoint(x: 410, y: 420)); p.addLine(to: CGPoint(x: 182, y: 446)); p.addCurve(to: CGPoint(x: 40, y: 236), control1: CGPoint(x: 102, y: 420), control2: CGPoint(x: 46, y: 350)) })
        fill(c, 0xA82420, CGPath(roundedRect: CGRect(x: 180, y: 436, width: 152, height: 34), cornerWidth: 12, cornerHeight: 12, transform: nil))
        fill(c, 0xA82420, circle(256, 236, 216, 54))
        fill(c, 0xF4B95A, circle(256, 238, 194, 42))
        for y in [226, 242, 258] as [CGFloat] { line(c, 0xFFE9A6, 8) { p in p.move(to: CGPoint(x: 110, y: y)); for i in 0..<4 { p.addQuadCurve(to: CGPoint(x: 160 + CGFloat(i) * 50, y: y), control: CGPoint(x: 135 + CGFloat(i) * 50, y: y + (i.isMultiple(of: 2) ? 12 : -12))) } } }
        fill(c, 0xFFFFFF, circle(176, 214, 46, 30))
        line(c, 0xFF7EA0, 8) { $0.addArc(center: CGPoint(x: 176, y: 214), radius: 13, startAngle: 0, endAngle: 5, clockwise: false) }
        fill(c, 0xFFF8EA, circle(330, 222, 42, 28))
        fill(c, 0xFFB31A, circle(330, 222, 21, 15))
        face(c, 256, 336, 48, 0x4A0F0A)
    }

    // MARK: 記号

    private func anger(_ c: CGContext) {
        for index in 0..<4 {
            var turn = CGAffineTransform(translationX: 256, y: 256).rotated(by: CGFloat(index) * .pi / 2 + 0.12)
            let bend = CGMutablePath()
            bend.move(to: CGPoint(x: 58, y: -206)); bend.addQuadCurve(to: CGPoint(x: 206, y: -58), control: CGPoint(x: 62, y: -62))
            fill(c, 0xE5232E, bend.copy(strokingWithWidth: 54, lineCap: .round, lineJoin: .round, miterLimit: 1).copy(using: &turn)!)
        }
    }

    private func drop(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        fill(c, 0x4DB8FF, shape { p in
            p.move(to: CGPoint(x: x, y: y - r * 1.6))
            p.addCurve(to: CGPoint(x: x, y: y + r), control1: CGPoint(x: x + r * 0.5, y: y - r * 0.7), control2: CGPoint(x: x + r * 1.7, y: y + r))
            p.addCurve(to: CGPoint(x: x, y: y - r * 1.6), control1: CGPoint(x: x - r * 1.7, y: y + r), control2: CGPoint(x: x - r * 0.5, y: y - r * 0.7))
        })
        fill(c, 0xDDF3FF, circle(x - r * 0.34, y + r * 0.22, r * 0.17, r * 0.27))
    }

    private func blush(_ c: CGContext) {
        for side in [-1.0, 1.0] as [CGFloat] {
            fill(c, 0xFFA3B8, circle(256 + side * 144, 256, 100, 66))
            for step in [-1.0, 0.0, 1.0] as [CGFloat] { line(c, 0xF0476F, 13) { $0.move(to: CGPoint(x: 256 + side * 144 + step * 42 + 13, y: 228)); $0.addLine(to: CGPoint(x: 256 + side * 144 + step * 42 - 13, y: 284)) } }
        }
    }

    private func notes(_ c: CGContext) {
        line(c, 0x7C5CFF, 24) { $0.move(to: CGPoint(x: 138, y: 372)); $0.addLine(to: CGPoint(x: 138, y: 132)); $0.addLine(to: CGPoint(x: 306, y: 92)); $0.addLine(to: CGPoint(x: 306, y: 332)) }
        line(c, 0x7C5CFF, 30) { $0.move(to: CGPoint(x: 138, y: 180)); $0.addLine(to: CGPoint(x: 306, y: 140)) }
        fill(c, 0x7C5CFF, circle(104, 376, 46, 36))
        fill(c, 0x7C5CFF, circle(272, 336, 46, 36))
        line(c, 0xFF5C94, 20) { $0.move(to: CGPoint(x: 432, y: 432)); $0.addLine(to: CGPoint(x: 432, y: 270)); $0.addQuadCurve(to: CGPoint(x: 480, y: 340), control: CGPoint(x: 484, y: 296)) }
        fill(c, 0xFF5C94, circle(402, 434, 40, 31))
    }

    private func sleepy(_ c: CGContext) {
        for (x, y, s, width) in [(70, 300, 130, 34), (220, 170, 110, 29), (366, 60, 86, 23)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            line(c, 0x4B6BFB, width) { $0.move(to: CGPoint(x: x, y: y)); $0.addLine(to: CGPoint(x: x + s, y: y)); $0.addLine(to: CGPoint(x: x, y: y + s * 1.1)); $0.addLine(to: CGPoint(x: x + s, y: y + s * 1.1)) }
        }
    }

    private func idea(_ c: CGContext) {
        for index in -2...2 {
            var turn = CGAffineTransform(translationX: 256, y: 250).rotated(by: CGFloat(index) * .pi / 4.6)
            let ray = CGMutablePath()
            ray.move(to: CGPoint(x: 0, y: -186)); ray.addLine(to: CGPoint(x: 0, y: -226))
            fill(c, 0xFFB31A, ray.copy(strokingWithWidth: 22, lineCap: .round, lineJoin: .round, miterLimit: 1).copy(using: &turn)!)
        }
        fill(c, 0xFFD83D, circle(256, 250, 138).union(CGPath(roundedRect: CGRect(x: 194, y: 320, width: 124, height: 84), cornerWidth: 20, cornerHeight: 20, transform: nil)))
        line(c, 0xF08A12, 12) { $0.move(to: CGPoint(x: 232, y: 392)); $0.addLine(to: CGPoint(x: 212, y: 262)); $0.addLine(to: CGPoint(x: 256, y: 290)); $0.addLine(to: CGPoint(x: 300, y: 262)); $0.addLine(to: CGPoint(x: 280, y: 392)) }
        fill(c, 0x8A93A6, CGPath(roundedRect: CGRect(x: 200, y: 402, width: 112, height: 62), cornerWidth: 18, cornerHeight: 18, transform: nil))
        line(c, 0x5F6779, 9) { $0.move(to: CGPoint(x: 206, y: 432)); $0.addLine(to: CGPoint(x: 306, y: 432)) }
    }
}
