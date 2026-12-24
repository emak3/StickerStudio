import SwiftUI

/// 操作が終わったことを、画面の下に短く表示して知らせる。
private struct ActionFeedback: ViewModifier {
    let message: String
    let trigger: Int
    var alignment = Alignment.bottom
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: alignment) {
                if isVisible {
                    Label(message, systemImage: "checkmark").font(.subheadline)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .glassEffect()
                        .padding()
                        .transition(.opacity)
                        .accessibilityHidden(true) // 読み上げは下の通知で行う。
                        .allowsHitTesting(false) // 下にあるボタンを押せるようにする。
                }
            }
            .animation(.default, value: isVisible)
            .sensoryFeedback(.success, trigger: trigger)
            .task(id: trigger) {
                guard trigger > 0 else { return }
                isVisible = true
                AccessibilityNotification.Announcement(message).post()
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { isVisible = false }
            }
    }
}

extension View {
    /// `trigger` が増えるたびに `message` を表示する。
    func actionFeedback(_ message: String, trigger: Int, alignment: Alignment = .bottom) -> some View { modifier(ActionFeedback(message: message, trigger: trigger, alignment: alignment)) }
    func linkCopiedFeedback(trigger: Int) -> some View { actionFeedback("リンクをコピーしました", trigger: trigger) }
}
