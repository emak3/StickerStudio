import SwiftUI

struct ImportView: View {
    let environment: AppEnvironment
    @State private var model: ImportViewModel
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @AppStorage("autoPublishToiMessage") private var autoPublish = false
    @FocusState private var isFocused: Bool
    private let startsImmediately: Bool
    private let onImport: (UUID) -> Void

    init(environment: AppEnvironment, initialText: String?, onImport: @escaping (UUID) -> Void) {
        self.onImport = onImport
        self.environment = environment
        startsImmediately = initialText != nil
        _model = State(initialValue: ImportViewModel(useCase: environment.importUseCase, text: initialText))
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("スタンプを読み込む")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("キャンセル", systemImage: "xmark", role: .cancel) { model.cancel(); dismiss() }
                    }
                }
        }
        .interactiveDismissDisabled(model.isBusy || model.staged != nil)
        .task {
            if startsImmediately { model.load() } else { isFocused = true }
        }
    }

    @ViewBuilder private var content: some View {
        if let staged = model.staged {
            PreviewView(located: staged, saved: model.saved, selection: $model.selection,
                        isSaving: model.isBusy, errorMessage: model.errorMessage, onAdd: save) {
                guard let existing = library.existing(for: staged.pack.source) else { return }
                model.cancel()
                dismiss()
                onImport(existing.id)
            }
        } else {
            form
        }
    }

    private var form: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    TextField("リンクを貼り付け", text: $model.text, axis: .vertical)
                        .lineLimit(1...2)
                        .keyboardType(.URL).textContentType(.URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($isFocused).submitLabel(.go)
                        .disabled(model.isBusy)
                        .accessibilityLabel("スタンプのリンク")
                        .onChange(of: model.text) { _, value in
                            // 縦に伸びるTextFieldではReturnが改行になるため、確定操作として扱う。
                            guard value.contains("\n") else { return }
                            model.text = value.replacing("\n", with: " ").trimmingCharacters(in: .whitespaces)
                            submit()
                        }
                    PasteButton(payloadType: String.self) { strings in
                        guard let value = strings.first else { return }
                        Task { @MainActor in model.text = value; submit() }
                    }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.capsule)
                    .disabled(model.isBusy)
                }
            } footer: {
                if let problem = model.inputProblem {
                    Label(problem, systemImage: "exclamationmark.circle").foregroundStyle(.red)
                } else {
                    Text("LINEとSignalのスタンプのリンクを使えます。")
                }
            }

            if let message = model.errorMessage {
                Section { Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            }

            switch model.phase {
            case .fetchingInfo:
                Section { HStack(spacing: 12) { ProgressView(); Text("パックを確認しています…") } }
            case .downloading(let info, let progress):
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(info.title).font(.headline)
                        Text(info.author).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let progress {
                        ProgressView(value: progress) { Text("読み込み中") } currentValueLabel: { Text(progress, format: .percent.precision(.fractionLength(0))) }
                    } else {
                        HStack(spacing: 12) { ProgressView(); Text("読み込み中…") }
                    }
                    Button("読み込みを中止", role: .destructive) { model.cancel() }
                }
            default:
                Section {
                    Button("パックを確認") { submit() }.disabled(!model.canLoad)
                }
            }
        }
    }

    private func submit() {
        isFocused = false
        model.load()
    }

    private func save() {
        Task {
            guard let pack = await model.commit() else { return }
            await library.reload()
            do {
                // 追加済みのパックにスタンプが増えたときは、iMessageの中身も新しくする。
                if autoPublish { _ = try await environment.exportManager.exportToiMessage(pack) } else { try await environment.exportManager.refreshiMessage(pack) }
            } catch { library.errorMessage = error.localizedDescription }
            library.refreshPublished()
            dismiss()
            onImport(pack.id)
        }
    }
}
