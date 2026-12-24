import Foundation

/// 書き出す前に、変換しなくても分かる問題を調べた結果。容量は変換してみるまで分からない。
struct PackCheck: Identifiable, Equatable {
    let platform: ExportPlatform
    var exportableCount: Int
    var issues: [String]
    var id: ExportPlatform { platform }

    init(_ platform: ExportPlatform, pack: StickerPack) {
        self.platform = platform
        issues = []
        exportableCount = pack.stickers.count
        if pack.title.isEmpty { issues.append("パックの名前がありません。") }
        guard !pack.stickers.isEmpty else { issues.append("スタンプがありません。"); return }
        if pack.thumbnailFile.isEmpty { issues.append("アイコンがありません。") }
        guard platform == .whatsApp else { return }

        let limit = WhatsAppExporter.Limit.stickersPerPack
        if pack.author.isEmpty { issues.append("作者の名前がありません。") }
        let long = pack.stickers.count { $0.duration > WhatsAppExporter.Limit.maxDuration }
        if long > 0 { issues.append("10秒を超えるアニメーションが\(long)個あります。WhatsAppには書き出せません。") }
        let usable = pack.stickers.filter { $0.duration <= WhatsAppExporter.Limit.maxDuration }
        let groups = [("静止画", usable.count { !$0.isAnimated }), ("アニメーション", usable.count { $0.isAnimated })]
        exportableCount = groups.reduce(0) { $0 + ($1.1 >= limit.lowerBound ? $1.1 : 0) }
        for (name, count) in groups where count > 0 && count < limit.lowerBound {
            issues.append("\(name)が\(count)個しかありません。\(name)だけで\(limit.lowerBound)個以上必要です。")
        }
        if groups.allSatisfy({ $0.1 >= limit.lowerBound }) { issues.append("静止画とアニメーションは、別々のパックに分かれます。") }
        if groups.contains(where: { $0.1 > limit.upperBound }) { issues.append("1パックは\(limit.upperBound)個までのため、複数のパックに分かれます。") }
    }
}
