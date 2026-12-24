import Foundation
import Observation

/// 画面間で共有するライブラリの状態。
@MainActor @Observable
final class LibraryStore {
    private(set) var packs: [LocatedPack] = []
    private(set) var publishedIDs: Set<UUID> = []
    /// WhatsAppに渡したことがあるパック。追加できたかまでは分からない。
    private(set) var whatsAppIDs: Set<UUID> = []
    private(set) var isLoaded = false
    var errorMessage: String?
    /// 保存したばかりのスタンプ。手帳を開いたときに、そのページを見せる。
    var focusedSticker: (pack: UUID, sticker: String)?

    @ObservationIgnored let repository: any StickerLibraryRepository
    @ObservationIgnored private let exportManager: ExportManager
    @ObservationIgnored private let whatsAppRecords: WhatsAppPackRecords

    init(repository: any StickerLibraryRepository, exportManager: ExportManager, whatsAppRecords: WhatsAppPackRecords = .init()) {
        self.whatsAppRecords = whatsAppRecords
        self.repository = repository
        self.exportManager = exportManager
    }

    /// 最近追加または編集したパック。
    var recent: [LocatedPack] { Array(packs.sorted { $0.pack.contentDate > $1.pack.contentDate }.prefix(8)) }

    /// まだどこにも書き出していないパック。
    var unexported: [LocatedPack] { packs.filter { !$0.pack.stickers.isEmpty && !publishedIDs.contains($0.id) && !whatsAppIDs.contains($0.id) } }

    /// スタジオで編集できるパック。最近変更したものから並べる。
    var editable: [LocatedPack] { packs.filter(\.pack.source.isEditable).sorted { $0.pack.contentDate > $1.pack.contentDate } }

    func pack(_ id: UUID) -> LocatedPack? { packs.first { $0.id == id } }

    func existing(for source: StickerSource) -> LocatedPack? { packs.first { $0.pack.source == source } }

    func reload() async {
        do {
            packs = try await repository.loadPacks()
            refreshPublished()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoaded = true
    }

    /// 1つのパックの変更だけを反映する。
    func apply(_ located: LocatedPack) {
        if let index = packs.firstIndex(where: { $0.id == located.id }) { packs[index] = located } else { packs.insert(located, at: 0) }
    }

    func refreshPublished() {
        publishedIDs = Set(packs.map(\.id).filter(exportManager.isPublishedToiMessage))
        let identifiers = whatsAppRecords.all.keys
        whatsAppIDs = Set(packs.map(\.id).filter { id in
            let prefix = WhatsAppExporter.identifierPrefix(id)
            return identifiers.contains { $0.hasPrefix(prefix) }
        })
    }

    /// 編集したパックがiMessageに追加済みなら、新しい内容に入れ替える。変更がなければ何もしない。
    func syncEditedPacks() async {
        for located in editable {
            do { try await exportManager.refreshiMessage(located) } catch {
                errorMessage = "「\(located.pack.title)」のiMessageのスタンプを更新できませんでした。\(error.localizedDescription)"
            }
        }
        refreshPublished()
    }

    func delete(_ id: UUID) async {
        do {
            try await repository.delete(id)
            packs.removeAll { $0.id == id }
            publishedIDs.remove(id)
        } catch {
            errorMessage = error.localizedDescription
            await reload()
        }
    }

    /// 並び順を変える。並べ替えの途中で追加されたパックは末尾に残す。
    func setOrder(_ ids: [UUID]) async {
        let rank = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        packs = packs.enumerated().sorted { (rank[$0.element.id] ?? .max, $0.offset) < (rank[$1.element.id] ?? .max, $1.offset) }.map(\.element)
        do { try await repository.saveOrder(packs.map(\.id)) } catch { errorMessage = error.localizedDescription }
    }
}
