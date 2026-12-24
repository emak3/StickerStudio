import Foundation
import Observation

/// テンプレートの一覧。用意してあるものと自作したもの、最近使ったものとお気に入りをまとめて扱う。
@MainActor @Observable
final class TemplateHistory {
    static let recentLimit = 6
    private(set) var recent: [String]
    private(set) var favorites: Set<String>
    /// 自作したテンプレート。新しい順。
    private(set) var custom: [StickerTemplate]
    /// 最近使った素材。`StudioAsset` の値。
    private(set) var recentAssets: [String]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let file: URL

    init(defaults: UserDefaults = .standard, file: URL = URL.applicationSupportDirectory.appending(path: "Templates.json")) {
        self.defaults = defaults
        self.file = file
        recent = defaults.stringArray(forKey: "templateRecent") ?? []
        favorites = Set(defaults.stringArray(forKey: "templateFavorites") ?? [])
        recentAssets = defaults.stringArray(forKey: "studioRecentAssets") ?? []
        custom = (try? JSONFile.read([StickerTemplate].self, from: file)) ?? []
    }

    var all: [StickerTemplate] { custom + StickerTemplate.all }
    var recentTemplates: [StickerTemplate] { recent.compactMap(find) }
    var favoriteTemplates: [StickerTemplate] { all.filter { favorites.contains($0.id) } }

    func find(_ id: String) -> StickerTemplate? { custom.first { $0.id == id } ?? StickerTemplate.find(id) }

    /// 名前か、入っている文字か、分類の名前に含まれるもの。
    func search(_ query: String, in category: TemplateCategory?) -> [StickerTemplate] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return all.filter { template in
            (category == nil || template.category == category)
                && (query.isEmpty || ([template.name, template.category.displayName] + template.texts).contains { $0.localizedStandardContains(query) })
        }
    }

    func use(_ id: String) {
        recent = Array(([id] + recent.filter { $0 != id }).prefix(Self.recentLimit))
        defaults.set(recent, forKey: "templateRecent")
    }

    func use(asset: String) {
        recentAssets = Array(([asset] + recentAssets.filter { $0 != asset }).prefix(8))
        defaults.set(recentAssets, forKey: "studioRecentAssets")
    }

    func toggleFavorite(_ id: String) {
        if favorites.remove(id) == nil { favorites.insert(id) }
        defaults.set(favorites.sorted(), forKey: "templateFavorites")
    }

    // MARK: 自作

    func add(_ template: StickerTemplate) throws { try store([template] + custom) }

    /// 用意してあるものも、複製すれば自作として名前を変えられる。
    @discardableResult func duplicate(_ template: StickerTemplate) throws -> StickerTemplate {
        var copy = template
        copy.id = "mine-\(UUID().uuidString)"
        copy.name += "のコピー"
        copy.category = .mine
        try add(copy)
        return copy
    }

    func rename(_ id: String, to name: String) throws {
        var next = custom
        guard let index = next.firstIndex(where: { $0.id == id }) else { return }
        next[index].name = name
        try store(next)
    }

    func delete(_ id: String) throws {
        try store(custom.filter { $0.id != id })
        recent.removeAll { $0 == id }
        favorites.remove(id)
        defaults.set(recent, forKey: "templateRecent")
        defaults.set(favorites.sorted(), forKey: "templateFavorites")
    }

    private func store(_ next: [StickerTemplate]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONFile.write(next, to: file)
        custom = next
    }
}
