import Foundation

protocol SignalStickerFetching: Sendable {
    func manifest(packID: String) async throws -> Data
    func sticker(_ id: Int, packID: String) async throws -> Data
}

/// Signalの共有ページ（signal.art）が使う配信元から、暗号化されたままのファイルを受け取る。
struct SignalStickerClient: SignalStickerFetching {
    private static let contentTypes: Set<String> = ["application/octet-stream", "binary/octet-stream"]
    let http: HTTPClient

    func manifest(packID: String) async throws -> Data { try await file("manifest.proto", packID: packID, maxBytes: 512 * 1_024) }
    func sticker(_ id: Int, packID: String) async throws -> Data { try await file("full/\(id)", packID: packID, maxBytes: 5 * 1_024 * 1_024) }

    private func file(_ path: String, packID: String, maxBytes: Int) async throws -> Data {
        guard let url = URL(string: "https://cdn-ca.signal.org/stickers/\(packID)/\(path)") else { throw SignalLinkError.incomplete }
        return try await http.data(from: url, maxBytes: maxBytes, contentTypes: Self.contentTypes)
    }
}
