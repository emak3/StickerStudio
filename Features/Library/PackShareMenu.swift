import SwiftUI
import UIKit

/// パックの詳細と長押しメニューで共通の、書き出しと共有の項目。
struct PackShareMenuItems: View {
    let pack: StickerPack
    let onCopy: () -> Void
    let onExport: (ExportPlatform) -> Void

    var body: some View {
        ForEach(ExportPlatform.allCases) { platform in
            Button { onExport(platform) } label: { Label("\(platform.displayName)に書き出す", image: platform.menuIconName) }
        }
        // 取得元のリンクが分からないパックでは表示しない。
        if let url = pack.source.shareURL {
            Divider()
            Button("リンクをコピー", systemImage: "link") {
                UIPasteboard.general.url = url
                onCopy()
            }
            ShareLink("共有", item: url, subject: Text(pack.title))
        }
    }
}

/// ホームとスタジオに並べたパックの、長押しのメニュー。
private struct PackActions: ViewModifier {
    let located: LocatedPack
    let environment: AppEnvironment
    @Environment(LibraryStore.self) private var library
    @State private var exporting: ExportRequest?
    @State private var pendingDeletion: LocatedPack?
    @State private var copiedCount = 0

    func body(content: Content) -> some View {
        content
            .contextMenu {
                PackShareMenuItems(pack: located.pack, onCopy: { copiedCount += 1 }) { exporting = ExportRequest(packs: [located], platform: $0) }
                Divider()
                Button("パックを削除", systemImage: "trash", role: .destructive) { pendingDeletion = located }
            }
            .sensoryFeedback(.success, trigger: copiedCount)
            .deletionDialog(for: located, pending: $pendingDeletion) { id in Task { await library.delete(id) } }
            .sheet(item: $exporting, onDismiss: library.refreshPublished) { ExportSheet(environment: environment, request: $0) }
    }
}

extension View {
    func packActions(_ located: LocatedPack, environment: AppEnvironment) -> some View { modifier(PackActions(located: located, environment: environment)) }
}
