import Foundation
import Testing
@testable import UniversalStickerManager

@Suite struct LINEURLParserTests {
    @Test(arguments: [
        "https://line.me/S/sticker/123456",
        "https://line.me/S/sticker/123456/?lang=ja&ref=gnsh_stickerDetail",
        "https://store.line.me/stickershop/product/123456/ja",
        "http://store.line.me/stickershop/product/123456/ja",
        "store.line.me/stickershop/product/123456/ja",
        "https://line.me/R/shop/sticker/detail/123456",
        "line://shop/sticker/detail/123456",
        "「テスト」 https://line.me/S/sticker/123456\nをチェック！",
        "HTTPS://LINE.ME/S/sticker/123456",
    ]) func product(_ text: String) throws {
        #expect(try LINEURLParser.parse(text) == .product(id: "123456"))
    }

    @Test func shortLink() throws {
        #expect(try LINEURLParser.parse("https://lin.ee/AbCd12") == .needsResolution(URL(string: "https://lin.ee/AbCd12")!))
        #expect(try LINEURLParser.parse("http://lin.ee/AbCd12") == .needsResolution(URL(string: "https://lin.ee/AbCd12")!))
    }

    @Test(arguments: [
        ("", LINEURLError.noURL), ("こんにちは", .noURL),
        ("https://example.com/S/sticker/123456", .notLINE),
        ("https://line.me.evil.example/S/sticker/123456", .notLINE),
        ("https://user@line.me/S/sticker/123456", .notLINE),
        ("https://line.me:8443/S/sticker/123456", .notLINE),
        ("file:///S/sticker/123456", .noURL),
        ("https://line.me/S/sticker/abc", .noProductID),
        ("https://line.me/S/sticker/0", .noProductID),
        ("https://line.me/S/sticker/99999999999999999999", .noProductID),
        ("https://store.line.me/home/ja", .noProductID),
        ("https://store.line.me/emojishop/product/5ac1bfd5040ab15980c9b435/ja", .unsupportedKind("LINE絵文字")),
        ("https://store.line.me/themeshop/product/abc/ja", .unsupportedKind("LINE着せかえ")),
    ]) func rejects(_ text: String, _ expected: LINEURLError) {
        #expect(throws: expected) { try LINEURLParser.parse(text) }
    }
}

@Suite struct ProductInfoParserTests {
    let japanese = ProductInfoParser(preferredLanguages: ["ja-JP"])

    @Test func oldMetadataWithoutTypeIsStill() throws {
        let info = try japanese.parse(Fixtures.metadata(stickers: 3), expectedID: "123456")
        #expect(info.title == "テストパック")
        #expect(info.kind == .still)
        #expect(info.items.count == 3)
    }

    @Test(arguments: [("ANIMATION", ProductInfo.ResourceKind.animation), ("ANIMATION_SOUND", .animation), ("POPUP_SOUND", .popup),
                      ("STATIC", .still), ("NAME_TEXT", .customText)])
    func kinds(_ type: String, _ kind: ProductInfo.ResourceKind) throws {
        #expect(try japanese.parse(Fixtures.metadata(stickers: 1, type: type), expectedID: "123456").kind == kind)
    }

    @Test func rejectsBadData() throws {
        #expect(throws: ProductInfoError.malformed) { try japanese.parse(Data("<html>".utf8), expectedID: "1") }
        #expect(throws: ProductInfoError.mismatchedID) { try japanese.parse(Fixtures.metadata(stickers: 1), expectedID: "1") }
    }

    @Test func languageFallback() {
        #expect(japanese.localized(["jp": "日本語", "en": "English"]) == "日本語")
        #expect(ProductInfoParser(preferredLanguages: ["zh-Hant-TW"]).localized(["zh-Hant": "繁體", "en": "E"]) == "繁體")
        #expect(ProductInfoParser(preferredLanguages: ["fr-FR"]).localized(["ja": "日", "en": "E"]) == "E")
        #expect(japanese.localized([:]) == nil)
    }
}

