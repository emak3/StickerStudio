import SwiftUI

struct PackDetailView: View {
    let environment: AppEnvironment
    let packID: UUID
    @Environment(LibraryStore.self) private var library
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var selected: StickerSelection?
    @State private var exporting: ExportRequest?
    @State private var copiedCount = 0
    @State private var pendingDeletion: LocatedPack?

    var body: some View {
        if let located = library.pack(packID) {
            let isEmpty = located.pack.stickers.isEmpty
            let notes = [located.pack.summary, notice(for: located.pack)].compactMap(\.self)
            StickerAlbum(located: located, opensCover: Preferences.shared.opensCover, onExport: isEmpty ? nil : { exporting = ExportRequest(packs: [located], platform: $0) }, hasNote: !notes.isEmpty && !isEmpty) { sticker, _ in
                Button { selected = StickerSelection(sticker: sticker, pack: located) } label: { PastedSticker(sticker: sticker, located: located).contentShape(.rect) }
                    .buttonStyle(TileButtonStyle()).accessibilityLabel(located.spokenName(sticker))
            } empty: {
                ContentUnavailableView("スタンプはまだありません", systemImage: "face.smiling")
            } note: {
                VStack(alignment: .leading, spacing: DS.Space.m) { ForEach(notes, id: \.self) { Text($0).font(.body) } }
            } controls: { menu(located) }
            .navigationTitle(located.pack.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Text("") } // 名前は本文に大きく表示する。
                ToolbarItem(placement: .primaryAction) { menu(located) }
            }
            .deletionDialog(for: located, pending: $pendingDeletion) { id in
                Task { await library.delete(id); dismiss() }
            }
            .linkCopiedFeedback(trigger: copiedCount)
            .sheet(item: $exporting, onDismiss: library.refreshPublished) { ExportSheet(environment: environment, request: $0) }
            .stickerDetail($selected)
        } else {
            ContentUnavailableView("パックが見つかりません", systemImage: "questionmark.folder")
        }
    }

    private func menu(_ located: LocatedPack) -> some View {
        Menu("その他", systemImage: "ellipsis") {
            if located.pack.source.isEditable {
                Button("スタジオで編集", systemImage: "pencil") { router.open(packID, in: .studio) }
                Divider()
            }
            if !located.pack.stickers.isEmpty {
                PackShareMenuItems(pack: located.pack, onCopy: { copiedCount += 1 }) { exporting = ExportRequest(packs: [located], platform: $0) }
                Divider()
            }
            Button("パックを削除", systemImage: "trash", role: .destructive) { pendingDeletion = located }
        }
    }

    private func notice(for pack: StickerPack) -> String? {
        var notes: [String] = []
        if let count = pack.originalMetadata["skippedCount"] { notes.append("読み込めなかったスタンプが\(count)個あります。") }
        if pack.originalMetadata["resourceType"]?.contains("TEXT") == true {
            notes.append("文字を差し込むタイプのスタンプです。文字が入っていない元の画像を表示しています。")
        }
        if pack.originalMetadata["hasSound"] != nil { notes.append("音声は元データとして保存されますが、書き出しには含まれません。") }
        return notes.isEmpty ? nil : notes.joined(separator: "\n")
    }
}

/// 書き出しの操作。画像の上に浮かせて、いつでも押せるようにする。
struct ExportBar: View {
    /// 手帳の下に空けておく高さ。
    static let height: CGFloat = 76
    let located: LocatedPack
    let onExport: (ExportPlatform) -> Void
    @Environment(LibraryStore.self) private var library

    var body: some View {
        GlassEffectContainer(spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                ForEach(ExportPlatform.allCases) { platform in
                    let isDone = platform == .iMessage && library.publishedIDs.contains(located.id)
                    Button { onExport(platform) } label: {
                        HStack(spacing: DS.Space.s) {
                            PlatformIcon(platform: platform)
                            Text(platform.displayName).lineLimit(1).minimumScaleFactor(0.7)
                            if isDone { Image(systemName: "checkmark").font(.subheadline.bold()).foregroundStyle(.secondary) }
                        }
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .accessibilityLabel("\(platform.displayName)に書き出す" + (isDone ? "、追加済み" : ""))
                    .accessibilityShowsLargeContentViewer { Label { Text(platform.displayName) } icon: { PlatformIcon(platform: platform) } }
                }
            }
            .buttonStyle(.glass).controlSize(.large)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge).frame(maxWidth: 480)
        .padding(.horizontal, DS.Space.margin).padding(.vertical, DS.Space.s)
    }
}

struct StickerDetailView: View {
    let sticker: Sticker
    let located: LocatedPack
    /// 読み込んだスタンプを編集する操作。自作のスタンプには出さない。
    var onEdit: (() -> Void)?
    @State private var savedCount = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    StickerImage(sticker: sticker, location: located)
                        .frame(maxWidth: .infinity).frame(height: 280)
                        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                }
                if let onEdit { Section { Button("スタジオで編集", systemImage: "pencil", action: onEdit) } }
                StickerDownloadSection(sticker: sticker, located: located) { savedCount += 1 }
                Section(located.pack.source.isEditable ? "作成した画像" : "元の画像") {
                    LabeledContent("形式", value: sticker.originalFormat.displayName)
                    LabeledContent("大きさ", value: "\(sticker.width) × \(sticker.height)")
                    LabeledContent("サイズ", value: sticker.fileSize.formattedBytes)
                    if sticker.isAnimated {
                        LabeledContent("コマ数", value: "\(sticker.frameCount)")
                        LabeledContent("長さ", value: Duration.seconds(sticker.duration)
                            .formatted(.units(allowed: [.seconds], width: .abbreviated, fractionalPart: .show(length: 2))))
                    }
                }
                if sticker.metadata["missingAnimation"] != nil {
                    Section { Label("このスタンプのアニメーションは提供されていないため、静止画です。", systemImage: "info.circle") }
                }
            }
            .actionFeedback("画像を保存しました", trigger: savedCount)
            .navigationTitle("スタンプ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了", systemImage: "checkmark") { dismiss() } } }
        }
        .presentationDetents([.large])
    }
}

/// スタンプの詳細を開く。編集は、詳細を閉じてから始める。
private struct StickerDetailSheet: ViewModifier {
    @Binding var selection: StickerSelection?
    @State private var editing: StickerSelection?
    @Environment(CreationFlow.self) private var creation
    @Environment(LibraryStore.self) private var library

    func body(content: Content) -> some View {
        content.sheet(item: $selection, onDismiss: edit) { item in
            StickerDetailView(sticker: item.sticker, located: item.pack, onEdit: item.pack.pack.source.isEditable ? nil : { editing = item; selection = nil })
        }
    }

    private func edit() {
        guard let item = editing else { return }
        editing = nil
        do { try creation.start(copying: item.sticker, of: item.pack) } catch { library.errorMessage = error.localizedDescription }
    }
}

extension View {
    func stickerDetail(_ selection: Binding<StickerSelection?>) -> some View { modifier(StickerDetailSheet(selection: selection)) }
}
