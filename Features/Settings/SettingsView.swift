import SwiftUI

struct SettingsView: View {
    let environment: AppEnvironment
    @Environment(LibraryStore.self) private var library
    @AppStorage("autoPublishToiMessage") private var autoPublish = false
    @State private var usage: StorageUsage?
    @State private var icon = AppIcon.current
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if UIApplication.shared.supportsAlternateIcons {
                    Section {
                        NavigationLink { AppIconView(icon: $icon) } label: {
                            LabeledContent("アプリアイコン") { Image(icon.preview).resizable().frame(width: 32, height: 32).accessibilityLabel(icon.name) }
                        }
                    }
                }
                Section("ストレージ") {
                    NavigationLink { StorageView(usage: $usage) } label: {
                        LabeledContent("使用量", value: usage?.total.formattedBytes ?? "計算中…")
                    }
                    NavigationLink("履歴") { HistoryView() }
                }
                Section("スタンプの読み込み") { Toggle("読み込んだらiMessageに追加", isOn: $autoPublish) }
                Section("WhatsApp") { WhatsAppMarginPicker() }
                if !AppGroup.current.isShared {
                    Section { LabeledContent("iMessageとの共有", value: "利用不可") } footer: {
                        Text("この署名ではApp Groupを利用できません。App Groupを含むプロビジョニングプロファイルで署名し直すと、iMessageと共有シートを使えるようになります。")
                    }
                }
                Section("このアプリについて") {
                    LabeledContent("バージョン", value: Self.version)
                    NavigationLink("プライバシー") { PrivacyView() }
                    NavigationLink("ライセンス") { LicensesView() }
                }
            }
            .navigationTitle("設定").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了", systemImage: "checkmark") { dismiss() } } }
            .task(id: library.packs) { await refresh() }
        }
    }

    private func refresh() async { usage = await library.repository.storageUsage() }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] ?? "")（\(info?["CFBundleVersion"] ?? "")）"
    }
}

struct StorageView: View {
    @Binding var usage: StorageUsage?
    @Environment(LibraryStore.self) private var library
    @State private var isConfirming = false
    @State private var isChecking = false
    @State private var report: IntegrityReport?

    var body: some View {
        List {
            Section {
                LabeledContent("元の画像", value: (usage?.originals ?? 0).formattedBytes)
                LabeledContent("iMessage用", value: (usage?.iMessage ?? 0).formattedBytes)
                LabeledContent("キャッシュ", value: (usage?.cache ?? 0).formattedBytes)
            }
            Section {
                Button("キャッシュを削除", role: .destructive) { isConfirming = true }
                    .disabled((usage?.cache ?? 0) == 0)
                    .confirmationDialog("キャッシュを削除しますか？", isPresented: $isConfirming, titleVisibility: .visible) {
                        Button("キャッシュを削除", role: .destructive) { Task { await clear() } }
                    } message: { Text("元の画像と、iMessageに追加したスタンプは残ります。") }
            }
            Section {
                Button { Task { await verify() } } label: {
                    HStack { Text("データを点検"); if isChecking { Spacer(); ProgressView() } }
                }
                .disabled(isChecking)
            } footer: { if let report { Text(summary(report)) } }
            if let usage, !library.packs.isEmpty {
                Section("パック別") {
                    ForEach(library.packs.sorted { (usage.perPack[$0.id] ?? 0) > (usage.perPack[$1.id] ?? 0) }) { located in
                        LabeledContent(located.pack.title, value: (usage.perPack[located.id] ?? 0).formattedBytes)
                    }
                }
            }
        }
        .navigationTitle("ストレージ")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func clear() async {
        do { try await library.repository.clearCache() } catch { library.errorMessage = error.localizedDescription }
        usage = await library.repository.storageUsage()
    }

    private func verify() async {
        isChecking = true
        report = await library.repository.verifyIntegrity()
        await library.reload()
        usage = await library.repository.storageUsage()
        isChecking = false
    }

    private func summary(_ report: IntegrityReport) -> String {
        var lines = ["\(report.checkedPacks)パックを点検しました。"]
        if !report.recovered.isEmpty { lines.append("修復：\(report.recovered.joined(separator: "、"))") }
        if !report.damaged.isEmpty { lines.append("破損：\(report.damaged.joined(separator: "、"))。もう一度読み込むと直ります。") }
        if report.recovered.isEmpty && report.damaged.isEmpty { lines.append("問題はありませんでした。") }
        return lines.joined(separator: "\n")
    }
}

struct HistoryView: View {
    @Environment(LibraryStore.self) private var library
    @State private var entries: [HistoryEntry]?
    @State private var isConfirming = false

