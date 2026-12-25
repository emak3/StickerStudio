import SwiftUI

/// ライブラリに入れる前の確認画面。読み込むスタンプを選ぶ。
struct PreviewView: View {
    let located: LocatedPack
    /// すでにライブラリにあるスタンプ。もう一度は加えない。
    let saved: Set<String>
    @Binding var selection: Set<String>
    let isSaving: Bool
    let errorMessage: String?
    let onAdd: () -> Void
    let onOpenSaved: () -> Void

    private var choices: Set<String> { Set(located.pack.stickers.map(\.id)).subtracting(saved) }
    private var selectsAll: Bool { selection == choices }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                heading
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.red).padding(.horizontal, DS.Space.margin)
                }
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    if !choices.isEmpty {
                        PageHeading(title: "読み込むスタンプを選択") {
                            Button(selectsAll ? "選択を解除" : "すべて選択") { selection = selectsAll ? [] : choices }.font(.subheadline)
                                .frame(minHeight: DS.Size.touch).contentShape(.rect)
                        }
                        .padding(.horizontal, DS.Space.margin)
                    }
                    grid
                }
            }
            .padding(.bottom, DS.Space.l)
        }
        .scrollEdgeEffectHidden(true, for: .bottom) // ボタンの後ろをぼかさず、中身をそのまま見せる。
        .feedback(.selection, trigger: selection)
        .disabled(isSaving)
        .safeAreaInset(edge: .bottom) {
            Button(action: choices.isEmpty ? onOpenSaved : onAdd) {
                Text(choices.isEmpty ? "ライブラリで開く" : "\(selection.count)個をライブラリに追加").monospacedDigit()
                    .opacity(isSaving ? 0 : 1).overlay { if isSaving { ProgressView() } }
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent).controlSize(.large)
            .disabled(isSaving || (selection.isEmpty && !choices.isEmpty))
            .padding(.horizontal, DS.Space.margin).padding(.vertical, DS.Space.s)
        }
    }

    /// これから棚に並ぶ手帳と、その中身。
    private var heading: some View {
        let pack = located.pack
        return VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack(alignment: .center, spacing: DS.Space.l) {
                ClosedBook(located: located).frame(width: 118)
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text(pack.title).headline(.section).fixedSize(horizontal: false, vertical: true)
                    Text(pack.author).font(.body.weight(.medium))
                    Text(located.metaDescription).font(.footnote).foregroundStyle(DS.Palette.captionOnTone).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
            if let summary = pack.summary { Text(summary).font(.subheadline) }
            details
        }
        .padding(.horizontal, DS.Space.margin).padding(.top, DS.Space.l)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            if let service = located.pack.source.platform.serviceName { LabeledContent("取得元") { Text(service).foregroundStyle(DS.Palette.captionOnTone) } }
            LabeledContent("種類") { Text(kind).foregroundStyle(DS.Palette.captionOnTone) }
            if let count = located.pack.originalMetadata["skippedCount"] {
                Label("一部のスタンプを読み込めませんでした（\(count)個）", systemImage: "exclamationmark.triangle").padding(.top, DS.Space.xs)
            }
            if !saved.isEmpty {
                Label(choices.isEmpty ? "すべてライブラリにあります" : "\(located.pack.stickers.count - choices.count)個はライブラリにあります", systemImage: "checkmark.circle").padding(.top, DS.Space.xs)
            }
        }
        .font(.subheadline)
    }

    private var kind: String {
        let animated = located.pack.animatedCount
        return animated == 0 ? "静止画" : animated == located.pack.stickers.count ? "アニメーション" : "静止画\(located.pack.staticCount)個、アニメーション\(animated)個"
    }

    private var grid: some View {
        LazyVGrid(columns: StickerColumns.grid, spacing: DS.Grid.wideGap) {
            ForEach(located.pack.stickers) { sticker in
                let isSaved = saved.contains(sticker.id), isSelected = selection.contains(sticker.id)
                Button { selection.formSymmetricDifference([sticker.id]) } label: {
                    StickerImage(sticker: sticker, location: located).aspectRatio(1, contentMode: .fit)
                        .opacity(isSaved ? 0.4 : 1)
                        .overlay(alignment: .topTrailing) { if !isSaved { SelectionMark(isSelected: isSelected) } }
                        .contentShape(.rect)
                }
                .buttonStyle(TileButtonStyle())
                .disabled(isSaved)
                .accessibilityLabel(located.spokenName(sticker) + (isSaved ? "、ライブラリにあります" : ""))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, DS.Space.margin)
    }
}
