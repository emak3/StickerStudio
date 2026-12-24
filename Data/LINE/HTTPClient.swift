import Foundation

enum NetworkError: LocalizedError, Equatable {
    case offline, timeout, notFound, http(Int), unexpectedContentType(String), tooLarge, emptyResponse, other(String)

    var errorDescription: String? {
        switch self {
        case .offline: "インターネットに接続されていません。接続を確認して、もう一度お試しください。"
        case .timeout: "接続がタイムアウトしました。時間をおいて、もう一度お試しください。"
        case .notFound: "このパックは現在利用できません。公開が終わったか、リンクが間違っている可能性があります。"
        case .http(429), .http(500...599): "取得元のサーバーが混み合っているか、一時的に利用できません。時間をおいて、もう一度お試しください。"
        case .http, .unexpectedContentType, .emptyResponse: "スタンプを取得できませんでした。取得元のサービスの仕様が変わった可能性があります。"
        case .tooLarge: "ファイルが大きすぎるため、ダウンロードを中止しました。"
        case .other: "通信に失敗しました。接続を確認して、もう一度お試しください。"
        }
    }

    var isRetryable: Bool {
        switch self {
        case .timeout: true
        case .http(let code): code == 429 || (500...599).contains(code)
        case .other: true
        default: false
        }
    }
}

/// HTTPSのGETだけを行う。Cookieやキャッシュ、認証情報は一切保存しない。
final class HTTPClient: Sendable {
    private let session: URLSession
    private let maxAttempts: Int
    private let retryDelay: Duration

    init(configuration: URLSessionConfiguration = .ephemeral, maxAttempts: Int = 3, retryDelay: Duration = .seconds(1)) {
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 300
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
        self.maxAttempts = maxAttempts
        self.retryDelay = retryDelay
    }

    func data(from url: URL, maxBytes: Int, contentTypes: Set<String>) async throws -> Data {
        let file = try await download(from: url, maxBytes: maxBytes, contentTypes: contentTypes) { _ in }
        defer { try? FileManager.default.removeItem(at: file) }
        return try Data(contentsOf: file)
    }

    /// 一時ファイルに保存してURLを返す。呼び出し側が削除する。
    func download(from url: URL, maxBytes: Int, contentTypes: Set<String>,
                  progress: @escaping ProgressHandler) async throws -> URL {
        precondition(url.scheme == "https")
        return try await retrying {
            let observer = DownloadObserver(maxBytes: maxBytes, progress: progress)
            let temporary: URL, response: URLResponse
            do {
                (temporary, response) = try await self.session.download(from: url, delegate: observer)
            } catch {
                if observer.exceededLimit { throw NetworkError.tooLarge }
                throw error
            }
            do {
                try Self.validate(response, contentTypes: contentTypes)
                let size = try temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size > 0 else { throw NetworkError.emptyResponse }
                guard size <= maxBytes else { throw NetworkError.tooLarge }
                let kept = URL.temporaryDirectory.appending(path: TemporaryFiles.downloadPrefix + UUID().uuidString)
                try FileManager.default.moveItem(at: temporary, to: kept)
                return kept
            } catch {
                try? FileManager.default.removeItem(at: temporary)
                throw error
            }
        }
    }

    /// リダイレクトを1段ずつ検査する。`inspect` がtrueを返した時点で、そのURLで止める。
    func followRedirects(from url: URL, inspect: @escaping @Sendable (URL) throws -> Bool) async throws {
        try await retrying {
            let observer = RedirectObserver(inspect: inspect)
            var request = URLRequest(url: url)
            request.httpMethod = "HEAD"
            let (_, response) = try await self.session.data(for: request, delegate: observer)
            if let error = observer.failure { throw error }
            if observer.stopped { return }
            guard let http = response as? HTTPURLResponse else { return }
            if http.statusCode == 404 { throw NetworkError.notFound }
            if http.statusCode >= 500 { throw NetworkError.http(http.statusCode) }
        }
    }

    private static func validate(_ response: URLResponse, contentTypes: Set<String>) throws {
        guard let http = response as? HTTPURLResponse else { throw NetworkError.other("HTTPではない応答") }
        switch http.statusCode {
        case 200: break
        case 403, 404, 410: throw NetworkError.notFound
        default: throw NetworkError.http(http.statusCode)
        }
        let type = http.mimeType?.lowercased() ?? ""
        guard contentTypes.contains(type) else { throw NetworkError.unexpectedContentType(type.isEmpty ? "不明" : type) }
    }

    private func retrying<T: Sendable>(_ operation: @Sendable () async throws -> T) async throws -> T {
        var attempt = 1
        while true {
            try Task.checkCancellation()
            do {
                return try await operation()
            } catch {
                let mapped = Self.map(error)
                guard let network = mapped as? NetworkError, network.isRetryable, attempt < maxAttempts else { throw mapped }
                try await Task.sleep(for: retryDelay * (1 << (attempt - 1)))
                attempt += 1
            }
        }
    }

    private static func map(_ error: any Error) -> any Error {
        guard let error = error as? URLError else { return error }
        return switch error.code {
        case .cancelled: CancellationError()
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: NetworkError.offline
        case .timedOut: NetworkError.timeout
        default: NetworkError.other(error.localizedDescription)
        }
    }
}

/// async版の `download(from:delegate:)` は進捗のデリゲートメソッドを呼ばないため、
/// タスクの受信バイト数を監視する。
private final class DownloadObserver: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let maxBytes: Int
    private let progress: ProgressHandler
    private let lock = NSLock()
    private var observation: NSKeyValueObservation?
    private var _exceededLimit = false

    var exceededLimit: Bool { lock.withLock { _exceededLimit } }

    init(maxBytes: Int, progress: @escaping ProgressHandler) {
        self.maxBytes = maxBytes
        self.progress = progress
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        let observation = task.observe(\.countOfBytesReceived) { [weak self] task, _ in
            guard let self else { return }
            let expected = task.countOfBytesExpectedToReceive
            if task.countOfBytesReceived > Int64(maxBytes) || expected > Int64(maxBytes) {
                lock.withLock { self._exceededLimit = true }
                task.cancel()
                return
            }
            progress(expected > 0 ? Double(task.countOfBytesReceived) / Double(expected) : nil)
        }
        lock.withLock { self.observation = observation }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        // CDNからの取得にリダイレクトは想定していない。別ホストへの誘導には従わない。
        request.url?.scheme == "https" && request.url?.host() == task.originalRequest?.url?.host() ? request : nil
    }
}

private final class RedirectObserver: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let inspect: @Sendable (URL) throws -> Bool
    private let lock = NSLock()
    private var hops = 0
    private var _stopped = false
    private var _failure: (any Error)?

    var stopped: Bool { lock.withLock { _stopped } }
    var failure: (any Error)? { lock.withLock { _failure } }

    init(inspect: @escaping @Sendable (URL) throws -> Bool) { self.inspect = inspect }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let url = request.url else { return nil }
        return lock.withLock {
            hops += 1
            do {
                if try inspect(url) { _stopped = true; return nil }
                guard hops < 6 else { throw LINEURLError.noProductID }
                return request
            } catch {
                _failure = error
                return nil
            }
        }
    }
}