    var body: some View {
        List(entries ?? []) { entry in
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title).font(.headline)
                    Text(entry.kind == .importPack ? "スタンプの読み込み" : "\(entry.platform?.displayName ?? "")に書き出し").font(.subheadline).foregroundStyle(.secondary)
                    if entry.outcome == .failure { Text(entry.detail).font(.subheadline).foregroundStyle(.secondary) }
                    Text(entry.date, format: .dateTime).font(.caption).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: entry.outcome == .failure ? "exclamationmark.triangle"
                      : entry.kind == .importPack ? "square.and.arrow.down" : "square.and.arrow.up")
                    .foregroundStyle(entry.outcome == .failure ? .red : .accentColor)
            }
            .accessibilityElement(children: .combine)
        }
        .overlay { if entries?.isEmpty == true { ContentUnavailableView("履歴がありません", systemImage: "clock") } }
        .navigationTitle("履歴")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if entries?.isEmpty == false {
                Button("履歴を消去", systemImage: "trash") { isConfirming = true }
                    .confirmationDialog("履歴を消去しますか？", isPresented: $isConfirming, titleVisibility: .visible) {
                        Button("履歴を消去", role: .destructive) { Task { await library.repository.clearHistory(); entries = [] } }
                    } message: { Text("スタンプは削除されません。") }
            }
        }
        .task { entries = await library.repository.history() }
    }
}

struct PrivacyView: View {
    var body: some View {
        List {
            Section("通信") {
                Text("スタンプを読み込むときだけ、取得元（LINEかSignal）のサーバーにHTTPSで接続します。それ以外の通信はしません。")
                Text("LINEやSignalのログイン情報は使用も保存もしません。利用状況の収集も行いません。")
            }
            Section("保存") {
                Text("スタンプと履歴は、このデバイスの中だけに保存されます。")
                Text("「写真に保存」を選んだ画像だけを写真に追加します。ほかの写真は読み取りません。")
                Text("WhatsAppに渡すデータは、このデバイス限定のペーストボードに最長60秒だけ置かれます。")
            }
            Section("著作権") {
                Text("スタンプの著作権は、それぞれの権利者にあります。利用する権利があるものだけを個人で使用し、再配布しないでください。各サービスの利用規約もご確認ください。")
            }
        }
        .navigationTitle("プライバシー")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct LicensesView: View {
    private struct Item: Identifiable { let id: String; let file: String }
    private let items = [Item(id: "ZIPFoundation", file: "LICENSE-ZIPFoundation"), Item(id: "libwebp", file: "LICENSE-libwebp"),
                         Item(id: "libwebp-Xcode", file: "LICENSE-libwebp-Xcode")]

    var body: some View {
        List {
            Section("ソフトウェア") { ForEach(items, content: link) }
            Section("フォント") { ForEach(TextRenderer.bundled.map { Item(id: $0.displayName, file: "OFL-" + $0.name.replacing("-Regular", with: "")) }, content: link) }
        }
        .navigationTitle("ライセンス")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func link(_ item: Item) -> some View {
        NavigationLink(item.id) {
            ScrollView {
                Text(text(item.file)).font(.footnote.monospaced()).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
            }
            .navigationTitle(item.id)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func text(_ name: String) -> String {
        Bundle.main.url(forResource: name, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }
}
