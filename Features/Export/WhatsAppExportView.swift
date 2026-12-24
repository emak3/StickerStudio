import SwiftUI

struct WhatsAppExportView: View {
    @State private var model: WhatsAppExportModel
    @AppStorage(WhatsAppMargin.presetKey) private var preset = WhatsAppMargin.defaultPreset
    @AppStorage(WhatsAppMargin.customKey) private var custom = WhatsAppMargin.defaultCustom
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(environment: AppEnvironment, packs: [LocatedPack]) {
        _model = State(initialValue: WhatsAppExportModel(packs: packs, manager: environment.exportManager))
    }

    private var margin: Int { preset.pixels(custom: custom) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                ExportHeadline(platform: .whatsApp, title: model.packs.map(\.pack.title).joined(separator: "、"), status: status).padding(.horizontal, DS.Space.margin)
                if model.isPrepared {
                    let items = model.exports.flatMap { entry in entry.export.shelf(entry.directory).map { ConvertedGrid.Item(id: "\(entry.located.id)\($0.id)", url: $0.url, isAnimated: $0.isAnimated) } }
                    // 変換後のファイル名は余白を変えても同じなので、読み込み直させる。
                    if !items.isEmpty { ConvertedGrid(items: items, showsFrame: margin > 0).id(margin) }
                }
                details.padding(.horizontal, DS.Space.margin)
            }
            .padding(.vertical, DS.Space.l)
        }
        .scrollEdgeEffectHidden(true, for: .bottom) // ボタンの後ろをぼかさず、中身をそのまま見せる。
        .safeAreaInset(edge: .bottom) { addButton }
        .task(id: margin) { await model.prepare(margin: margin) }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: model.didEnterBackground()
            case .active: model.didBecomeActive()
            default: break
            }
        }
        .alert("WhatsAppに追加できませんでした", isPresented: Binding(get: { model.alertMessage != nil }, set: { if !$0 { model.alertMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.alertMessage ?? "") }
    }

    private var status: ExportHeadline.Status {
        guard model.isPrepared else { return .preparing(model.progress) }
        guard !model.items.isEmpty else { return .failed }
        return .ready(supported: model.items.reduce(0) { $0 + $1.part.stickerIDs.count }, total: model.packs.reduce(0) { $0 + $1.pack.stickers.count })
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: DS.Space.xl) {
            ForEach(model.packs) { located in
                if case .failed(let message) = model.preparations[located.id] {
                    Label(model.packs.count > 1 ? "\(located.pack.title)：\(message)" : message, systemImage: "exclamationmark.triangle").font(.subheadline)
                }
            }
            if model.isPrepared, !model.items.isEmpty { packs }
            VStack(alignment: .leading, spacing: DS.Space.s) { WhatsAppMarginPicker(isInForm: false).disabled(model.current != nil) }
            if model.isPrepared {
                if let limits = model.limits { SizeMeters(exports: model.exports.map(\.export), limits: limits, platform: .whatsApp) }
                let unsupported = model.exports.flatMap { entry in entry.export.unsupported.map { (located: entry.located, sticker: $0) } }
                if !unsupported.isEmpty { UnsupportedList(items: unsupported) }
            }
        }
    }

    private var packs: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text(model.items.count > 1 ? "\(model.items.count)つのパックに分けて追加" : "追加するパック").headline(.section)
            ForEach(model.items) { item in
                row(item)
                if item != model.items.last { Divider() }
            }
            if !footer.isEmpty { Text(footer).font(.footnote).foregroundStyle(.secondary) }
        }
    }

    private var footer: String {
        var lines: [String] = []
        if model.items.count > 1 { lines.append("WhatsAppでこの順に並ぶよう、下から順に追加します。") }
        if model.items.contains(where: { model.records[$0.id] == .unconfirmed }) {
            lines.append("WhatsAppは結果を返さないため、追加できたかは確認できません。")
        }
        if model.hasOlderVersion {
            lines.append("編集する前や余白を変える前に渡したパックは、WhatsAppに残ります。不要な場合はWhatsAppで削除してください。")
        }
        return lines.joined(separator: "\n")
    }

    private func row(_ item: WhatsAppExportModel.Item) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.part.title).font(.headline)
                Text("\(item.part.isAnimated ? "アニメーション" : "静止画")\(item.part.stickerIDs.count)個")
                    .font(.footnote).foregroundStyle(.secondary)
                if let message = model.failures[item.id] {
                    Label(message, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.red)
                } else if model.current == item {
                    Text("WhatsAppで追加してください").font(.footnote).foregroundStyle(.secondary)
                } else if let state = model.records[item.id] {
                    Label(state == .added ? "追加済み" : "確認できません",
                          systemImage: state == .added ? "checkmark.circle" : "questionmark.circle")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Menu {
                Button("WhatsAppに追加", systemImage: "plus.circle") { Task { await model.send(item) } }
                if let state = model.records[item.id] {
                    Button(state == .added ? "追加済みの印を外す" : "追加済みにする", systemImage: "checkmark.circle") {
                        model.setAdded(item, state != .added)
                    }
                }
            } label: {
                Label("操作", systemImage: "ellipsis").labelStyle(.iconOnly).frame(width: 44, height: 44).contentShape(.rect)
            }
            .disabled(model.current != nil)
        }
    }

    @ViewBuilder private var addButton: some View {
        if model.isPrepared, !model.items.isEmpty {
            let isFinished = model.current == nil && model.next == nil
            Button {
                if let next = model.next { Task { await model.send(next) } } else if isFinished { dismiss() }
            } label: {
                Text(isFinished ? "完了" : title).font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent).tint(ExportPlatform.whatsApp.fill).controlSize(.large)
            .disabled(model.next == nil && !isFinished)
            .padding(.horizontal, DS.Space.margin).padding(.vertical, DS.Space.s)
        }
    }

    private var title: String {
        guard model.items.count > 1, let item = model.next ?? model.current else { return "WhatsAppに追加" }
        return "WhatsAppに追加（\(model.position(of: item))/\(model.items.count)）"
    }
}
