import Foundation

/// 依存関係の組み立てを1か所にまとめる。
@MainActor
final class AppEnvironment {
    let library: LibraryStore
    let exportManager: ExportManager
    let importUseCase: ImportStickerPackUseCase
    let inbox: SharedInbox
    let studio: StudioRepository
    let faces: FaceStore

    init(layout: StorageLayout = .shared, isShared: Bool = AppGroup.current.isShared,
         line: any LINEStickerFetching = LINEStickerClient(http: HTTPClient()),
         signal: any SignalStickerFetching = SignalStickerClient(http: HTTPClient())) {
        let exporters: [any StickerExporter] = [IMessageExporter(), WhatsAppExporter()]
        let repository = FileStickerLibrary(layout: layout) { pack in exporters.map { $0.validate(pack: pack) } }
        exportManager = ExportManager(exporters: exporters, layout: layout, library: repository,
                                      isShared: isShared, handoff: WhatsAppHandoff())
        let source = StickerSourceRouter(line: LINEStickerRepository(client: line, layout: layout), signal: SignalStickerRepository(client: signal, layout: layout))
        importUseCase = ImportStickerPackUseCase(source: source, library: repository)
        library = LibraryStore(repository: repository, exportManager: exportManager)
        studio = StudioRepository(library: repository)
        faces = FaceStore(repository: FaceRepository(layout: layout))
        inbox = SharedInbox(layout: layout)
    }
}
