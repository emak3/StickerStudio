import SwiftUI

struct SettingsView: View {
    let environment: AppEnvironment
    @Environment(LibraryStore.self) private var library
    @AppStorage("autoPublishToiMessage") private var autoPublish = false
    @AppStorage("studioAuthor") private var author = ""
    @AppStorage(WhatsAppMargin.presetKey) private var margin = WhatsAppMargin.defaultPreset
    @AppStorage(WhatsAppMargin.customKey) private var customMargin = WhatsAppMargin.defaultCustom
    @Bindable private var preferences = Preferences.shared
    @State private var confirmsReset = false
    @State private var usage: StorageUsage?
    @State private var icon = AppIcon.current
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("見た目") {
                    NavigationLink { NotebookDesignView() } label: {
                        LabeledContent("手帳のデザイン") { Text(preferences.paper.name) }
                    }
                    if UIApplication.shared.supportsAlternateIcons {
                        NavigationLink { AppIconView(icon: $icon) } label: {
                            LabeledContent("アプリアイコン") { Image(icon.preview).resizable().frame(width: 32, height: 32).accessibilityLabel(icon.name) }
                        }
                    }
                    Picker("外観", selection: $preferences.appearance) { ForEach(AppAppearance.allCases) { Text($0.name).tag($0) } }
                    Picker("ライブラリの手帳の大きさ", selection: $preferences.bookSize) { ForEach(BookSize.allCases) { Text($0.name).tag($0) } }
                }
                Section("表示") {
                    Picker("最初に開く画面", selection: $preferences.startTab) { ForEach(AppRouter.Tab.allCases, id: \.self) { Text($0.title).tag($0) } }
                    Toggle("パックを開くとき表紙をめくる", isOn: $preferences.opensCover)
                }
                Section("動きと振動") {
                    Toggle("動くスタンプを自動で再生", isOn: $preferences.playsStickers)
                    Toggle("振動", isOn: $preferences.vibrates)
                }
                Section("スタンプの作成") {
                    LabeledContent("作者の名前") { TextField("自分", text: $author).textContentType(.nickname).multilineTextAlignment(.trailing).submitLabel(.done) }
                    Picker("編集画面の背景", selection: $preferences.desk) { ForEach(EditorDesk.allCases) { Text($0.name).tag($0) } }
                    Toggle("中央や端、角度に吸い付ける", isOn: $preferences.snaps)
                    Toggle("保存したらシールを貼る", isOn: $preferences.peelsAfterSaving)
                }
                Section("スタンプの読み込み") { Toggle("読み込んだらiMessageに追加", isOn: $autoPublish) }
                Section("WhatsApp") { WhatsAppMarginPicker() }
                if !AppGroup.current.isShared {
                    Section { LabeledContent("iMessageとの共有", value: "利用不可") } footer: {
                        Text("この署名ではApp Groupを利用できません。App Groupを含むプロビジョニングプロファイルで署名し直すと、iMessageと共有シートを使えるようになります。")
                    }
                }
                Section("ストレージ") {
                    NavigationLink { StorageView(usage: $usage) } label: {
                        LabeledContent("使用量", value: usage.map { $0.total.formattedBytes } ?? "計算中…")
                    }
                    NavigationLink("履歴") { HistoryView() }
                }
                Section("このアプリについて") {
                    LabeledContent("バージョン", value: Self.version)
                    NavigationLink("プライバシー") { PrivacyView() }
                    NavigationLink("ライセンス") { LicensesView() }
                }
                Section {
                    Button("設定を初期状態に戻す", role: .destructive) { confirmsReset = true }
                        .confirmationDialog("設定を初期状態に戻しますか？", isPresented: $confirmsReset, titleVisibility: .visible) {
                            Button("初期状態に戻す", role: .destructive, action: reset)
                        } message: { Text("スタンプ、作者の名前、アプリアイコンはそのまま残ります。") }
                }
            }
            .navigationTitle("設定").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了", systemImage: "checkmark") { dismiss() } } }
            .task(id: library.packs) { await refresh() }
        }
    }

    private func reset() {
        preferences.reset()
        (autoPublish, margin, customMargin) = (false, WhatsAppMargin.defaultPreset, WhatsAppMargin.defaultCustom)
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
    @State private var errorMessage: String?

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
        .alert("問題が発生しました", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func clear() async {
        do { try await library.repository.clearCache() } catch { errorMessage = error.localizedDescription }
        usage = await library.repository.storageUsage()
    }

    private func verify() async {
        isChecking = true
        defer { isChecking = false }
        do { report = try await library.repository.verifyIntegrity() } catch { (report, errorMessage) = (nil, error.localizedDescription); return }
        await library.reload()
        usage = await library.repository.storageUsage()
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
