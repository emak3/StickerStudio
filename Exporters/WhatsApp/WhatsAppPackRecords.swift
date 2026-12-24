import Foundation

/// WhatsAppに渡したパックの記録。
///
/// WhatsAppは追加の結果を返さず、追加済みのパックを調べる公式の手段もない。
/// 渡せたことしか分からないパックは `unconfirmed` とし、成功とは扱わない。
/// `added` になるのは、ユーザーが自分で印を付けたときだけ。
@MainActor
struct WhatsAppPackRecords {
    enum State: String, Sendable { case unconfirmed, added }

    static let key = "whatsAppPackRecords"
    private static let legacyKey = "whatsAppAddedPacks"
    var defaults = UserDefaults.standard

    var all: [String: State] {
        let legacy = Dictionary((defaults.stringArray(forKey: Self.legacyKey) ?? []).map { ($0, State.added) }, uniquingKeysWith: { a, _ in a })
        let current = (defaults.dictionary(forKey: Self.key) as? [String: String] ?? [:]).compactMapValues(State.init)
        return legacy.merging(current) { _, new in new }
    }

    func set(_ identifier: String, _ state: State) {
        var current = defaults.dictionary(forKey: Self.key) as? [String: String] ?? [:]
        current[identifier] = state.rawValue
        defaults.set(current, forKey: Self.key)
    }
}
