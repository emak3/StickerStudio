import SwiftUI

/// iMessageへの書き出し。
struct ExportView: View {
    private let platform = ExportPlatform.iMessage
    @State private var model: ExportViewModel
    @Environment(LibraryStore.self) private var library

    init(environment: AppEnvironment, located: LocatedPack) {
        _model = State(initialValue: ExportViewModel(located: located, manager: environment.exportManager, options: ExportOptions()))
    }

    private var isPublished: Bool { library.publishedIDs.contains(model.located.id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                ExportHeadline(platform: platform, title: model.located.pack.title, status: status).padding(.horizontal, DS.Space.margin)
                content
            }
            .padding(.vertical, DS.Space.l)
        }
        .scrollEdgeEffectHidden(true, for: .bottom) // ボタンの後ろをぼかさず、中身をそのまま見せる。
        .safeAreaInset(edge: .bottom) { action }
        .task { await model.prepare(platform) }
        .sensoryFeedback(.success, trigger: isPublished) { _, new in new }
        .alert("書き出せませんでした", isPresented: Binding(get: { model.alertMessage != nil }, set: { if !$0 { model.alertMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.alertMessage ?? "") }
    }

    private var status: ExportHeadline.Status {
        switch model.states[platform] {
        case nil: .preparing(0)
        case .preparing(let value): .preparing(value)
        case .ready(let export): .ready(supported: export.supportedCount, total: export.stickers.count)
        case .failed: .failed
        }
    }

    @ViewBuilder private var content: some View {
        switch model.states[platform] {
        case .failed(let message):
            VStack(alignment: .leading, spacing: DS.Space.m) {
                Label(message, systemImage: "exclamationmark.triangle")
                if model.quickCheck(platform).isSupported { Button("もう一度試す") { Task { await model.retry(platform) } }.buttonStyle(.bordered) }
            }
            .padding(.horizontal, DS.Space.margin)
        case .ready(let export):
            if let directory = model.directory { ConvertedGrid(items: export.shelf(directory)) }
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                if isPublished {
                    Text("メッセージの「＋」から「Sticker Studio」を選ぶと使えます。").font(.subheadline)
                }
                if let limits = model.capabilities(platform) { SizeMeters(exports: [export], limits: limits, platform: platform) }
                if !export.unsupported.isEmpty { UnsupportedList(items: export.unsupported.map { (model.located, $0) }) }
            }
            .padding(.horizontal, DS.Space.margin)
        default: EmptyView()
        }
    }

    @ViewBuilder private var action: some View {
        if case .ready(let export) = model.states[platform] {
            Group {
                if isPublished {
                    HStack(spacing: DS.Space.m) {
                        Label("追加済み", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(platform.color)
                            .padding(.horizontal, DS.Space.l).frame(minHeight: DS.Size.button).glassEffect(.regular, in: .capsule) // 後ろの中身と重なっても読めるようにする。
                        Spacer()
                        Button("iMessageから外す", role: .destructive) { Task { await model.removeFromiMessage(); library.refreshPublished() } }.buttonStyle(.glass)
                    }
                } else {
                    Button { Task { await model.addToiMessage(); library.refreshPublished() } } label: { Text("iMessageに追加").font(.headline).frame(maxWidth: .infinity) }
                        .buttonStyle(.glassProminent).tint(platform.fill)
                        .disabled(export.supportedCount == 0)
                }
            }
            .controlSize(.large).disabled(model.isWorking)
            .padding(.horizontal, DS.Space.margin).padding(.vertical, DS.Space.s)
        }
    }
}
