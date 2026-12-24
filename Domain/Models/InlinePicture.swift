import Foundation

/// 文章の中に、絵文字のように入れた絵。キーボードのジェン文字、ミー文字、写真のステッカーが入る。
struct InlinePicture: Codable, Hashable, Sendable {
    /// システムから受け取った画像そのもの。大きさの違う同じ絵がまとめて入っている。
    var data: Data
    /// 絵の説明。
    var name: String
}

/// `text` の中では、絵を1つの目印の文字で表す。目印は `pictures` の番号に対応するので、文章を1文字ずつに分けても、どの絵か分かる。
extension TextStyle {
    /// Unicodeの私用領域のうち、目印に使う範囲。Appleロゴ（U+F8FF）は含まない。
    private static let marks: ClosedRange<UInt32> = 0xE000...0xEFFF

    static func isMark(_ scalar: Unicode.Scalar) -> Bool { marks.contains(scalar.value) }

    static func mark(_ index: Int) -> Character? {
        guard index < marks.count, let scalar = Unicode.Scalar(marks.lowerBound + UInt32(index)) else { return nil }
        return Character(scalar)
    }

    func picture(_ letter: Character) -> InlinePicture? {
        guard let scalar = letter.unicodeScalars.first, Self.isMark(scalar) else { return nil }
        let index = Int(scalar.value - Self.marks.lowerBound)
        return pictures.indices.contains(index) ? pictures[index] : nil
    }

    /// 絵を説明に置き換えた、読める文章。
    var plainText: String {
        guard !pictures.isEmpty else { return text }
        return text.map { letter in picture(letter).map { $0.name.isEmpty ? "ジェン文字" : $0.name } ?? String(letter) }.joined()
    }
}
