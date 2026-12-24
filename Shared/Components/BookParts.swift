import SwiftUI

/// 紙と金具の色。画面の部品ではなく物として見せるので、暗い画面でも別の素材の色にする。
enum Paper {
    /// シールシートの表面。
    static let vinyl = tone((0.995, 0.995, 0.99), (0.80, 0.80, 0.79))
    /// はがすと見える、つるつるの剥離紙。
    static let liner = tone((0.965, 0.89, 0.69), (0.66, 0.59, 0.42))
    static let linerLine = tone((0.90, 0.79, 0.53), (0.55, 0.48, 0.32))
    /// シール帳のページ。暗い画面では、黒い紙のシール帳にする。
    static let leaf = tone((0.985, 0.975, 0.95), (0.17, 0.165, 0.16))
    static let underLeaf = tone((0.92, 0.905, 0.87), (0.12, 0.115, 0.11))
    static let dot = tone((0.80, 0.78, 0.73), (0.30, 0.295, 0.285))
    static let hole = tone((0.45, 0.42, 0.38), (0.03, 0.03, 0.03))
    static let label = tone((0.985, 0.985, 0.985), (0.88, 0.88, 0.87))
    fileprivate static let metal = [0.97, 0.78, 0.5, 0.82, 0.62].map { Color(white: $0) }

    private static func tone(_ light: (Double, Double, Double), _ dark: (Double, Double, Double)) -> Color {
        Color(uiColor: UIColor { let c = $0.userInterfaceStyle == .dark ? dark : light; return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1) })
    }
}

extension View {
    /// 動かない重なりを1枚の絵にまとめる。上のスタンプが動くたびに、影や質感を描き直さないようにする。
    func flattened(margin: CGFloat) -> some View { padding(margin).drawingGroup().padding(-margin) }
}

/// ページの点線。長いページでも軽いよう、小さな絵を敷き詰める。
struct PageDots: View {
    private static let tile = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 12)).image { context in
        context.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: 1.3, height: 1.3))
    }.withRenderingMode(.alwaysTemplate)

    var body: some View { Image(decorative: Self.tile.cgImage!, scale: Self.tile.scale).renderingMode(.template).resizable(resizingMode: .tile).foregroundStyle(Paper.dot).accessibilityHidden(true) }
}

/// 綴じた側へ、紙が沈む影。
struct BindingShade: View {
    var body: some View { LinearGradient(colors: [.black.opacity(0.13), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 34) }
}

/// 紙と表紙の、細かいざらつき。
struct Grain: View {
    /// 1粒の大きさ。表紙は粗く、紙は細かくする。
    let isCoarse: Bool
    private static let fine = tile(grain: 1, strength: 0.028), coarse = tile(grain: 2, strength: 0.07)

    private static func tile(grain: CGFloat, strength: CGFloat) -> UIImage {
        var random = SystemRandomNumberGenerator()
        let side: CGFloat = 240
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            for x in stride(from: 0, to: side, by: grain) {
                for y in stride(from: 0, to: side, by: grain) {
                    UIColor(white: Bool.random(using: &random) ? 1 : 0, alpha: .random(in: 0...strength, using: &random)).setFill()
                    context.fill(CGRect(x: x, y: y, width: grain, height: grain))
                }
            }
        }
    }

    var body: some View { Image(decorative: (isCoarse ? Self.coarse : Self.fine).cgImage!, scale: 3).resizable(resizingMode: .tile).allowsHitTesting(false).accessibilityHidden(true) }
}

/// 紙と表紙の形。綴じた側の角は四角く、外側の角だけを丸める。
struct LeafShape: Shape {
    var isLeft = false
    var radius: CGFloat = 10
    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(topLeadingRadius: isLeft ? radius : 0, bottomLeadingRadius: isLeft ? radius : 0, bottomTrailingRadius: isLeft ? 0 : radius, topTrailingRadius: isLeft ? 0 : radius, style: .continuous).path(in: rect)
    }
}

/// リングを通す穴。奥が暗く、下の縁に光が当たる。
struct PunchHole: View {
    var diameter: CGFloat = 9
    var body: some View {
        Circle().fill(Paper.hole.shadow(.inner(color: .black.opacity(0.6), radius: 1.2, y: 1.2))).frame(width: diameter, height: diameter)
            .background { Circle().fill(.white.opacity(0.35)).offset(y: 0.8) }
    }
}

