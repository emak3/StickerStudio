import Foundation

/// ホームのカード1枚分。場面に合うスタンプを、絵と言葉を決めてまとめたもの。
struct StickerCollection: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let color: RGBAColor
    let stickers: [StickerTemplate]
    /// 主役のまわりに置くもの。
    let companions: [StickerTemplate]
    /// 写真の顔を乗せて作るポーズか。
    var isPosed = false

    /// 言葉とポーズの組。
    init(_ set: StickerSet) {
        let stickers = set.stickers
        (id, title, subtitle, color, self.stickers, isPosed) = (Self.setID(set), set.title, "写真の顔でつくるポーズ", .hex(set.color), Self.moving(stickers, .dance), true)
        companions = [StickerPose.hearteyes, .yay, .laugh, .surprise, .good, .dance].filter { $0 != set.rows.first?.pose }.prefix(5).map { .posed($0, id: "pose-\($0.rawValue)", name: "", scale: 0.96, shift: 0) }
    }

    /// 主役の動き。カードで動いているとおりのスタンプができる。
    private static let motions: [String: MotionPreset] = ["xmas": .swing, "newyear": .hop, "yearend": .nod, "valentine": .beat, "graduate": .hop, "sakura": .float, "summer": .bounce, "halloween": .float,
                                                          "morning": .hop, "daytime": .bounce, "evening": .nod, "night": .float, "work": .nod, "oshi": .beat, "food": .bounce, "reaction": .shake, "friends": .dance]

    private static func moving(_ stickers: [StickerTemplate], _ motion: MotionPreset) -> [StickerTemplate] {
        var stickers = stickers
        if !stickers.isEmpty, stickers[0].motion == nil { stickers[0].motion = motion }
        return stickers
    }

    static func setID(_ set: StickerSet) -> String { "set-\(set.id)" }
    private init(_ id: String, _ title: String, _ subtitle: String, _ hex: UInt32, friends: [SampleArt], _ items: [(id: String, art: SampleArt, words: String)]) {
        (self.id, self.title, self.subtitle, self.color, companions) = (id, title, subtitle, .hex(hex), friends.map(StickerTemplate.plain))
        stickers = Self.moving(items.compactMap { item in
            guard var template = StickerTemplate.find(item.id)?.saying(item.words) else { return nil }
            template.art = item.art
            return template
        }, Self.motions[id] ?? .swing)
    }

    /// 季節、ポーズ、時間帯、日替わりの順に並べる。同じ日の同じ時間帯なら、いつ開いても同じになる。
    static func today(_ date: Date = .now, calendar: Calendar = .current) -> [String] {
        let parts = calendar.dateComponents([.month, .day, .hour], from: date)
        let days = calendar.dateComponents([.day], from: .distantPast, to: date).day ?? 0
        let lead = [season(parts.month ?? 1, parts.day ?? 1), time(parts.hour ?? 12)].compactMap(\.self)
        let rest = (0..<(4 - lead.count)).map { everyday[(days + $0) % everyday.count] }
        var ids = lead + rest
        ids.insert(setID(StickerSet.all[days % StickerSet.all.count]), at: 1)
        return ids
    }

    static let everyday = ["work", "oshi", "food", "reaction", "friends"]

    static func time(_ hour: Int) -> String {
        switch hour {
        case 5..<11: "morning"
        case 11..<17: "daytime"
        case 17..<21: "evening"
        default: "night"
        }
    }

    static func season(_ month: Int, _ day: Int) -> String? {
        switch (month, day) {
        case (1, ...10): "newyear"
        case (2, ...14): "valentine"
        case (3, _): "graduate"
        case (4, _): "sakura"
        case (7, _), (8, _): "summer"
        case (10, _): "halloween"
        case (12, ...25): "xmas"
        case (12, _): "yearend"
        default: nil
        }
    }

    /// 言葉を収める計算に時間がかかるので、表示する分だけを、1度だけ作る。
    @MainActor private static var made: [String: StickerCollection] = [:]
    static let ids = makers.map(\.id)

    @MainActor static func find(_ id: String) -> StickerCollection? {
        if let collection = made[id] { return collection }
        let collection = id.hasPrefix("set-") ? StickerSet.find(String(id.dropFirst(4))).map(StickerCollection.init) : makers.first { $0.id == id }?.make()
        made[id] = collection
        return collection
    }

    private static let makers: [(id: String, make: @Sendable () -> StickerCollection)] = [
        ("xmas", { StickerCollection("xmas", "メリークリスマス", "カードの代わりに送る6つ", 0x14532D, friends: ["santa", "xmastree", "reindeer", "present", "snowman"], [
            ("xmas", .bear, ""), ("yoiotoshi", .penguin, "メリクリ"), ("tanabata", .star, "聖なる夜に"), ("cafe", .cake, "ケーキたべよ"), ("thanks", .rabbit, "だいすき"), ("night", .ghost, "サンタまだ？")]) }),
        ("newyear", { StickerCollection("newyear", "あけましておめでとう", "新年のあいさつに", 0xC81E2B, friends: ["daruma", "kagamimochi", "kadomatsu", "manekineko", .flower], [
            ("newyear", .onigiri, ""), ("yoiotoshi", .penguin, "ことしもよろしく"), ("saikou", .sun, "謹賀新年"), ("morning", .sun, "初日の出"), ("nemui", .bear, "寝正月"), ("okawari", .pig, "おもち！")]) }),
        ("yearend", { StickerCollection("yearend", "よいお年を", "今年のうちに、ありがとう", 0x7F1D1D, friends: ["bell", "daruma", .ramen, "snowman", .cat], [
            ("yoiotoshi", .penguin, ""), ("itadakimasu", .ramen, "年越しそば"), ("thanks", .cat, "一年ありがとう"), ("shime", .octopus, "大掃除まだ"), ("ohisashi", .panda, "来年もよろしく"), ("night", .ghost, "除夜の鐘")]) }),
        ("valentine", { StickerCollection("valentine", "好き、を送ろう", "照れずに伝わるひとこと", 0xE11D63, friends: ["pinkheart", "chocolate", "loveletter", "rose", .cat], [
            ("valentine", .bear, ""), ("thanks", .cat, "だいすき"), ("oshi", .rabbit, "すきです"), ("cafe", .cake, "チョコちょうだい"), ("toutoi", .panda, "すき"), ("ohisashi", .strawberry, "あげる")]) }),
        ("graduate", { StickerCollection("graduate", "卒業おめでとう", "新しい一歩に、ことばを", 0xB83280, friends: ["gradcap", "sakura", "diploma", .rabbit, .dog], [
            ("graduate", .panda, ""), ("matane", .dog, "またね"), ("thanks", .cat, "ありがとう"), ("saikou", .sun, "最高の仲間"), ("tasukete", .fish, "さみしい"), ("sugosugi", .chick, "おめでとう")]) }),
        ("sakura", { StickerCollection("sakura", "春、はじまる", "はじめましての季節に", 0xC9366F, friends: ["sakura", "dango", .chick, "butterfly", "tulip"], [
            ("hajime", .panda, ""), ("konnichiwa", .penguin, "よろしくね"), ("graduate", .rabbit, "お花見しよ"), ("itadakimasu", .onigiri, "お花見弁当"), ("matane", .dog, "またあした"), ("nemui", .bear, "春眠い")]) }),
        ("summer", { StickerCollection("summer", "夏が来た", "暑い日の、涼しいひとこと", 0x0277B5, friends: ["watermelon", "sunflower", "shavedice", "goldfish", "palm"], [
            ("summer", .sun, ""), ("tasukete", .fish, "とける"), ("konnichiwa", .penguin, "すずしい"), ("tanabata", .star, "花火いこ"), ("okawari", .strawberry, "かき氷！"), ("seefu", .octopus, "海いこ")]) }),
        ("halloween", { StickerCollection("halloween", "ハロウィーンの夜", "おばけと一緒に、いたずらを", 0x4C1D95, friends: ["jackolantern", "bat", "witchhat", "candy", "skull"], [
            ("halloween", .ghost, ""), ("shime", .octopus, "おばけだぞ"), ("welcome", .cat, "お菓子ください"), ("kamisama", .star, "魔"), ("nande", .mushroom, "いたずら？"), ("bakusho", .pig, "変装中")]) }),
        ("morning", { StickerCollection("morning", "おはようの一枚", "起きたら、まず送りたい", 0x0369A1, friends: [.chick, .cup, .cat, .flower, .rabbit], [
            ("morning", .sun, ""), ("ittekimasu", .chick, ""), ("nemui", .bear, "まだ眠い"), ("cafe", .cup, "コーヒー淹れた"), ("tasukete", .fish, "寝坊した"), ("konnichiwa", .penguin, "起きてる？")]) }),
        ("daytime", { StickerCollection("daytime", "お昼、なに食べる？", "おなかがすいたら、このひとこと", 0xC2410C, friends: [.ramen, .strawberry, .cup, .cake, .octopus], [
            ("umai", .onigiri, "おなかすいた"), ("itadakimasu", .ramen, ""), ("okawari", .pig, ""), ("cafe", .cup, ""), ("kyukei", .cake, "おやつ"), ("tasukete", .fish, "午後ねむい")]) }),
        ("evening", { StickerCollection("evening", "今日もおつかれさま", "がんばった人に送りたい", 0x4338CA, friends: [.bear, .star, .cat, .cup, .panda], [
            ("teiji", .chick, "おつかれさま"), ("welcome", .cat, ""), ("umai", .onigiri, "ごはん行こ"), ("saikou", .sun, "やりきった"), ("tadaima", .bear, ""), ("oshi", .rabbit, "えらい！")]) }),
        ("night", { StickerCollection("night", "おやすみの前に", "静かな夜の、やさしいひとこと", 0x1E1B4B, friends: [.star, .rabbit, .bear, .cat, .penguin], [
            ("night", .ghost, ""), ("nemui", .bear, ""), ("tanabata", .star, "いい夢を"), ("cafe", .cup, "夜ふかし中"), ("toutoi", .panda, "またあした"), ("ohisashi", .rabbit, "だいすき")]) }),
        ("work", { StickerCollection("work", "仕事で使える", "そのまま返せる6つの返事", 0x1D4ED8, friends: [.dog, .chick, .cup, .bear, .octopus], [
            ("shochi", .penguin, ""), ("kakunin", .dog, ""), ("kaigi", .bear, ""), ("teiji", .chick, ""), ("shime", .octopus, ""), ("kyukei", .cup, "")]) }),
        ("oshi", { StickerCollection("oshi", "推しは、尊い", "あふれる気持ちを、そのまま", 0xBE185D, friends: [.star, .panda, .cherry, .sun, .flower], [
            ("oshi", .rabbit, ""), ("toutoi", .panda, ""), ("saikou", .sun, ""), ("kamisama", .star, ""), ("genba", .panda, ""), ("uchiwa", .star, "")]) }),
        ("food", { StickerCollection("food", "おいしいは正義", "ごはんの誘いも、感想も", 0xDC2626, friends: [.onigiri, .strawberry, .cake, .pig, .cup], [
            ("itadakimasu", .ramen, ""), ("umai", .onigiri, ""), ("diet", .strawberry, ""), ("okawari", .pig, ""), ("cafe", .cup, ""), ("menu", .cake, "ごちそうさま")]) }),
        ("reaction", { StickerCollection("reaction", "ひとことで伝わる", "返事に迷ったら", 0x7C3AED, friends: [.octopus, .pig, .frog, .penguin, .ghost], [
            ("sugosugi", .dog, ""), ("bakusho", .pig, ""), ("nande", .octopus, ""), ("shiranai", .frog, ""), ("seefu", .penguin, ""), ("ukeru", .rabbit, "")]) }),
        ("friends", { StickerCollection("friends", "友だちに送ろう", "ひさしぶりでも、気軽に", 0x0F766E, friends: [.dog, .panda, .cat, .rabbit, .frog], [
            ("ohisashi", .strawberry, ""), ("matane", .dog, ""), ("hajime", .panda, "元気？"), ("thanks", .cat, ""), ("cafe", .cup, "ひま？"), ("ukeru", .rabbit, "")]) }),
    ]
}
