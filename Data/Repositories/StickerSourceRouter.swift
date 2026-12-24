import Foundation

/// リンクを見分けて、それぞれのサービスの取得処理に渡す。
struct StickerSourceRouter: StickerSourceRepository {
    let line: any StickerSourceRepository
    let signal: any StickerSourceRepository

    func resolve(_ text: String) async throws -> StickerSource {
        switch try StickerLink.parse(text) {
        case .line: try await line.resolve(text)
        case .signal: try await signal.resolve(text)
        }
    }

    func productInfo(for source: StickerSource) async throws -> ProductInfo { try await repository(source).productInfo(for: source) }
    func stagePack(for info: ProductInfo, progress: @escaping ProgressHandler) async throws -> LocatedPack {
        try await repository(info.source).stagePack(for: info, progress: progress)
    }
    func discard(_ staged: LocatedPack) async { try? await repository(staged.pack.source).discard(staged) }

    private func repository(_ source: StickerSource) throws -> any StickerSourceRepository {
        switch source.platform {
        case .lineImported: line
        case .signal: signal
        case .userCreated, .fileImported: throw StickerLinkError.unsupported
        }
    }
}
