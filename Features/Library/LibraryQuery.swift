import Foundation

enum LibrarySort: String, CaseIterable, Identifiable {
    case manual = "手動", date = "追加日", title = "名前", size = "サイズ"
    var id: Self { self }
}

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all = "すべて", original = "自作", line = "LINE", signal = "Signal", animated = "アニメーション", still = "静止画のみ",
         iMessage = "iMessageに追加済み", unexported = "まだ書き出していない"
    var id: Self { self }
}

/// ライブラリに見せるものを決める。
struct LibraryQuery {
    var text = ""
    var filter = LibraryFilter.all
    var sort = LibrarySort.manual
    var published: Set<UUID> = []
    var unexported: Set<UUID> = []

    /// 条件に合うパック。名前と作者のほか、中のスタンプの名前でも見つかる。
    func packs(_ packs: [LocatedPack]) -> [LocatedPack] {
        let text = text.trimmed
        let result = packs.filter { located in
            let pack = located.pack
            let isIncluded = switch filter {
            case .all: true
            case .original: pack.source.isEditable
            case .line: pack.source.platform == .lineImported
            case .signal: pack.source.platform == .signal
            case .animated: pack.animatedCount > 0
            case .still: pack.animatedCount == 0
            case .iMessage: published.contains(pack.id)
            case .unexported: unexported.contains(pack.id)
            }
            return isIncluded && (text.isEmpty || matchesTitle(pack, text) || pack.stickers.contains { matches($0, text) })
        }
        return switch sort {
        case .manual: result
        case .date: result.sorted { $0.pack.importedAt > $1.pack.importedAt }
        case .title: result.sorted { $0.pack.title.localizedStandardCompare($1.pack.title) == .orderedAscending }
        case .size: result.sorted { $0.pack.totalSize > $1.pack.totalSize }
        }
    }

    /// パックごとのスタンプ。パックの名前に合うときは中身をすべて、そうでなければ名前の合うものだけを返す。
    func stickers(_ packs: [LocatedPack]) -> [(pack: LocatedPack, stickers: [Sticker])] {
        let text = text.trimmed
        var query = self
        if filter == .still { query.filter = .all } // 動くスタンプと静止画が混ざったパックからも、静止画だけを取り出す。
        return query.packs(packs).compactMap { located in
            let showsAll = text.isEmpty || matchesTitle(located.pack, text)
            let stickers = located.pack.stickers.filter { sticker in
                (showsAll || matches(sticker, text)) && (filter != .animated || sticker.isAnimated) && (filter != .still || !sticker.isAnimated)
            }
            return stickers.isEmpty ? nil : (located, stickers)
        }
    }

    private func matchesTitle(_ pack: StickerPack, _ text: String) -> Bool { pack.title.localizedStandardContains(text) || pack.author.localizedStandardContains(text) }
    private func matches(_ sticker: Sticker, _ text: String) -> Bool { sticker.metadata["name"]?.localizedStandardContains(text) == true || sticker.metadata["emoji"]?.contains(text) == true }
}
