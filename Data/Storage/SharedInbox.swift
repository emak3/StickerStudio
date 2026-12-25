import Foundation

/// 共有シートで受け取ったURLを、本体に渡すまで受け取った順に並べておく場所。
struct SharedInbox: Sendable {
    struct Item: Codable, Sendable { var text: String; var receivedAt: Date }
    private static let maxItems = 20

    let layout: StorageLayout
    private var file: URL { layout.inbox.appending(path: "pending.json") }

    func put(_ text: String) throws {
        try FileManager.default.createDirectory(at: layout.inbox, withIntermediateDirectories: true)
        try alone {
            let items = items().filter { $0.text != text } + [Item(text: text, receivedAt: .now)]
            try JSONFile.write(Array(items.suffix(Self.maxItems)), to: file)
        }
    }

    /// 最も古いものを取り出して消す。読めないファイルも残さない。
    func take() -> String? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try? alone {
            var items = items()
            let first = items.isEmpty ? nil : items.removeFirst()
            if items.isEmpty || (try? JSONFile.write(items, to: file)) == nil { try? FileManager.default.removeItem(at: file) }
            return first?.text
        }
    }

    /// 読んでから書き終えるまで、共有シートと本体が同時に触れないようにする。
    private func alone<Value>(_ body: () throws -> Value) throws -> Value {
        var failure: NSError?, result: Result<Value, any Error>?
        NSFileCoordinator().coordinate(writingItemAt: file, error: &failure) { _ in result = Result(catching: body) }
        if let failure { throw failure }
        return try result!.get()
    }

    private func items() -> [Item] {
        if let items = try? JSONFile.read([Item].self, from: file) { return items }
        return (try? JSONFile.read(Item.self, from: file)).map { [$0] } ?? [] // 1件だけを保存していた、以前の形式。
    }
}
