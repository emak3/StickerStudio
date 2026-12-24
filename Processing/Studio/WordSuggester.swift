import CoreGraphics
import Foundation
import FoundationModels

/// 絵に合う言葉を、端末の中のApple Intelligenceで選ぶ。画像は外に送らない。
///
/// 自由に作らせると、スタンプらしくない言葉が混ざる。アプリに入っている言葉の中から選ばせて、そのまま使える言葉だけを出す。
enum WordSuggester {
    static let count = 6
    /// ポーズのスタンプに使っている言葉。
    static let words: [String] = {
        var seen = Set<String>()
        return StickerSet.all.flatMap(\.rows).map(\.name).filter { seen.insert($0).inserted }
    }()

    /// 画像を見て答えられる端末か。iOS 26や、Apple Intelligenceがオフのときはfalse。
    static var isAvailable: Bool {
        guard #available(iOS 27.0, *) else { return false }
        let model = SystemLanguageModel.default
        return model.isAvailable && model.capabilities.contains(.vision) && model.supportsLocale(Locale(identifier: "ja_JP"))
    }

    /// 似合う順の言葉。選べなかったときは空。
    static func suggest(for image: CGImage) async -> [String] {
        guard #available(iOS 27.0, *), isAvailable else { return [] }
        do {
            let word = DynamicGenerationSchema(name: "Word", anyOf: words)
            let root = DynamicGenerationSchema(name: "Words", properties: [
                .init(name: "mood", description: "絵の表情やしぐさ、雰囲気を短く", schema: .init(type: String.self)),
                .init(name: "words", description: "合う順に並べた、違う意味の言葉", schema: .init(arrayOf: word, minimumElements: count, maximumElements: count)),
            ])
            let session = LanguageModelSession(instructions: "絵に写っているものの表情、しぐさ、雰囲気を見て、トークで送るスタンプに添える言葉を選びます。")
            let answer = try await session.respond(schema: GenerationSchema(root: root, dependencies: [])) {
                "この絵にいちばん似合う言葉を、似合う順に\(count)個選んでください。同じ言葉は選ばないでください。"
                Attachment(image)
            }
            var seen = Set<String>()
            return try answer.content.value([String].self, forProperty: "words").filter { seen.insert($0).inserted }
        } catch { return [] } // 提案がなくても、自分で入力できる。
    }
}
