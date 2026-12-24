import SwiftUI

/// 書き出し画面を開くときの対象。複数のパックは、ライブラリでの並び順で渡す。
struct ExportRequest: Identifiable {
    let id = UUID()
    let packs: [LocatedPack]
    let platform: ExportPlatform
}

/// 1つの画面で、書き出し先の切り替え、変換結果の確認、追加までを行う。
struct ExportSheet: View {
    let environment: AppEnvironment
    let request: ExportRequest
    @State private var platform: ExportPlatform
    @Environment(\.dismiss) private var dismiss

    init(environment: AppEnvironment, request: ExportRequest) {
        self.environment = environment
        self.request = request
        _platform = State(initialValue: request.platform)
    }

    var body: some View {
        NavigationStack {
            Group {
                switch platform {
                case .iMessage: if let located = request.packs.first { ExportView(environment: environment, located: located) }
                case .whatsApp: WhatsAppExportView(environment: environment, packs: request.packs)
                }
            }
            .background(DS.Palette.background)
            .navigationTitle("書き出し").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("閉じる", systemImage: "xmark") { dismiss() } }
                if request.packs.count == 1 {
                    ToolbarItem(placement: .principal) {
                        Picker("書き出し先", selection: $platform) { ForEach(ExportPlatform.allCases) { Text($0.displayName).tag($0) } }
                            .pickerStyle(.segmented).frame(width: 230)
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: platform)
    }
}

/// 書き出せる数を、最初に目に入る大きさで示す。
struct ExportHeadline: View {
    enum Status: Equatable { case preparing(Double), ready(supported: Int, total: Int), failed }

    let platform: ExportPlatform
    let title: String
    let status: Status
    @ScaledMetric(relativeTo: .largeTitle) private var size = 84

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            HStack(spacing: DS.Space.s) {
                PlatformIcon(platform: platform, size: 36)
                Text(platform.displayName).font(.headline)
            }
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                Text(number).font(.system(size: min(size, 120), weight: .black)).monospacedDigit().contentTransition(.numericText())
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text(unit).font(.title3.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
            }
            Text(title).font(.headline).lineLimit(2)
            if case .preparing(let value) = status { ProgressView(value: value).tint(platform.color).padding(.top, DS.Space.s) }
        }
        .animation(DS.Motion.quick, value: status)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(platform.displayName)、\(title)、\(spoken)")
        .accessibilityAddTraits(.isHeader)
    }

    private var number: String {
        switch status { case .preparing(let value): "\(Int(value * 100))"; case .ready(let count, _): "\(count)"; case .failed: "0" }
    }
    private var unit: String {
        switch status { case .preparing: "% 変換中"; case .ready(_, let total): "/ \(total)個を書き出せます"; case .failed: "書き出せません" }
    }
    private var spoken: String {
        switch status { case .preparing(let value): "変換中、\(Int(value * 100))パーセント"; case .ready(let count, let total): "\(total)個のうち\(count)個を書き出せます"; case .failed: "書き出せません" }
    }
}

/// 変換後の画像を、すべて縦に並べる。
struct ConvertedGrid: View {
    struct Item: Identifiable { let id: String; let url: URL; let isAnimated: Bool }
    let items: [Item]
    var showsFrame = false

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: DS.Grid.gap)], spacing: DS.Grid.gap) {
            ForEach(items) { item in
                Color.clear.aspectRatio(1, contentMode: .fit).overlay { ConvertedStickerView(url: item.url, isAnimated: item.isAnimated) }
                    .border(showsFrame ? AnyShapeStyle(.separator) : AnyShapeStyle(.clear))
            }
        }
        .padding(.horizontal, DS.Space.margin)
        .accessibilityElement().accessibilityLabel("変換後のスタンプのプレビュー")
    }
}

/// いちばん大きいスタンプが、書き出し先の上限に対してどれだけかを示す。
struct SizeMeter: View {
    let title: String
    let largest: Int
    let limit: Int
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                Text("最大 \(text(largest)) / \(text(limit))").font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            }
            ProgressView(value: min(1, Double(largest) / Double(limit))).tint(color)
        }
        .accessibilityElement(children: .combine)
    }

    private func text(_ bytes: Int) -> String { limit % 1_024 == 0 ? "\(Int((Double(bytes) / 1_024).rounded(.up)))KB" : "\(Int((Double(bytes) / 1_000).rounded(.up)))KB" }
}

struct SizeMeters: View {
    let exports: [PreparedExport]
    let limits: ExporterCapabilities
    let platform: ExportPlatform

    var body: some View {
        let stickers = exports.flatMap(\.stickers).filter(\.isSupported)
        VStack(alignment: .leading, spacing: DS.Space.l) {
            if let largest = stickers.filter({ !$0.isAnimated }).map(\.size).max() {
                SizeMeter(title: "静止画", largest: largest, limit: limits.maxStaticBytes, color: platform.color)
            }
            if let largest = stickers.filter(\.isAnimated).map(\.size).max() {
                SizeMeter(title: "アニメーション", largest: largest, limit: limits.maxAnimatedBytes, color: platform.color)
            }
            let reduced = stickers.count { $0.note != nil }
            if reduced > 0 { Text("\(reduced)個は、上限に収めるためコマ数を減らしました。").font(.footnote).foregroundStyle(.secondary) }
        }
    }
}

/// 書き出せなかったスタンプと、その理由。
struct UnsupportedList: View {
    let items: [(located: LocatedPack, sticker: PreparedSticker)]

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text("書き出せないスタンプ").headline(.section)
            ForEach(items, id: \.sticker.id) { entry in
                HStack(spacing: DS.Space.m) {
                    if let sticker = entry.located.pack.stickers.first(where: { $0.id == entry.sticker.stickerID }) {
                        StickerThumbnail(url: entry.located.thumbnailURL(sticker)).frame(width: 64, height: 64)
                    }
                    Text(entry.sticker.note ?? "変換できませんでした。").font(.subheadline)
                }
            }
        }
    }
}

/// 変換後の画像をそのまま表示する。ファイルが上書きされるため、キャッシュは使わない。
struct ConvertedStickerView: View {
    let url: URL
    let isAnimated: Bool
    @Environment(\.accessibilityPlayAnimatedImages) private var playsAnimatedImages

    var body: some View {
        if isAnimated && playsAnimatedImages {
            AnimatedStickerView(url: url)
        } else if let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image).resizable().scaledToFit()
        }
    }
}

extension PreparedExport {
    func shelf(_ directory: URL) -> [ConvertedGrid.Item] {
        stickers.compactMap { sticker in sticker.file.map { ConvertedGrid.Item(id: sticker.stickerID, url: directory.appending(path: $0), isAnimated: sticker.isAnimated) } }
    }
}