/// 紙の表。点線、ざらつき、綴じた側の影、リングの穴。
struct PageFace: View {
    let rings: [CGFloat]
    var isLeft = false
    var hasDots = true

    var body: some View {
        Paper.leaf
            .overlay { if hasDots { PageDots().padding(isLeft ? .trailing : .leading, 24).padding(10) } }
            .overlay { Grain(isCoarse: false) }
            .overlay(alignment: isLeft ? .trailing : .leading) { BindingShade().scaleEffect(x: isLeft ? -1 : 1) }
            .overlay(alignment: isLeft ? .topTrailing : .topLeading) {
                ZStack(alignment: .topLeading) { ForEach(rings, id: \.self) { PunchHole().offset(y: $0 - 4.5) } }.padding(isLeft ? .trailing : .leading, BinderFrame.punch - 4.5)
            }
            .clipShape(LeafShape(isLeft: isLeft)).shadow(color: .black.opacity(0.3), radius: 0.5, y: 0.5).flattened(margin: 2).accessibilityHidden(true)
    }
}

/// 何も貼っていない、紙の裏。
struct PageBack: View {
    let rings: [CGFloat]
    var body: some View { PageFace(rings: rings, isLeft: true, hasDots: false).allowsHitTesting(false) }
}

/// 金属のリングの、手前に見える半分。両端は穴の奥へ沈む。
struct RingWire: View {
    let length: CGFloat
    var thickness: CGFloat = 5.5

    var body: some View {
        Capsule().fill(LinearGradient(colors: Paper.metal, startPoint: .top, endPoint: .bottom))
            .overlay { LinearGradient(stops: [.init(color: .black.opacity(0.5), location: 0), .init(color: .clear, location: 0.22), .init(color: .clear, location: 0.78), .init(color: .black.opacity(0.5), location: 1)], startPoint: .leading, endPoint: .trailing).clipShape(.capsule) }
            .frame(width: length, height: thickness).shadow(color: .black.opacity(0.35), radius: 1.5, y: thickness * 0.35)
    }
}

/// 紙の穴に通した、金属のリング。`length` は表紙から穴までの長さ。
struct BinderRing: View {
    var length: CGFloat = 32
    var thickness: CGFloat = 5.5

    var body: some View { RingWire(length: length, thickness: thickness).background(alignment: .trailing) { PunchHole(diameter: thickness * 1.6).offset(x: thickness * 0.4) } }
}

/// 表紙の厚紙。色はパックの絵から取る。
struct CoverBoard: View {
    /// 閉じた表紙か、開いて見える右と左の内側か。
    enum Form { case closed, openRight, openLeft }
    let tone: URL
    var form = Form.closed
    @Environment(\.colorScheme) private var colorScheme
    private static let radius: CGFloat = 14

    var body: some View {
        let isLeft = form == .openLeft, shape = LeafShape(isLeft: isLeft, radius: Self.radius)
        PackBackdrop(url: tone).saturation(colorScheme == .dark ? 1.9 : 2.4).brightness(colorScheme == .dark ? 0.14 : -0.1)
            .overlay { Grain(isCoarse: true) }
            .overlay(alignment: isLeft ? .trailing : .leading) {
                if form == .closed {
                    // 背の折り目。
                    HStack(spacing: 0) { Color.black.opacity(0.14).frame(width: 1); Color.white.opacity(0.18).frame(width: 1) }.padding(.leading, Self.radius - 1)
                } else {
                    // 開いた背の谷。
                    LinearGradient(colors: [.black.opacity(0.3), .clear], startPoint: isLeft ? .trailing : .leading, endPoint: isLeft ? .leading : .trailing).frame(width: BinderFrame.gap)
                }
            }
            // 厚紙の角に当たる光と影。
            .overlay { shape.stroke(LinearGradient(colors: [.white.opacity(0.7), .clear, .black.opacity(0.36)], startPoint: .top, endPoint: .bottom), lineWidth: 1).padding(isLeft ? .trailing : .leading, form == .closed ? 0 : -2).allowsHitTesting(false) } // 開いた背には縁を出さない。
            .clipShape(shape)
    }
}

/// 表紙に貼った、名前のラベル。
struct CoverLabel: View {
    let title: String
    var font = Font.title2.bold()

    var body: some View {
        Text(title).font(font).lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.center).foregroundStyle(DS.Palette.ink)
            .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.s).background(Paper.label, in: .rect(cornerRadius: 5)).shadow(color: .black.opacity(0.22), radius: 1.5, y: 1)
    }
}
