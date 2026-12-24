import Foundation

/// 取得元の商品情報を共通の形にしたもの。
struct ProductInfo: Sendable, Hashable {
    enum ResourceKind: Sendable, Hashable {
        case still, animation, popup
        /// 名前などを差し込んで表示するタイプ。差し込み文字なしの元画像だけを取得できる。
        case customText
        /// 画像を見るまで分からない。
        case unknown
    }

    struct Item: Sendable, Hashable {
        var id: String
        var width: Int?
        var height: Int?
        /// 取得元が付けた、意味の近い絵文字。
        var emoji: String?
    }

    var source: StickerSource
    var title: String
    var author: String
    var kind: ResourceKind
    var resourceType: String
    var hasSound: Bool
    var items: [Item]
    var rawData: Data
}
