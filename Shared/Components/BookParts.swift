import SwiftUI

/// 紙と金具の色。画面の部品ではなく物として見せるので、暗い画面でも別の素材の色にする。
enum Paper {
    /// シールシートの表面。
    static let vinyl = tone((0.995, 0.995, 0.99), (0.80, 0.80, 0.79))
    /// はがすと見える、つるつるの剥離紙。
    static let liner = tone((0.965, 0.89, 0.69), (0.66, 0.59, 0.42))
    static let linerLine = tone((0.90, 0.79, 0.53), (0.55, 0.48, 0.32))
    /// 編集画面に敷く、カッティングマット。
    static let mat = tone((0.70, 0.81, 0.76), (0.09, 0.19, 0.16))
    static let matLine = tone((0.80, 0.89, 0.85), (0.15, 0.27, 0.23))
    /// 手帳のページ。色は設定で選ぶ。暗い画面では、黒い紙の手帳にする。
    @MainActor static var leaf: Color { page(1) }
    @MainActor static var underLeaf: Color { page(0.92) }
    @MainActor static var dot: Color { page(0.8, dark: 1.8) }
    static let hole = tone((0.45, 0.42, 0.38), (0.03, 0.03, 0.03))
    static let label = tone((0.985, 0.985, 0.985), (0.88, 0.88, 0.87))

    @MainActor private static func page(_ scale: Double, dark: Double? = nil) -> Color {
        let paper = Preferences.shared.paper, light = paper.light, night = paper.dark, dark = dark ?? scale * 0.8 + 0.2 * (scale == 1 ? 1 : 0.4)
        return tone((light.0 * scale, light.1 * scale, light.2 * scale), (night.0 * dark, night.1 * dark, night.2 * dark))
    }

    private static func tone(_ light: (Double, Double, Double), _ dark: (Double, Double, Double)) -> Color {
        Color(uiColor: UIColor { let c = $0.userInterfaceStyle == .dark ? dark : light; return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1) })
    }
}

extension View {
    /// 動かない重なりを1枚の絵にまとめる。上のスタンプが動くたびに、影や質感を描き直さないようにする。
    func flattened(margin: CGFloat) -> some View { padding(margin).drawingGroup().padding(-margin) }
}

/// 紙に印刷した罫線。長いページでも軽いよう、小さな絵を敷き詰める。
struct PageLines: View {
    let ruling: PageRuling
    private static let tiles: [PageRuling: UIImage] = Dictionary(uniqueKeysWithValues: PageRuling.allCases.map { ruling in
        let side: CGFloat = switch ruling { case .dots, .plain: 12; case .grid: 16; case .lines: 26 }
        return (ruling, UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            switch ruling {
            case .dots: context.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: 1.3, height: 1.3))
            case .grid: context.fill(CGRect(x: 0, y: 0, width: side, height: 0.5)); context.fill(CGRect(x: 0, y: 0, width: 0.5, height: side))
            case .lines: context.fill(CGRect(x: 0, y: side - 0.6, width: side, height: 0.6))
            case .plain: break
            }
        })
    })

    var body: some View {
        if ruling != .plain, let tile = Self.tiles[ruling], let image = tile.cgImage {
            Image(decorative: image, scale: tile.scale).renderingMode(.template).resizable(resizingMode: .tile).foregroundStyle(Paper.dot).accessibilityHidden(true)
        }
    }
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

/// 紙の表。罫線、ざらつき、綴じた側の影、リングの穴。
struct PageFace: View {
    let rings: [CGFloat]
    var isLeft = false
    var isPrinted = true

    var body: some View {
        Paper.leaf
            .overlay { if isPrinted { PageLines(ruling: Preferences.shared.ruling).padding(isLeft ? .trailing : .leading, 24).padding(10) } }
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
    var body: some View { PageFace(rings: rings, isLeft: true, isPrinted: false).allowsHitTesting(false) }
}

/// 金属のリングの、手前に見える半分。両端は穴の奥へ沈む。
struct RingWire: View {
    let length: CGFloat
    var thickness: CGFloat = 5.5

    var body: some View {
        Capsule().fill(LinearGradient(colors: Preferences.shared.ring.colors, startPoint: .top, endPoint: .bottom))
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

/// 表紙の厚紙。色は、パックの絵から取る。
struct CoverBoard: View {
    /// 閉じた表紙か、開いて見える右と左の内側か。
    enum Form { case closed, openRight, openLeft }
    let tone: CoverTone
    var form = Form.closed
    @Environment(\.colorScheme) private var colorScheme
    private static let radius: CGFloat = 14

    var body: some View {
        let isLeft = form == .openLeft, shape = LeafShape(isLeft: isLeft, radius: Self.radius)
        Desk(tone: tone).boardColor(colorScheme)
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
    var style = Font.TextStyle.title2

    var body: some View {
        Text(title).font(.notebook(style)).lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.center).foregroundStyle(DS.Palette.ink)
            .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.s).background(Paper.label, in: .rect(cornerRadius: 5)).shadow(color: .black.opacity(0.22), radius: 1.5, y: 1)
    }
}

/// 手帳を置く机。手帳の色を引き立てるよう、表紙より淡くする。
struct Desk: View {
    let tone: CoverTone
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        switch tone { case .pack(let url): PackBackdrop(url: url); case .craft: PackTone(hue: 0.095).color(colorScheme) }
    }
}

extension View {
    /// 机の淡い色を、厚紙の濃さにする。
    func boardColor(_ scheme: ColorScheme) -> some View { saturation(scheme == .dark ? 1.9 : 2.4).brightness(scheme == .dark ? 0.14 : -0.1) }
}

/// 表紙の色の決め方。
enum CoverTone: Hashable {
    /// パックの絵から取る。
    case pack(URL)
    /// 手帳のデザインを選ぶときの見本。
    case craft
}

/// シールの台紙。上に、店でつるすための穴がある。
struct SheetBoard: View {
    private static let radius: CGFloat = 12, hole = CGSize(width: 34, height: 8)

    var body: some View {
        Rectangle().fill(Paper.vinyl).mask {
            GeometryReader { proxy in
                Path {
                    $0.addRoundedRect(in: CGRect(origin: .zero, size: proxy.size), cornerSize: CGSize(width: Self.radius, height: Self.radius), style: .continuous)
                    $0.addPath(Capsule().path(in: CGRect(x: (proxy.size.width - Self.hole.width) / 2, y: 9, width: Self.hole.width, height: Self.hole.height)))
                }
                .fill(style: FillStyle(eoFill: true))
            }
        }
        .compositingGroup().shadow(color: .black.opacity(0.2), radius: 1, y: 1).shadow(DS.Shadow.cut).accessibilityHidden(true)
    }
}
