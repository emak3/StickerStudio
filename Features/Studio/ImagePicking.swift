import CoreTransferable
import ImageIO
import ImagePlayground
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum ImagePickSource: Identifiable {
    /// ジェン文字は、`supportsImagePlayground` がtrueの端末でだけ選べるようにする。
    case photos, files, genmoji
    static let photographs: [Self] = [.photos, .files]
    var id: Self { self }
    var title: String { switch self { case .photos: "写真を選ぶ"; case .files: "ファイルを選ぶ"; case .genmoji: "ジェン文字を作成" } }
    var symbol: String { switch self { case .photos: "photo"; case .files: "folder"; case .genmoji: "face.dashed" } }
}

/// 選んだ画像を一時フォルダにコピーしたもの。メモリに載せずにファイルのまま受け取る。
private struct PickedImage: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            PickedImage(url: try ImagePicking.copy(received.file))
        }
    }
}

private struct PickedVideo: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in PickedVideo(url: try ImagePicking.copy(received.file)) }
    }
}

enum ImagePicking {
    static let folder = URL.temporaryDirectory.appending(path: "StudioPick", directoryHint: .isDirectory)

    static func copy(_ url: URL) throws -> URL {
        let directory = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appending(path: url.lastPathComponent)
        try FileManager.default.copyItem(at: url, to: target)
        return target
    }

    /// 用意した絵を、画像として使えるファイルにする。使い終わったら `discard` で消す。
    static func write(_ raster: Raster, name: String) throws -> URL {
        let directory = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory), file = directory.appending(path: "\(name).png")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try ImageEncoder.png(raster).write(to: file)
        return file
    }

    /// ジェン文字に入っている、いちばん大きい絵を画像にする。
    static func write(_ glyph: NSAdaptiveImageGlyph) throws -> URL {
        guard let source = CGImageSourceCreateWithData(glyph.imageContent as CFData, nil),
              let image = (0..<CGImageSourceGetCount(source)).compactMap({ CGImageSourceCreateImageAtIndex(source, $0, nil) }).max(by: { $0.width < $1.width }) else { throw StudioAssetError.unreadable }
        return try write(Raster(image, width: image.width, height: image.height), name: "genmoji")
    }

    /// 文字だけのスタンプの土台にする、透明な画像。
    static func blank() throws -> URL { try write(Raster(size: CGSize(width: 512, height: 512)) { _ in }, name: "blank") }

    /// 選んだものを、動画のファイルにする。Live Photosでは、写真と一緒に記録された動画を使う。
    static func video(_ item: PhotosPickerItem) async throws -> URL? {
        if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) { return try await item.loadTransferable(type: PickedVideo.self)?.url }
        guard item.isLivePhoto, let photo = try await item.loadTransferable(type: PHLivePhoto.self),
              let resource = PHAssetResource.assetResources(for: photo).first(where: { $0.type == .pairedVideo }) else { return nil }
        let directory = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory), file = directory.appending(path: "live.mov")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        try await PHAssetResourceManager.default().writeData(for: resource, toFile: file, options: options)
        return file
    }

    static func discard(_ urls: [URL]) {
        for url in urls where url.path.hasPrefix(folder.path) { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    }
}

private struct ImagePickerModifier: ViewModifier {
    @Binding var source: ImagePickSource?
    let allowsMultiple: Bool
    let allowsVideo: Bool
    let onPick: ([URL]) -> Void
    @State private var items: [PhotosPickerItem] = []
    @State private var isLoading = false
    /// ジェン文字の画面で作ったもの。
    @State private var creation: GenmojiCreator.Result?
    @State private var failedCount = 0
    @State private var errorMessage: String?

