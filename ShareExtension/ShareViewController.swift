import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// LINEやSignalの共有シートからURLを受け取り、本体に預ける。
///
/// Share Extensionから本体を起動する公開APIはない。レスポンダチェーンをたどって
/// openURLを呼ぶ方法は非公式で動作も保証されないため使わず、次の操作を画面で案内する。
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        Task { show(await receive()) }
    }

    private func receive() async -> Result<Void, any Error> {
        do {
            let text = try await sharedText()
            _ = try StickerLink.parse(text)
            guard AppGroup.current.isShared else { throw ShareError.notShared }
            try SharedInbox(layout: .shared).put(text)
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    private func sharedText() async throws -> String {
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let providers = items.flatMap { $0.attachments ?? [] }
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL { return url.absoluteString }
        }
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            if let text = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String { return text }
        }
        if let text = items.compactMap({ $0.attributedContentText?.string }).first(where: { !$0.isEmpty }) { return text }
        throw StickerLinkError.noURL
    }

    private func show(_ result: Result<Void, any Error>) {
        let host = UIHostingController(rootView: ShareResultView(result: result.mapError { $0 }) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}

enum ShareError: LocalizedError {
    case notShared
    var errorDescription: String? {
        "この署名ではアプリとデータを共有できません。リンクをコピーして、アプリの「スタンプを読み込む」に貼り付けてください。"
    }
}

private struct ShareResultView: View {
    let result: Result<Void, any Error>
    let done: () -> Void

    var body: some View {
        NavigationStack {
            Group {
                switch result {
                case .success:
                    ContentUnavailableView("リンクを受け取りました", systemImage: "checkmark.circle",
                                           description: Text("Sticker Studioを開くと、読み込みが始まります。"))
                case .failure(let error):
                    ContentUnavailableView("受け取れませんでした", systemImage: "exclamationmark.triangle",
                                           description: Text(error.localizedDescription))
                }
            }
            .navigationTitle("Sticker Studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了", systemImage: "checkmark", action: done) } }
        }
    }
}
