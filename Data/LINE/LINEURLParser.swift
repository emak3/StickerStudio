import Foundation

enum LINELink: Equatable, Sendable {
    case product(id: String)
    /// 短縮URLなど、リダイレクト先を見ないと商品が分からないもの。
    case needsResolution(URL)
}

enum LINEURLError: LocalizedError, Equatable {
    case noURL, notLINE, unsupportedKind(String), noProductID, unsafeRedirect

    var errorDescription: String? {
        switch self {
        case .noURL: "URLが見つかりません。LINEのスタンプページのURLを入力してください。"
        case .notLINE: "LINEのURLではありません。line.me、store.line.me、lin.eeのURLに対応しています。"
        case .unsupportedKind(let kind): "\(kind)には対応していません。スタンプのURLを入力してください。"
        case .noProductID: "このURLからスタンプを特定できませんでした。スタンプの商品ページのURLを試してください。"
        case .unsafeRedirect: "このリンクはLINE以外のサイトに移動するため、読み込みを中止しました。"
        }
    }
}

/// 共有テキストからLINEスタンプの商品を特定する。通信はしない。
///
/// `line.me/S/sticker/{ID}` はLINEアプリ用のリンクで、Webで開くと404になる。
/// そのため、IDがパスにあるURLはリダイレクトを追わず、必ずここで読み取る。
enum LINEURLParser {
    static let allowedHosts: Set<String> = ["line.me", "www.line.me", "store.line.me", "lin.ee"]

    static func parse(_ text: String) throws(LINEURLError) -> LINELink {
        guard let url = StickerLink.firstURL(in: text) else { throw .noURL }
        return try parse(url: url)
    }

    static func parse(url: URL) throws(LINEURLError) -> LINELink {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(), let host = components.host?.lowercased()
        else { throw .noURL }

        // line://shop/sticker/detail/123 では "shop" がホストとして解釈される。
        let path: String
        if scheme == "line" {
            path = "/R/" + host + components.path
        } else {
            guard scheme == "https" || scheme == "http", allowedHosts.contains(host),
                  components.user == nil, components.port == nil else { throw .notLINE }
            path = components.path
        }

        let parts = path.split(separator: "/").map(String.init)
        let lower = parts.map { $0.lowercased() }
        if lower.contains("emojishop") || lower.contains("emoji") || lower.contains("sticon") {
            throw .unsupportedKind("LINE絵文字")
        }
        if lower.contains("themeshop") || lower.contains("theme") { throw .unsupportedKind("LINE着せかえ") }

        for prefix in [["s", "sticker"], ["stickershop", "product"],
                       ["r", "shop", "sticker", "detail"], ["s", "shop", "sticker", "detail"],
                       ["r", "shop", "detail"]]
        where lower.starts(with: prefix) && lower.count > prefix.count {
            let id = lower[prefix.count]
            guard isValidID(id) else { throw .noProductID }
            return .product(id: id)
        }

        guard scheme != "line", !parts.isEmpty else { throw .noProductID }
        guard host == "lin.ee" || host == "line.me" else { throw .noProductID }
        var secure = components
        secure.scheme = "https"
        guard let resolved = secure.url else { throw .noURL }
        return .needsResolution(resolved)
    }

    static func isValidID(_ id: String) -> Bool {
        (1...12).contains(id.utf8.count) && id.utf8.allSatisfy { (48...57).contains($0) } && id.first != "0"
    }
}
