import Foundation

/// 実行時に使えるApp Groupを決める。
///
/// サイドロードツールは再署名のときにグループIDを変えることがある。AltStore Classicは
/// 書き換え後のIDをInfo.plistの `ALTAppGroups` に記録する。Featherなどでは、署名に使った
/// プロビジョニングプロファイルのグループが実際の権限になる。ビルド時のIDだけに頼ると、
/// 本体と拡張機能でデータを共有できなくなるため、次の順に候補を試す。
enum AppGroup {
    struct Resolution: Sendable {
        var identifier: String?
        var container: URL?
        var isShared: Bool { container != nil }
    }

    static let current = resolve()

    static var configuredIdentifier: String {
        Bundle.main.object(forInfoDictionaryKey: "USMAppGroupIdentifier") as? String ?? ""
    }

    private static func resolve() -> Resolution {
        let altStore = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        let profile = profileGroups()
        for id in candidates(configured: configuredIdentifier, altStore: altStore, profile: profile) {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) {
                return Resolution(identifier: id, container: url)
            }
        }
        return Resolution(identifier: nil, container: nil)
    }

    /// 本体と拡張機能が必ず同じグループを選ぶよう、順序は入力の並びに依存させない。
    static func candidates(configured: String, altStore: [String], profile: [String]) -> [String] {
        let isOurs: (String) -> Bool = { !configured.isEmpty && $0.contains(configured) }
        let concrete = profile.filter { !$0.contains("*") }
        var ordered = altStore.filter(isOurs).sorted() + concrete.filter(isOurs).sorted()
        if !configured.isEmpty { ordered.append(configured) }
        ordered += concrete.filter { !isOurs($0) }.sorted()
        var seen = Set<String>()
        return ordered.filter { seen.insert($0).inserted }
    }

    private static func profileGroups() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return [] }
        return groups(inProvisioningProfile: data)
    }

    /// プロファイルはCMS署名されたデータで、中にXML形式のplistがそのまま入っている。
    static func groups(inProvisioningProfile data: Data) -> [String] {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any]
        else { return [] }
        return entitlements["com.apple.security.application-groups"] as? [String] ?? []
    }
}
