import CoreGraphics
import Foundation

/// 言葉とポーズを、場面ごとに24種類まとめたもの。1行が1つで、ポーズと言葉を書く。言葉の「/」は改行になる。
struct StickerSet: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let color: UInt32
    let font: String
    let rows: [Row]
    struct Row: Hashable, Sendable {
        let pose: StickerPose
        let words: String
        var name: String { words.replacing("\n", with: "") }
        var isTall: Bool { words.contains("\n") }
    }

    private init(_ id: String, _ title: String, _ color: UInt32, _ font: String, _ list: String) {
        (self.id, self.title, self.color, self.font) = (id, title, color, font)
        rows = list.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            return parts.count == 2 ? StickerPose(rawValue: parts[0]).map { Row(pose: $0, words: parts[1].replacing("/", with: "\n")) } : nil
        }
    }

    static func find(_ id: String) -> StickerSet? { all.first { $0.id == id } }

    /// 写真の頭を乗せて使うスタンプ。
    var stickers: [StickerTemplate] { rows.compactMap { StickerTemplate.find("chara-\(id)-\($0.pose.rawValue)") } }
    static let poseTemplates = all.flatMap { set in set.rows.map(set.posed) }

    private func posed(_ row: Row) -> StickerTemplate {
        let pose = row.pose, isPolite = id == "polite", isTall = row.isTall, isVertical = isVertical(row)
        let words = isVertical ? row.words.map(String.init).joined(separator: "\n") : row.words
        let mood: Lettering = isPolite ? .calm : Lettering(pose)
        var layer = mood.layer(words, limit: isTall ? 0.155 : isVertical ? min(0.165, 0.8 / Double(row.words.count)) : 0.25, room: isPolite ? 0.9 : 0.86, font: isPolite || mood == .think ? font : nil,
                               ink: isPolite || mood == .think ? pose.tone.ink : nil, rotation: isPolite || isTall || isVertical ? 0 : pose.angle) {
            if isVertical || isTall { $0.lineSpacing = -0.15 }
        }
        if isVertical { layer.position = CGPoint(x: 0.15, y: 0.5) } else { layer.settle(top: pose.isLow) }
        var template = StickerTemplate.posed(pose, id: "chara-\(id)-\(pose.rawValue)", name: row.name, scale: isVertical ? 0.82 : isTall ? 0.78 : 0.84,
                                             shift: isVertical ? 0.01 : pose.isLow ? (isTall ? 0.1 : 0.05) : (isTall ? -0.1 : -0.075)) { $0.layers.append(layer) }
        if isVertical { template.slide = 0.1 }
        return template
    }

    /// 横幅のない体の横には、短い言葉を縦に大きく書ける。横棒や小さい字は、縦に並べると読みにくいので避ける。
    private func isVertical(_ row: Row) -> Bool {
        Self.slim.contains(row.pose) && ["yuru", "oshi", "love", "meal", "cheerup"].contains(id) && (2...5).contains(row.words.count) && !row.words.contains { "ー〜…っょゃゅァィゥェォッャュョ、♪♡\n".contains($0) }
    }
    private static let slim: Set<StickerPose> = [.love, .hearteyes, .shy, .sulk, .hungry, .eat, .tea, .please, .flower, .gift, .clap]

    private static let mochi = "MochiyPopOne-Regular", potta = "PottaOne-Regular", hachi = "HachiMaruPop-Regular", rock = "RocknRollOne-Regular", dela = "DelaGothicOne-Regular"

    /// idとポーズは、保存した作品やお気に入りに使うので、後から変えない。1つの組に、同じポーズを2回使わない。
    static let all: [StickerSet] = [
        StickerSet("daily", "毎日つかう返事", 0xC2410C, mochi, """
        hi やっほー
        morning おはよう
        sleep おやすみ
        thanks ありがとう
        sorry ごめんね
        ok OK！
        salute りょうかい！
        good いいね！
        laugh あはは
        cry うわーん
        yay やったー！
        surprise えっ！？
        question なになに？
        think うーん…
        please おねがい！
        no だめー！
        run いまいく！
        eat いただきます
        tea ひとやすみ
        tired つかれた…
        bath おふろ入る
        phone 電話していい？
        clap すごい！
        love だいすき
        """),
        StickerSet("polite", "ていねいな返事", 0x1D4ED8, rock, """
        hi お世話に/なります
        morning おはよう/ございます
        thanks ありがとう/ございます
        sorry 申し訳/ありません
        salute 承知しました
        ok 問題ありません
        please お願い/いたします
        good いいと思います
        think 確認します
        question いかがですか？
        work 対応中です
        run 向かっています
        phone お電話します
        clap さすがです！
        party おめでとう/ございます
        tea お疲れさまです
        sleep お先に/失礼します
        surprise 本当ですか！
        cheer 応援しています
        gift ほんの/気持ちです
        shy 恐れ入ります
        no 難しいです…
        yay 助かりました！
        peek ご確認ください
        """),
        StickerSet("yuru", "ゆるっと返事", 0x0F766E, hachi, """
        hi よっ
        morning おきた
        sleepy ねむ…
        sleep もう寝る
        thanks ありがと〜
        sorry ごめんて
        ok おっけ〜
        good ええやん
        laugh ウケる
        sad しょぼん
        cry ぴえん
        shock まじか…
        sulk ふーんだ
        think どうしよ
        question ん？
        peek じーっ
        eat もぐもぐ
        hungry おなかすいた
        tired もうむり
        bath ごくらく〜
        tea まったり中
        dance ルンルン♪
        cold さむっ
        hot とける〜
        """),
        StickerSet("kansai", "関西弁でいこか", 0xB91C1C, potta, """
        hi まいど！
        morning おはようさん
        thanks おおきに！
        sorry すんません
        ok ええよ〜
        no あかん！
        good ええやん！
        laugh めっちゃ笑う
        angry なんでやねん！
        surprise ほんまに！？
        question どないしたん？
        think 知らんけど
        tired しんどいわ〜
        hungry 腹へったわ
        eat うまいわ〜
        cheers 飲みに行こや
        run 今行くで！
        sleep ほな寝るわ
        love めっちゃ好き
        clap やるやん！
        cry あんまりやわ
        please 頼むわ！
        cheer きばりや！
        cool まかしとき
        """),
        StickerSet("oshi", "推し活スタンプ", 0xBE185D, mochi, """
        hearteyes 尊い…
        love 推ししか/勝たん
        yay 当選した！
        shock 落選した…
        cry 無理、好き
        cheer がんばれー！
        party お誕生日/おめでとう
        surprise 供給きた！
        please 当たります/ように
        run 物販ならぶ
        point 見て！見て！
        dance ライブ楽しい！
        tired 余韻がすごい
        phone 感想きいて！
        thanks 生きててくれて/感謝
        think 遠征費が…
        work 推しのため/働く
        clap ビジュ最高
        gift グッズ届いた！
        sleepy 朝まで見てた
        proud うちの推しです
        peek 待機中
        shy 目が合った
        eat コラボカフェ
        """),
        StickerSet("family", "家族のれんらく", 0x15803D, mochi, """
        hi ただいま！
        morning 起きてる？
        run 今から帰るよ
        phone 電話ちょうだい
        eat ごはんできたよ
        hungry ごはん何？
        question 何時に帰る？
        ok わかった！
        thanks いつも/ありがとう
        sorry おそくなる
        bath お風呂わいたよ
        sleep 先に寝るね
        please おつかいお願い
        gift おみやげあるよ
        cheer 気をつけてね
        tea おつかれさま
        love 大好きだよ
        good たすかる！
        point 駅についた
        work まだ仕事
        cold あったかくしてね
        peek まだかな？
        party おめでとう！
        tired へとへと〜
        """),
        StickerSet("love", "好きをつたえる", 0xE11D63, hachi, """
        love だいすき
        hearteyes すき！
        shy てれる…
        hi あいたいな
        morning おはよ♡
        sleep いい夢みてね
        thanks いてくれて/感謝
        sorry ごめんね
        please ぎゅーして
        phone 声ききたい
        run すぐ/会いにいく
        peek かまって
        sulk やきもち
        sad さみしい
        cry 会えなくて/つらい
        yay デートだ！
        dance たのしみ♪
        gift プレゼント！
        flower きみに花を
        party 記念日/おめでとう
        good かっこいい！
        clap かわいい！
        think 何してる？
        tea 一緒にいよ
        """),
        StickerSet("cheerup", "はげます、ほめる", 0x7C3AED, potta, """
        cheer がんばれ！
        clap えらい！
        good その調子！
        proud 天才かも
        yay 大成功！
        party おめでとう！
        thanks 助かったよ
        tea ひと息ついて
        sleep ゆっくり休んで
        love 味方だよ
        flower おつかれさま
        gift ごほうび！
        hi 大丈夫だよ
        cool 任せて！
        please うまくいくよ
        run いそがなくて/いいよ
        phone 話きくよ
        eat おいしいもの/食べよ
        bath あったまってね
        dance いい感じ！
        surprise すごすぎ！
        cry わかるよ…
        point 自信もって！
        morning いい一日を
        """),
        StickerSet("meal", "ごはんとお酒", 0xA16207, dela, """
        hungry はらへり
        eat うまっ！
        cheers かんぱーい！
        question 何たべる？
        think 迷う…
        ok そこにしよ！
        run お店むかう
        phone 予約したよ
        please おかわり！
        yay 焼肉だー！
        hearteyes おいしそう
        thanks ごちそうさま
        tired 食べすぎた
        sleepy 食後ねむい
        work ダイエット中
        no もう食べない！
        peek ひとくち…
        dance 酔っぱらった
        tea カフェいこ
        gift おやつあるよ
        hot 激辛…！
        cold アイスたべたい
        surprise 高っ！
        good 最高の味
        """),
        StickerSet("event", "行事とお祝い", 0x9D174D, rock, """
        party おめでとう！
        gift お誕生日/おめでとう
        morning あけおめ！
        please ことよろ！
        sleep よいお年を
        love ハッピー/バレンタイン
        flower 母の日/ありがとう
        clap 卒業/おめでとう
        cheer 入学/おめでとう
        yay 夏休みだ！
        hot 暑中見舞い
        cheers 忘年会しよ
        dance お祭りいこ！
        eat お花見しよ
        cold 雪だ！
        surprise ハッピー/ハロウィン
        thanks 父の日/ありがとう
        run 連休でかけるよ
        bath 温泉いきたい
        good 合格！
        hearteyes 結婚/おめでとう
        tired お正月ぼけ
        hi 新年度/よろしく
        tea のんびり連休
        """),
    ]
}
