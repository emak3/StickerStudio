import Foundation
import Observation

@MainActor @Observable
final class ExportViewModel {
    enum State {
        case preparing(Double)
        case ready(PreparedExport)
        case failed(String)
    }

    private(set) var states: [ExportPlatform: State] = [:]
    /// 変換後の画像がある場所。
    private(set) var directory: URL?
    private(set) var isWorking = false
    var alertMessage: String?

    let located: LocatedPack
    let options: ExportOptions
    @ObservationIgnored private let manager: ExportManager

    init(located: LocatedPack, manager: ExportManager, options: ExportOptions) {
        self.located = located
        self.manager = manager
        self.options = options
    }

    func capabilities(_ platform: ExportPlatform) -> ExporterCapabilities? { manager.capabilities(of: platform) }
    func quickCheck(_ platform: ExportPlatform) -> ExportCapability { manager.validateExport(located.pack, to: platform) }

    func prepare(_ platform: ExportPlatform) async {
        if case .ready = states[platform] { return }
        let check = quickCheck(platform)
        guard check.isSupported else { states[platform] = .failed(check.reason ?? "対応していません。"); return }
        states[platform] = .preparing(0)
        do {
            let export = try await manager.optimizeAssets(located, for: platform, options: options) { [weak self] value in
                Task { @MainActor in
                    guard let self, let value, case .preparing(let current) = self.states[platform], value > current else { return }
                    self.states[platform] = .preparing(value)
                }
            }
            directory = await manager.preparedDirectory(located, for: platform, options: options)
            states[platform] = .ready(export)
        } catch {
            states[platform] = error.isCancellation ? nil : .failed(error.localizedDescription)
        }
    }

    func retry(_ platform: ExportPlatform) async {
        states[platform] = nil
        await prepare(platform)
    }

    func addToiMessage() async {
        await perform { _ = try await self.manager.exportToiMessage(self.located, options: self.options) }
    }

    func removeFromiMessage() async {
        await perform { try await self.manager.removeFromiMessage(self.located.id) }
    }

    private func perform(_ operation: () async throws -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do { try await operation() } catch { if !error.isCancellation { alertMessage = error.localizedDescription } }
    }
}
