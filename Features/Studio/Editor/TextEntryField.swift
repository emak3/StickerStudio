import SwiftUI
import UIKit

/// 複数行の入力欄。SwiftUIのTextFieldは文字しか受け取れないため、ジェン文字も入るUITextViewを使う。
struct TextEntryField: UIViewRepresentable {
    static let maxLines = 3.0
    /// 最初に入れておく内容。
    let initial: TextStyle
    /// 入力欄の中身と置き換える言葉。置き換えたらnilに戻す。
    @Binding var replacement: String?
    @Binding var isFocused: Bool
    let onChange: (String, [InlinePicture]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextView {
        let view = EntryView()
        view.supportsAdaptiveImageGlyph = true
        view.font = Self.font
        view.adjustsFontForContentSizeCategory = true
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = false
        view.accessibilityLabel = "文字を入力"
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if !initial.text.isEmpty { view.attributedText = Self.attributed(initial) }
        view.typingAttributes = Self.attributes
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.onChange = onChange
        context.coordinator.onEnd = { isFocused = false }
        if !isFocused, view.isFirstResponder { view.resignFirstResponder() }
        if let replacement {
            Task { @MainActor in // 表示の更新中に、値を書き換えない。
                guard self.replacement != nil else { return }
                self.replacement = nil
                // 変換中の文字が残らないように、確定してから入れ替える。「元に戻す」で戻せる。
                view.unmarkText()
                if let all = view.textRange(from: view.beginningOfDocument, to: view.endOfDocument) { view.replace(all, withText: replacement) }
                context.coordinator.textViewDidChange(view)
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let line = view.font?.lineHeight ?? 24, needed = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height, limit = ceil(line * Self.maxLines)
        view.isScrollEnabled = needed > limit + 1
        return CGSize(width: width, height: min(max(needed, line), limit))
    }

    // MARK: 文字と絵の変換

    private static var font: UIFont {
        let base = UIFont.preferredFont(forTextStyle: .title3)
        return UIFont(descriptor: base.fontDescriptor.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: UIFont.Weight.semibold]]), size: 0)
    }

    fileprivate static var attributes: [NSAttributedString.Key: Any] { [.font: font, .foregroundColor: UIColor.label] }

    static func attributed(_ style: TextStyle) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for letter in style.text {
            if let picture = style.picture(letter) {
                result.append(NSAttributedString(adaptiveImageGlyph: NSAdaptiveImageGlyph(imageContent: picture.data), attributes: attributes))
            } else { result.append(NSAttributedString(string: String(letter), attributes: attributes)) }
        }
        return result
    }

    static func content(of value: NSAttributedString) -> (text: String, pictures: [InlinePicture]) {
        var text = "", pictures: [InlinePicture] = []
        value.enumerateAttribute(.adaptiveImageGlyph, in: NSRange(location: 0, length: value.length)) { glyph, range, _ in
            guard let glyph = glyph as? NSAdaptiveImageGlyph else {
                // 目印と同じ文字や、絵のない添付の印は、絵と取り違えるので除く。
                text.unicodeScalars.append(contentsOf: (value.string as NSString).substring(with: range).unicodeScalars.filter { !TextStyle.isMark($0) && $0 != "\u{FFFC}" })
                return
            }
            let picture = InlinePicture(data: glyph.imageContent, name: glyph.contentDescription), index = pictures.firstIndex(of: picture) ?? pictures.count
            guard let mark = TextStyle.mark(index) else { return }
            if index == pictures.count { pictures.append(picture) }
            text += String(repeating: mark, count: range.length)
        }
        return (text, pictures)
    }

    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        var onChange: (String, [InlinePicture]) -> Void = { _, _ in }
        var onEnd: () -> Void = {}

        func textViewDidChange(_ view: UITextView) {
            let (text, pictures) = TextEntryField.content(of: view.attributedText)
            onChange(text, pictures)
            view.invalidateIntrinsicContentSize()
        }

        func textViewDidEndEditing(_ view: UITextView) { onEnd() }
    }

    /// 画面に出たら、すぐに入力を始める。
    private final class EntryView: UITextView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { becomeFirstResponder() }
        }

        // 書式を編集できない入力欄は、ジェン文字の入った書式付きの文章を貼り付けられない。絵と文字だけを取り出して入れる。
        private static let richText = "com.apple.flat-rtfd"

        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
            super.canPerformAction(action, withSender: sender) || (action == #selector(paste(_:)) && UIPasteboard.general.contains(pasteboardTypes: [Self.richText]))
        }

        override func paste(_ sender: Any?) {
            guard UIPasteboard.general.contains(pasteboardTypes: [Self.richText]), let data = UIPasteboard.general.data(forPasteboardType: Self.richText),
                  let value = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtfd], documentAttributes: nil), let range = selectedTextRange else { return super.paste(sender) }
            let (text, pictures) = TextEntryField.content(of: value)
            guard !pictures.isEmpty else { return super.paste(sender) }
            replace(range, withAttributedText: TextEntryField.attributed(TextStyle(text: text, pictures: pictures)))
            typingAttributes = TextEntryField.attributes
            delegate?.textViewDidChange?(self)
        }
    }
}