/// 通信を差し替えて、サーバーの応答ごとの挙動を確かめる。
final class StubProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest, Int) -> Result<(Int, [String: String], Data), URLError>
    nonisolated(unsafe) static var handler: Handler?
    nonisolated(unsafe) static var requests: [URL] = []
    static let lock = NSLock()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let (handler, count) = Self.lock.withLock { Self.requests.append(request.url!); return (Self.handler!, Self.requests.count) }
        switch handler(request, count) {
        case .failure(let error): client?.urlProtocol(self, didFailWithError: error)
        case .success(let (status, headers, data)):
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
            if (300..<400).contains(status), let location = headers["Location"].flatMap(URL.init(string:)) {
                client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: location), redirectResponse: response)
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    static func client(_ handler: @escaping Handler) -> LINEStickerClient {
        lock.withLock { self.handler = handler; requests = [] }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return LINEStickerClient(http: HTTPClient(configuration: configuration, retryDelay: .milliseconds(5)))
    }
}

@Suite(.serialized) struct LINEClientTests {
    let json = ["Content-Type": "application/json; charset=utf-8"]

    @Test func fetchesFromDocumentedEndpoint() async throws {
        let client = StubProtocol.client { [json] _, _ in .success((200, json, Data("{}".utf8))) }
        #expect(try await client.productInfoData(id: "123456") == Data("{}".utf8))
        #expect(StubProtocol.requests.map(\.absoluteString) == ["https://stickershop.line-scdn.net/stickershop/v1/product/123456/iphone/productInfo.meta"])
    }

    @Test func notFoundIsNotRetried() async {
        let client = StubProtocol.client { _, _ in .success((404, ["Content-Type": "text/plain"], Data("404".utf8))) }
        await #expect(throws: NetworkError.notFound) { try await client.productInfoData(id: "999999999") }
        #expect(StubProtocol.requests.count == 1)
    }

    @Test func timeoutIsRetriedThenSucceeds() async throws {
        let client = StubProtocol.client { [json] _, count in count < 3 ? .failure(URLError(.timedOut)) : .success((200, json, Data("{}".utf8))) }
        _ = try await client.productInfoData(id: "1")
        #expect(StubProtocol.requests.count == 3)
    }

    @Test func givesUpAfterRepeatedTimeouts() async {
        let client = StubProtocol.client { _, _ in .failure(URLError(.timedOut)) }
        await #expect(throws: NetworkError.timeout) { try await client.productInfoData(id: "1") }
        #expect(StubProtocol.requests.count == 3)
    }

    @Test func serverErrorIsReported() async {
        let client = StubProtocol.client { _, _ in .success((503, [:], Data())) }
        await #expect(throws: NetworkError.http(503)) { try await client.productInfoData(id: "1") }
    }

    @Test func offlineIsNotRetried() async {
        let client = StubProtocol.client { _, _ in .failure(URLError(.notConnectedToInternet)) }
        await #expect(throws: NetworkError.offline) { try await client.productInfoData(id: "1") }
        #expect(StubProtocol.requests.count == 1)
    }

    @Test func rejectsUnexpectedContentType() async {
        let client = StubProtocol.client { _, _ in .success((200, ["Content-Type": "text/html"], Data("<html>".utf8))) }
        await #expect(throws: NetworkError.unexpectedContentType("text/html")) { try await client.archive(id: "1", animated: false) { _ in } }
    }

    @Test func rejectsOversizedMetadata() async {
        let client = StubProtocol.client { [json] _, _ in .success((200, json, Data(count: 3 * 1_024 * 1_024))) }
        await #expect(throws: NetworkError.tooLarge) { try await client.productInfoData(id: "1") }
    }

    @Test func resolvesShortLinkWithoutOpeningTheTarget() async throws {
        let client = StubProtocol.client { request, _ in
            request.url?.host() == "lin.ee" ? .success((301, ["Location": "https://line.me/S/sticker/123456"], Data())) : .success((404, [:], Data()))
        }
        #expect(try await client.resolveProductID(from: URL(string: "https://lin.ee/abc")!) == "123456")
    }

    @Test func refusesRedirectOutsideLINE() async {
        let client = StubProtocol.client { request, _ in
            request.url?.host() == "lin.ee" ? .success((301, ["Location": "https://example.com/abc"], Data())) : .success((200, [:], Data()))
        }
        await #expect(throws: LINEURLError.unsafeRedirect) { try await client.resolveProductID(from: URL(string: "https://lin.ee/abc")!) }
    }
}