    func body(content: Content) -> some View {
        content
            // 元の形式のまま受け取り、変換による劣化を避ける。選んだ順番も保つ。
            .photosPicker(isPresented: presented(.photos), selection: $items, maxSelectionCount: allowsMultiple ? 100 : 1,
                          selectionBehavior: .ordered, matching: allowsVideo ? .any(of: [.images, .videos]) : .images, preferredItemEncoding: .current)
            .fileImporter(isPresented: presented(.files), allowedContentTypes: [.image], allowsMultipleSelection: allowsMultiple) { result in
                let urls: [URL]
                do { urls = try result.get() } catch { errorMessage = "ファイルを開けませんでした。\(error.localizedDescription)"; return }
                guard !urls.isEmpty else { return }
                load(urls) { url in
                    let isScoped = url.startAccessingSecurityScopedResource()
                    defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
                    return try ImagePicking.copy(url)
                }
            }
            // 閉じ終わってから読み込む。続けて開く画面と重ならないようにする。
            .sheet(isPresented: presented(.genmoji), onDismiss: useCreation) {
                GenmojiCreator { creation = $0; source = nil }.ignoresSafeArea()
            }
            .onChange(of: items) { _, new in
                guard !new.isEmpty else { return }
                items = []
                let isMoving = { (item: PhotosPickerItem) in item.supportedContentTypes.contains { $0.conforms(to: .movie) } }
                if allowsVideo, new.count == 1, isMoving(new[0]) || new[0].isLivePhoto { return load(new) { try await ImagePicking.video($0) } }
                if allowsVideo, new.contains(where: isMoving) { errorMessage = VideoClipError.severalVideos.localizedDescription; return }
                load(new) { try await $0.loadTransferable(type: PickedImage.self)?.url }
            }
            .overlay { if isLoading { ActivityOverlay(message: allowsVideo ? "読み込んでいます" : "画像を読み込んでいます") } }
            .alert("\(failedCount)個を読み込めませんでした", isPresented: Binding(get: { failedCount > 0 }, set: { if !$0 { failedCount = 0 } })) {
                Button("OK", role: .cancel) {}
            } message: { Text("iCloudにある写真や動画は、インターネットに接続してからもう一度お試しください。") }
            .alert(errorMessage ?? "", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) { Button("OK", role: .cancel) {} }
    }

    private func useCreation() {
        switch creation {
        case .glyph(let glyph): load([glyph]) { try ImagePicking.write($0) }
        case .image(let url): load([url], ImagePicking.copy)
        case nil: break
        }
        creation = nil
    }

    private func presented(_ value: ImagePickSource) -> Binding<Bool> {
        Binding(get: { source == value }, set: { if !$0, source == value { source = nil } })
    }

    private func load<Item: Sendable>(_ items: [Item], _ copy: @escaping @Sendable (Item) async throws -> URL?) {
        isLoading = true
        Task {
            var urls: [URL] = []
            for item in items { // 大きな写真を同時に展開しないよう、1枚ずつ処理する。
                if let url = try? await Task.detached(operation: { try await copy(item) }).value { urls.append(url) }
            }
            isLoading = false
            failedCount = items.count - urls.count
            if !urls.isEmpty { onPick(urls) }
        }
    }
}

/// ジェン文字を作る、システムの画面。
/// SwiftUIの `imagePlaygroundSheet` は、押してからシートが出るまで3秒以上かかる（iOS 27.3のiPhone Airで測定）ので使わない。
private struct GenmojiCreator: UIViewControllerRepresentable {
    enum Result { case glyph(NSAdaptiveImageGlyph), image(URL) }
    /// 作ったもの。やめたときはnil。
    let onFinish: (Result?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> ImagePlaygroundViewController {
        let controller = ImagePlaygroundViewController()
        // 絵文字のスタイルだけにすると、画像ではなくジェン文字で受け取る。
        controller.allowedGenerationStyles = [.emoji]
        controller.selectedGenerationStyle = .emoji
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: ImagePlaygroundViewController, context: Context) { context.coordinator.onFinish = onFinish }

    @MainActor final class Coordinator: NSObject, ImagePlaygroundViewController.Delegate {
        var onFinish: (Result?) -> Void = { _ in }
        func imagePlaygroundViewController(_ controller: ImagePlaygroundViewController, didCreateImageAt imageURL: URL) { onFinish(.image(imageURL)) }
        func imagePlaygroundViewController(_ controller: ImagePlaygroundViewController, didCreate adaptiveImageGlyph: NSAdaptiveImageGlyph) { onFinish(.glyph(adaptiveImageGlyph)) }
        func imagePlaygroundViewControllerDidCancel(_ controller: ImagePlaygroundViewController) { onFinish(nil) }
    }
}

private extension PhotosPickerItem {
    var isLivePhoto: Bool { supportedContentTypes.contains { $0.conforms(to: .livePhoto) } }
}

extension View {
    func imagePicker(_ source: Binding<ImagePickSource?>, allowsMultiple: Bool = true, allowsVideo: Bool = false, onPick: @escaping ([URL]) -> Void) -> some View {
        modifier(ImagePickerModifier(source: source, allowsMultiple: allowsMultiple, allowsVideo: allowsVideo, onPick: onPick))
    }
}

/// 終わるまで操作を止める処理の表示。
struct ActivityOverlay: View {
    let message: String
    var onCancel: (() -> Void)?
    var body: some View {
        ZStack {
            Color.black.opacity(0.15).ignoresSafeArea()
            VStack(spacing: DS.Space.m) { ProgressView(); Text(message).font(.subheadline).multilineTextAlignment(.center)
                if let onCancel { Button("やめる", action: onCancel).font(.subheadline.weight(.semibold)).frame(minHeight: DS.Size.touch) }
            }
                .padding(DS.Space.l)
                .glassEffect(.regular, in: .rect(cornerRadius: DS.Radius.medium))
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}
