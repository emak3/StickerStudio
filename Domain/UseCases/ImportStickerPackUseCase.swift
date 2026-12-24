import Foundation

/// インポートの一連の流れ。UIは各段階の結果だけを受け取る。
struct ImportStickerPackUseCase: Sendable {
    let source: any StickerSourceRepository
    let library: any StickerLibraryRepository

    func fetchInfo(from text: String) async throws -> ProductInfo {
        try await source.productInfo(for: source.resolve(text))
    }

    func stage(_ info: ProductInfo, progress: @escaping ProgressHandler) async throws -> LocatedPack {
        do {
            return try await source.stagePack(for: info, progress: progress)
        } catch {
            if !error.isCancellation {
                await library.record(.init(kind: .importPack, outcome: .failure, title: info.title,
                                           detail: error.localizedDescription))
            }
            throw error
        }
    }

    func savedStickers(for staged: LocatedPack) async -> Set<String> { await library.savedStickers(for: staged.pack.source) }

    /// - Parameter ids: ライブラリに加えるスタンプ。nilならすべて。
    func commit(_ staged: LocatedPack, selecting ids: Set<String>? = nil) async throws -> LocatedPack {
        do {
            let pack = try await library.commit(staged, selecting: ids ?? Set(staged.pack.stickers.map(\.id)))
            await library.record(.init(kind: .importPack, outcome: .success, title: pack.pack.title,
                                       detail: "\(pack.pack.stickers.count)個のスタンプ"))
            return pack
        } catch {
            await library.record(.init(kind: .importPack, outcome: .failure, title: staged.pack.title,
                                       detail: error.localizedDescription))
            throw error
        }
    }

    func discard(_ staged: LocatedPack) async { await source.discard(staged) }
}
