import Foundation

enum StickerLinkError: LocalizedError, Equatable {
    case noURL, unsupported

    var errorDescription: String? {
        switch self {
        case .noURL: "リンクが見つかりません。"
        case .unsupported: "このリンクは対応していません。"
        }
    }
}

/// 共有されたリンクが、どのサービスのスタンプかを見分ける。通信はしない。
///
/// サービスを増やすときは、ここにケースを足し、`StickerSourceRouter` に取得の処理をつなぐ。
enum StickerLink: Equatable, Sendable {
    case line(LINELink)
    case signal(SignalPackLink)

    static func parse(_ text: String) throws -> StickerLink {
        guard let url = firstURL(in: text) else { throw StickerLinkError.noURL }
        if SignalPackLink.handles(url) { return .signal(try SignalPackLink(url: url)) }
        do { return .line(try LINEURLParser.parse(url: url)) } catch LINEURLError.notLINE { throw StickerLinkError.unsupported }
    }

    /// 共有文には商品名などの文章が付くことがあるので、最初のリンクだけを取り出す。
    static func firstURL(in text: String) -> URL? {
        let text = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4_000))
        guard !text.isEmpty else { return nil }
        if let match = text.firstMatch(of: /(?i)(https?|line|sgnl):\/\/[A-Za-z0-9\-._~:\/?#\[\]@!$&'()*+,;=%]+/) {
            return URL(string: String(match.output.0))
        }
        // "store.line.me/..." のようにスキームが省略された入力。
        guard !text.contains(where: \.isWhitespace), text.contains("."), text.contains("/") else { return nil }
        return URL(string: "https://" + text)
    }
}
