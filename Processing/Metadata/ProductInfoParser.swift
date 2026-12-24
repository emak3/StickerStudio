import Foundation

enum ProductInfoError: LocalizedError, Equatable {
    case malformed, mismatchedID, noStickers

    var errorDescription: String? {
        switch self {
        case .malformed: "商品情報を読み取れませんでした。LINE側の形式が変わった可能性があります。"
        case .mismatchedID: "要求したものと異なる商品情報が返されました。"
        case .noStickers: "このパックにはスタンプが含まれていません。"
        }
    }
}

/// `productInfo.meta` を読む。
///
/// 実際の応答はJSONで、`packageId`・`title`・`author`・`stickers` は確認した全商品にあった。
/// `hasAnimation`・`hasSound`・`stickerResourceType` は古い商品にはないため、任意項目として扱う。
struct ProductInfoParser: Sendable {
    private struct DTO: Decodable {
        struct Item: Decodable { var id: Int64; var width: Int?; var height: Int? }
        var packageId: Int64
        var title: [String: String]
        var author: [String: String]?
        var stickers: [Item]
        var hasAnimation: Bool?
        var hasSound: Bool?
        var stickerResourceType: String?
    }

    var preferredLanguages = Locale.preferredLanguages

    func parse(_ data: Data, expectedID: String) throws -> ProductInfo {
        guard let dto = try? JSONDecoder().decode(DTO.self, from: data) else { throw ProductInfoError.malformed }
        guard String(dto.packageId) == expectedID else { throw ProductInfoError.mismatchedID }
        guard !dto.stickers.isEmpty else { throw ProductInfoError.noStickers }

        let type = dto.stickerResourceType ?? (dto.hasAnimation == true ? "ANIMATION" : "STATIC")
        let kind: ProductInfo.ResourceKind =
            if type.contains("POPUP") { .popup }
            else if type.contains("ANIMATION") || dto.hasAnimation == true { .animation }
            else if type.contains("TEXT") { .customText }
            else { .still }

        var seen = Set<Int64>()
        return ProductInfo(
            source: .init(platform: .lineImported, productID: expectedID),
            title: localized(dto.title) ?? "スタンプ \(expectedID)",
            author: localized(dto.author ?? [:]) ?? "不明な作者",
            kind: kind, resourceType: type, hasSound: dto.hasSound ?? type.contains("SOUND"),
            items: dto.stickers.filter { seen.insert($0.id).inserted }
                .map { .init(id: String($0.id), width: $0.width, height: $0.height) },
            rawData: data)
    }

    func localized(_ values: [String: String]) -> String? {
        let values = values.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.value.isEmpty }
        for language in preferredLanguages {
            var candidates = [language]
            let parts = language.split(separator: "-").map(String.init)
            if parts.count > 2 { candidates.append(parts.prefix(2).joined(separator: "-")) }
            if let code = parts.first {
                candidates.append(code)
                if code == "ja" { candidates.append("jp") } // 一部の商品は "jp" をキーにしている。
                if code == "id" { candidates.append("in") }
            }
            if let match = candidates.lazy.compactMap({ values[$0] }).first { return match }
        }
        return values["en"] ?? values["ja"] ?? values.sorted { $0.key < $1.key }.first?.value
    }
}
