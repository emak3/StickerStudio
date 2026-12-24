import Foundation

enum SignalLinkError: LocalizedError, Equatable {
    case incomplete
    var errorDescription: String? { "このリンクからはスタンプを特定できません。Signalでスタンプを共有したときのリンクを、最後まで貼り付けてください。" }
}

/// Signalのスタンプの共有リンク。
///
/// `https://signal.art/addstickers/#pack_id=…&pack_key=…` の形で、画像を読むための鍵がリンク自体に入っている。
struct SignalPackLink: Equatable, Sendable {
    let packID: String
    let packKey: String

    init?(packID: String, packKey: String) {
        let (id, key) = (packID.lowercased(), packKey.lowercased())
        guard Self.isHex(id, count: 32), Self.isHex(key, count: 64) else { return nil }
        (self.packID, self.packKey) = (id, key)
    }

    init(url: URL) throws(SignalLinkError) {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let isPack = url.scheme?.lowercased() == "sgnl" ? url.host()?.lowercased() == "addstickers" : url.pathComponents.dropFirst().first == "addstickers"
        guard isPack, components?.user == nil, components?.port == nil else { throw .incomplete }
        // Webのリンクは # の後ろ、アプリ用のリンクは ? の後ろに値がある。
        var values = URLComponents()
        values.percentEncodedQuery = components?.percentEncodedFragment ?? components?.percentEncodedQuery
        let value = { (name: String) in values.queryItems?.first { $0.name == name }?.value ?? "" }
        guard let link = Self(packID: value("pack_id"), packKey: value("pack_key")) else { throw .incomplete }
        self = link
    }

    static func handles(_ url: URL) -> Bool {
        switch url.scheme?.lowercased() {
        case "sgnl": true
        case "https", "http": ["signal.art", "www.signal.art"].contains(url.host()?.lowercased())
        default: false
        }
    }

    var url: URL? { URL(string: "https://signal.art/addstickers/#pack_id=\(packID)&pack_key=\(packKey)") }

    private static func isHex(_ text: String, count: Int) -> Bool {
        text.utf8.count == count && text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
