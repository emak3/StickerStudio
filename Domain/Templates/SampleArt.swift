import CoreGraphics
import Foundation

/// アプリ独自の絵。テンプレートの見本と素材に使う。idは保存した作品に入るので、変えない。
struct SampleArt: RawRepresentable, Hashable, Codable, Sendable, ExpressibleByStringLiteral {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }
    init(stringLiteral value: String) { rawValue = value }

    enum Group: String, Codable, CaseIterable, Identifiable, Sendable {
        case effects, animals, food, nature, places, events, things, faces, marks
        /// 写真の頭を乗せる体。素材としては並べない。
        case poses
        static var allCases: [Group] { [.effects, .animals, .food, .nature, .places, .events, .things, .faces, .marks] }
        var id: Self { self }
        var displayName: String {
            switch self {
            case .effects: "漫符とふきだし"
            case .animals: "どうぶつ"
            case .food: "食べもの"
            case .nature: "自然"
            case .places: "乗り物と場所"
            case .events: "行事"
            case .things: "もの"
            case .faces: "表情"
            case .marks: "手と記号"
            case .poses: "ポーズ"
            }
        }
    }

    private struct Entry: Decodable { let id: SampleArt; let name: String; let group: Group }
    private static let catalog = Bundle.main.url(forResource: "art-catalog", withExtension: "json").flatMap { try? JSONDecoder().decode([Entry].self, from: Data(contentsOf: $0)) } ?? []
    private static let entries = Dictionary(catalog.map { ($0.id, $0) }) { first, _ in first }

    /// 選んで使える素材。
    static let allCases = catalog.filter { $0.group != .poses }.map(\.id)
    static func all(in group: Group) -> [SampleArt] { catalog.filter { $0.group == group }.map(\.id) }

    var displayName: String { Self.entries[self]?.name ?? "素材" }

    /// 画像にしたときの大きさ。大きく表示してもぼけないよう、座標の2倍にする。
    static let side = 1_024

    /// 512四方の座標に描く処理。
    func artist(_ palette: StickerPalette? = nil) throws -> (CGContext) -> Void {
        if let drawn = DrawnArt(rawValue: rawValue) { return drawn.draw }
        guard let url = Bundle.main.url(forResource: "art-\(rawValue)", withExtension: "svg") else { throw ImageError.corrupted }
        guard let palette else { return try VectorArt(svg: Data(contentsOf: url)).draw }
        let text = try palette.replacements.reduce(String(contentsOf: url, encoding: .utf8)) { $0.replacing($1.from, with: $1.to) }
        return try VectorArt(svg: Data(text.utf8)).draw
    }

    func raster(side: Int = Self.side) throws -> Raster {
        let draw = try artist()
        return try Raster(size: CGSize(width: side, height: side)) { $0.scaleBy(x: CGFloat(side) / 512, y: CGFloat(side) / 512); draw($0) }
    }
}

extension SampleArt {
    /// 写真を選ぶ前の見本。頭だけと、全身。
    static func sampleHead(_ pose: StickerPose) -> SampleArt {
        switch pose {
        case .cry, .sad, .sorry, .cold, .hungry, .tired: "ps-sample-sad"
        case .angry, .no, .sulk: "ps-sample-angry"
        case .shock, .surprise, .hot: "ps-sample-shock"
        case .sleep, .sleepy, .bath, .tea, .please: "ps-sample-calm"
        case .think, .question, .work, .whisper, .peek: "ps-sample-think"
        default: "ps-sample"
        }
    }
    static func model(_ pose: StickerPose) -> SampleArt { SampleArt(rawValue: "ps-model-\(pose.rawValue)") }
    static let flower: SampleArt = "flower"
    static let cat: SampleArt = "cat"
    static let fish: SampleArt = "fish"
    static let mushroom: SampleArt = "mushroom"
    static let cherry: SampleArt = "cherry"
    static let cup: SampleArt = "cup"
    static let bear: SampleArt = "bear"
    static let rabbit: SampleArt = "rabbit"
    static let chick: SampleArt = "chick"
    static let frog: SampleArt = "frog"
    static let ghost: SampleArt = "ghost"
    static let onigiri: SampleArt = "onigiri"
    static let sun: SampleArt = "sun"
    static let cake: SampleArt = "cake"
    static let dog: SampleArt = "dog"
    static let panda: SampleArt = "panda"
    static let penguin: SampleArt = "penguin"
    static let pig: SampleArt = "pig"
    static let octopus: SampleArt = "octopus"
    static let star: SampleArt = "star"
    static let strawberry: SampleArt = "strawberry"
    static let ramen: SampleArt = "ramen"
}
