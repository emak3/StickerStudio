import Foundation
import Observation

/// 1つ以上のパックをWhatsAppに渡す。
///
/// WhatsAppは後から追加したパックを前に並べるので、画面の並びと逆の順に渡す。
/// 公式の案内では、まとめて追加する操作は作らず、パックごとに追加の操作を設けることになっている。
/// そのため自動では続けず、WhatsAppから戻るたびに次のパックを用意して、ユーザーの操作を待つ。
@MainActor @Observable
final class WhatsAppExportModel {
    enum Preparation {
        case waiting, preparing(Double), ready(PreparedExport, URL), failed(String)
        var isFinished: Bool {
            switch self {
            case .ready, .failed: true
            case .waiting, .preparing: false
            }
        }
    }

    struct Item: Identifiable, Equatable {
        let located: LocatedPack
        let part: ExportPart
        var id: String { part.identifier }
    }

    let packs: [LocatedPack]
    private(set) var preparations: [UUID: Preparation] = [:]
    private(set) var options = ExportOptions()
    private(set) var records: [String: WhatsAppPackRecords.State]
    private(set) var failures: [String: String] = [:]
    /// 渡し終えて、WhatsAppから戻るのを待っているパック。
    private(set) var current: Item?
    private var handled: Set<String> = []
    private var hasLeftApp = false
    var alertMessage: String?

    @ObservationIgnored private let manager: ExportManager
    @ObservationIgnored private let store: WhatsAppPackRecords
    @ObservationIgnored private let departureTimeout: Duration

    init(packs: [LocatedPack], manager: ExportManager, store: WhatsAppPackRecords = .init(), departureTimeout: Duration = .seconds(4)) {
        self.packs = packs
        self.manager = manager
        self.store = store
        self.departureTimeout = departureTimeout
        records = store.all
    }

    // MARK: 変換

    var limits: ExporterCapabilities? { manager.capabilities(of: .whatsApp) }

    func prepare(margin: Int) async {
        options = ExportOptions(whatsAppMargin: margin)
        let options = options
        failures = [:]
        handled = []
        preparations = Dictionary(uniqueKeysWithValues: packs.map { ($0.id, .waiting) })
        for located in packs {
            let check = manager.validateExport(located.pack, to: .whatsApp)
            guard check.isSupported else { preparations[located.id] = .failed(check.reason ?? "対応していません。"); continue }
            preparations[located.id] = .preparing(0)
            do {
                let export = try await manager.optimizeAssets(located, for: .whatsApp, options: options) { [weak self] value in
                    Task { @MainActor in
                        guard let self, self.options == options, let value,
                              case .preparing(let current) = self.preparations[located.id], value > current else { return }
                        self.preparations[located.id] = .preparing(value)
                    }
                }
                let directory = await manager.preparedDirectory(located, for: .whatsApp, options: options)
                guard !Task.isCancelled else { return }
                guard let directory else { throw ExportError.sourceMissing }
                preparations[located.id] = .ready(export, directory)
            } catch {
                if error.isCancellation || Task.isCancelled { return }
                preparations[located.id] = .failed(error.localizedDescription)
            }
        }
    }

    var isPrepared: Bool { packs.allSatisfy { preparations[$0.id]?.isFinished == true } }

    var progress: Double {
        packs.reduce(0) { total, located in
            switch preparations[located.id] {
            case .preparing(let value): total + value
            case .ready, .failed: total + 1
            case .waiting, nil: total
            }
        } / Double(max(1, packs.count))
    }

    var exports: [(located: LocatedPack, export: PreparedExport, directory: URL)] {
        packs.compactMap { located in
            guard case .ready(let export, let directory) = preparations[located.id] else { return nil }
            return (located, export, directory)
        }
    }

    // MARK: 追加

    /// WhatsAppで見せたい並び。
    var items: [Item] { exports.flatMap { entry in entry.export.parts.map { Item(located: entry.located, part: $0) } } }
    /// 実際に渡す順番。
    var sendOrder: [Item] { items.reversed() }

    /// 次に渡すパック。前のパックが終わるまではnil。
    var next: Item? {
        guard isPrepared, current == nil else { return nil }
        return sendOrder.first { !handled.contains($0.id) && records[$0.id] != .added }
    }

    func position(of item: Item) -> Int { (sendOrder.firstIndex(of: item) ?? 0) + 1 }

    /// 余白を変える前などに渡した、同じパックの別の版がWhatsAppに残っているかもしれない。
    var hasOlderVersion: Bool {
        let ids = Set(items.map(\.id))
        return packs.contains { located in
            let prefix = WhatsAppExporter.identifierPrefix(located.id)
            return records.keys.contains { $0.hasPrefix(prefix) && !ids.contains($0) }
        }
    }

    func send(_ item: Item) async {
        guard isPrepared, current == nil else { return }
        current = item
        hasLeftApp = false
        failures[item.id] = nil
        do {
            try await manager.exportToWhatsApp(item.located, part: item.part, options: options,
                                               order: items.count > 1 ? (position(of: item), items.count) : nil)
            // 戻る前にアプリが終了しても残るよう、渡した時点で記録する。
            if records[item.id] != .added { setRecord(item, .unconfirmed) }
            try? await Task.sleep(for: departureTimeout)
            if current == item, !hasLeftApp { fail(item, "WhatsAppに切り替わりませんでした。") }
        } catch WhatsAppHandoffError.notInstalled {
            // 残りのパックも同じ理由で失敗するので、順番を進めない。
            current = nil
            alertMessage = WhatsAppHandoffError.notInstalled.localizedDescription
        } catch {
            fail(item, error.localizedDescription)
        }
    }

    /// 失敗しても残りのパックは続けられる。
    private func fail(_ item: Item, _ message: String) {
        failures[item.id] = message
        handled.insert(item.id)
        current = nil
    }

    func didEnterBackground() { if current != nil { hasLeftApp = true } }

    func didBecomeActive() {
        guard let item = current, hasLeftApp else { return }
        handled.insert(item.id)
        current = nil
    }

    func setAdded(_ item: Item, _ isAdded: Bool) { setRecord(item, isAdded ? .added : .unconfirmed) }

    private func setRecord(_ item: Item, _ state: WhatsAppPackRecords.State) {
        store.set(item.id, state)
        records[item.id] = state
    }
}
