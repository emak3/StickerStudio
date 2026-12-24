import Foundation
import Observation

@MainActor @Observable
final class ImportViewModel {
    enum Phase {
        case input
        case fetchingInfo
        case downloading(ProductInfo, Double?)
        case ready(LocatedPack)
        case saving(LocatedPack)
        case finished(LocatedPack)
    }

    private(set) var phase = Phase.input
    private(set) var errorMessage: String?
    var text = ""
    /// ライブラリに加えるスタンプ。
    var selection: Set<String> = []
    /// すでにライブラリにあるスタンプ。
    private(set) var saved: Set<String> = []

    @ObservationIgnored private let useCase: ImportStickerPackUseCase
    @ObservationIgnored private var task: Task<Void, Never>?

    init(useCase: ImportStickerPackUseCase, text: String?) {
        self.useCase = useCase
        self.text = text ?? ""
    }

    var isBusy: Bool {
        switch phase {
        case .fetchingInfo, .downloading, .saving: true
        default: false
        }
    }

    var staged: LocatedPack? {
        switch phase {
        case .ready(let pack), .saving(let pack): pack
        default: nil
        }
    }

    /// 入力中に、通信せず分かる範囲で確認した結果。
    var inputProblem: String? {
        guard !text.isEmpty else { return nil }
        do { _ = try StickerLink.parse(text); return nil } catch { return error.localizedDescription }
    }

    var canLoad: Bool { !text.isEmpty && inputProblem == nil && !isBusy }

    func load() {
        guard canLoad else { return }
        errorMessage = nil
        phase = .fetchingInfo
        let text = text
        let onProgress: ProgressHandler = { [weak self] value in
            Task { @MainActor in self?.updateProgress(value) }
        }
        task = Task {
            do {
                let info = try await useCase.fetchInfo(from: text)
                phase = .downloading(info, nil)
                let staged = try await useCase.stage(info, progress: onProgress)
                let saved = await useCase.savedStickers(for: staged)
                if Task.isCancelled { await useCase.discard(staged); return }
                self.saved = saved
                selection = Set(staged.pack.stickers.map(\.id)).subtracting(saved)
                phase = .ready(staged)
            } catch {
                guard !Task.isCancelled else { return }
                fail(error)
            }
        }
    }

    private func updateProgress(_ value: Double?) {
        guard case .downloading(let info, let current) = phase else { return }
        // 進捗の通知は順不同で届くことがあるので、後戻りさせない。
        if let value, let current, value < current { return }
        phase = .downloading(info, value ?? current)
    }

    func cancel() {
        task?.cancel()
        task = nil
        if case .ready(let staged) = phase { Task { [useCase] in await useCase.discard(staged) } }
        phase = .input
    }

    func commit() async -> LocatedPack? {
        guard case .ready(let staged) = phase else { return nil }
        phase = .saving(staged)
        do {
            let pack = try await useCase.commit(staged, selecting: selection)
            phase = .finished(pack)
            return pack
        } catch {
            phase = .ready(staged)
            errorMessage = error.localizedDescription
            return nil
        }
    }

    private func fail(_ error: any Error) {
        phase = .input
        if !error.isCancellation { errorMessage = error.localizedDescription }
    }
}
