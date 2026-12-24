import Photos
import SwiftUI
import UniformTypeIdentifiers

enum PhotoSaveError: LocalizedError {
    case denied
    var errorDescription: String? { "写真への追加が許可されていません。「設定」アプリの「Sticker Studio」で、写真への追加を許可してください。" }
}

enum PhotoSaver {
    /// 元のファイルを無加工で写真に追加する。追加だけの権限を使い、既存の写真は読み取らない。
    nonisolated static func save(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw PhotoSaveError.denied }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: url, options: nil)
        }
    }
}

/// 「ファイルに保存」で書き出す元画像。
struct StickerFile: FileDocument {
    static let readableContentTypes: [UTType] = [.png, .gif, .jpeg, .webP]
    let data: Data

    init(url: URL) throws { data = try Data(contentsOf: url) }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

extension StickerImageFormat {
    var contentType: UTType {
        switch self {
        case .png, .apng: .png
        case .gif: .gif
        case .jpeg: .jpeg
        case .webp: .webP
        }
    }
}

struct StickerDownloadSection: View {
    let sticker: Sticker
    let located: LocatedPack
    let onSave: () -> Void
    @State private var isSaving = false
    @State private var file: StickerFile?
    @State private var errorMessage: String?

    var body: some View {
        Section {
            Button("写真に保存", systemImage: "photo.badge.arrow.down") { Task { await saveToPhotos() } }.disabled(isSaving)
            Button("ファイルに保存", systemImage: "folder") {
                do { file = try StickerFile(url: located.originalURL(sticker)) } catch { errorMessage = error.localizedDescription }
            }
        } header: { Text("画像をダウンロード") } footer: {
            if sticker.originalFormat == .apng { Text("動きも含めて保存しますが、写真アプリでは静止画で表示されることがあります。") }
        }
        .fileExporter(isPresented: Binding(get: { file != nil }, set: { if !$0 { file = nil } }), document: file,
                      contentType: sticker.originalFormat.contentType, defaultFilename: "\(located.pack.title) \(sticker.id)") { result in
            switch result {
            case .success: onSave()
            case .failure(let error): errorMessage = error.localizedDescription
            }
        }
        .alert("保存できませんでした", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func saveToPhotos() async {
        isSaving = true
        defer { isSaving = false }
        do { try await PhotoSaver.save(located.originalURL(sticker)); onSave() } catch { errorMessage = error.localizedDescription }
    }
}
