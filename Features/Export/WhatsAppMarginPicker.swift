import SwiftUI

/// 余白の設定。設定画面と書き出し画面で同じ値を使う。
struct WhatsAppMarginPicker: View {
    @AppStorage(WhatsAppMargin.presetKey) private var preset = WhatsAppMargin.defaultPreset
    @AppStorage(WhatsAppMargin.customKey) private var custom = WhatsAppMargin.defaultCustom
    /// 動かしている間は保存しない。1目盛りごとに変換が走るのを防ぐ。
    @State private var draft: Double?
    /// Formの外では、Pickerの題名が表示されないので自分で付ける。
    var isInForm = true

    var body: some View {
        if isInForm { picker } else { LabeledContent("余白") { picker.labelsHidden() } }
        if preset == .custom {
            let value = draft ?? Double(custom)
            LabeledContent("余白の量", value: "\(Int(value))ピクセル")
            Slider(value: Binding(get: { value }, set: { draft = $0 }),
                   in: Double(WhatsAppMargin.customRange.lowerBound)...Double(WhatsAppMargin.customRange.upperBound), step: 4) {
                Text("余白の量")
            } onEditingChanged: { isEditing in
                if !isEditing, let draft { custom = Int(draft); self.draft = nil }
            }
            .accessibilityValue("\(Int(value))ピクセル")
        }
    }

    private var picker: some View {
        Picker("余白", selection: $preset) { ForEach(WhatsAppMargin.allCases) { Text($0.displayName).tag($0) } }
    }
}
