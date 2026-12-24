import SwiftUI

/// 送ったときの大きさで、明るいトークと暗いトークに並べて見せる。
struct ChatPreview: View {
    let model: StickerEditorModel
    /// iMessageのスタンプの、決められた3つの大きさ（ポイント）。
    enum Size: Double, CaseIterable, Identifiable {
        case small = 100, regular = 136, large = 206
        var id: Self { self }
        var displayName: String { switch self { case .small: "小"; case .regular: "中"; case .large: "大" } }
    }

    @State private var size = Size.regular
    @State private var frames: [(image: CGImage, delay: Double)] = []
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                talk(.light)
                talk(.dark)
            }
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("トークでの見え方").navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top, spacing: 0) {
                Picker("大きさ", selection: $size) { ForEach(Size.allCases) { Text($0.displayName).tag($0) } }.pickerStyle(.segmented)
                    .padding(.horizontal, DS.Space.margin).padding(.vertical, DS.Space.s)
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了", systemImage: "checkmark") { dismiss() } } }
        }
        .task { frames = await model.chatFrames() }
    }

    private func talk(_ scheme: ColorScheme) -> some View {
        VStack(spacing: DS.Space.m) {
            Text("今日、会える？").font(.body).foregroundStyle(.primary).padding(.horizontal, 14).padding(.vertical, 9)
                .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 18)).frame(maxWidth: .infinity, alignment: .leading)
            sticker.frame(width: size.rawValue, height: size.rawValue).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(DS.Space.margin).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(scheme == .dark ? Color.black : .white).environment(\.colorScheme, scheme)
        .accessibilityElement(children: .ignore).accessibilityLabel(scheme == .dark ? "暗い背景のトーク" : "明るい背景のトーク")
    }

    @ViewBuilder private var sticker: some View {
        let total = frames.reduce(0) { $0 + $1.delay }
        if frames.count > 1, !reduceMotion {
            TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                Image(decorative: image(at: context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: max(0.01, total))), scale: 1).resizable().scaledToFit()
            }
        } else if let first = frames.first { Image(decorative: first.image, scale: 1).resizable().scaledToFit() } else { ProgressView() }
    }

    private func image(at time: Double) -> CGImage {
        var left = time
        for frame in frames { if left < frame.delay { return frame.image }; left -= frame.delay }
        return frames[0].image
    }
}
