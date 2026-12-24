import Foundation

protocol LINEStickerFetching: Sendable {
    func resolveProductID(from url: URL) async throws -> String
    func productInfoData(id: String) async throws -> Data
    func archive(id: String, animated: Bool, progress: @escaping ProgressHandler) async throws -> URL
}

struct LINEStickerClient: LINEStickerFetching {
    static let maxArchiveBytes = 100 * 1_024 * 1_024
    private static let maxMetadataBytes = 2 * 1_024 * 1_024

    let http: HTTPClient

    private func endpoint(_ id: String, _ file: String) throws -> URL {
        guard LINEURLParser.isValidID(id),
              let url = URL(string: "https://stickershop.line-scdn.net/stickershop/v1/product/\(id)/iphone/\(file)")
        else { throw LINEURLError.noProductID }
        return url
    }

    /// 短縮URLを解決する。リダイレクト先がLINE以外なら、そこへは接続せずに中止する。
    func resolveProductID(from url: URL) async throws -> String {
        let found = Found()
        try await http.followRedirects(from: url) { next in
            do {
                if case .product(let id) = try LINEURLParser.parse(url: next) { found.id = id; return true }
                return false
            } catch LINEURLError.notLINE {
                throw LINEURLError.unsafeRedirect
            } catch LINEURLError.noProductID {
                return false // 途中のページ。次の移動先を見る。
            }
        }
        guard let id = found.id else { throw LINEURLError.noProductID }
        return id
    }

    func productInfoData(id: String) async throws -> Data {
        try await http.data(from: endpoint(id, "productInfo.meta"), maxBytes: Self.maxMetadataBytes,
                            contentTypes: ["application/json", "text/json", "application/octet-stream", "binary/octet-stream"])
    }

    func archive(id: String, animated: Bool, progress: @escaping ProgressHandler) async throws -> URL {
        try await http.download(from: endpoint(id, animated ? "stickerpack@2x.zip" : "stickers@2x.zip"),
                                maxBytes: Self.maxArchiveBytes,
                                contentTypes: ["application/zip", "application/x-zip-compressed", "application/octet-stream", "binary/octet-stream"],
                                progress: progress)
    }

    private final class Found: @unchecked Sendable {
        private let lock = NSLock()
        private var value: String?
        var id: String? {
            get { lock.withLock { value } }
            set { lock.withLock { value = newValue } }
        }
    }
}
