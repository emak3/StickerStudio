import Foundation
import Testing
@testable import UniversalStickerManager

/// 手帳の設定のテスト。
@MainActor @Suite struct NotebookTests {
    @Test func preferencesAreSavedAndReset() throws {
        let name = "preferences-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name)); defer { defaults.removePersistentDomain(forName: name) }
        let preferences = Preferences(defaults: defaults)
        #expect(preferences.vibrates && preferences.paper == .white)
        (preferences.paper, preferences.vibrates, preferences.startTab) = (.blue, false, .library)
        let loaded = Preferences(defaults: defaults)
        #expect(loaded.paper == .blue && !loaded.vibrates && loaded.startTab == .library)
        loaded.reset()
        #expect(Preferences(defaults: defaults).paper == .white && Preferences(defaults: defaults).vibrates)
    }
}
