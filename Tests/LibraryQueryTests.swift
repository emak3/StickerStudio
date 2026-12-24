import Foundation
import Testing
@testable import UniversalStickerManager

@Suite struct LibraryQueryTests {
    private func sticker(_ id: String, name: String? = nil, animated: Bool = false) -> Sticker {
        Sticker(id: id, originalFile: "\(id).png", stillFile: nil, soundFile: nil, thumbnailFile: "\(id).png", originalFormat: .png, isAnimated: animated,
                width: 320, height: 270, fileSize: 1, frameCount: animated ? 2 : 1, duration: 0, metadata: name.map { ["name": $0] } ?? [:])
    }

    private func pack(_ title: String, author: String, _ platform: StickerSource.Platform, age: Double, size: Int, _ stickers: [Sticker]) -> LocatedPack {
        LocatedPack(pack: StickerPack(id: UUID(), title: title, author: author, publisher: nil, thumbnailFile: "a.png", stickers: stickers,
                                      source: StickerSource(platform: platform, productID: "1"), importedAt: Date(timeIntervalSince1970: age),
                                      originalMetadataFile: "", originalMetadata: [:], totalSize: size, exportCapabilities: []),
                    directory: URL(filePath: "/tmp/\(title)"))
    }

    private var packs: [LocatedPack] {
        [pack("くまの毎日", author: "作者", .lineImported, age: 1, size: 30, [sticker("a", animated: true), sticker("b")]),
         pack("あいさつ", author: "自分", .userCreated, age: 2, size: 10, [sticker("c", name: "おはよう"), sticker("d")])]
    }

    @Test func findsPacksByTitleAuthorAndStickerName() {
        let titles = { (text: String) in LibraryQuery(text: text).packs(packs).map(\.pack.title) }
        #expect(titles("くま") == ["くまの毎日"])
        #expect(titles("自分") == ["あいさつ"])
        #expect(titles(" おはよう ") == ["あいさつ"])
        #expect(titles("ない").isEmpty)
        #expect(titles("  ").count == 2)
    }

    @Test func narrowsStickersToTheOnesThatMatch() {
        let found = { (query: LibraryQuery) in query.stickers(packs).flatMap { $0.stickers.map(\.id) } }
        #expect(found(LibraryQuery(text: "おはよう")) == ["c"]) // 名前の合うスタンプだけ。
        #expect(found(LibraryQuery(text: "あいさつ")) == ["c", "d"]) // パックの名前に合えば中身をすべて。
        #expect(found(LibraryQuery(filter: .animated)) == ["a"])
        #expect(found(LibraryQuery(filter: .still)) == ["b", "c", "d"]) // 混ざったパックの静止画も出す。
        #expect(found(LibraryQuery(filter: .original)) == ["c", "d"])
    }

    @Test func filtersAndSortsPacks() {
        let all = packs
        let titles = { (query: LibraryQuery) in query.packs(all).map(\.pack.title) }
        #expect(titles(LibraryQuery(filter: .line)) == ["くまの毎日"])
        #expect(titles(LibraryQuery(filter: .signal)).isEmpty)
        #expect(titles(LibraryQuery(filter: .still)) == ["あいさつ"])
        #expect(titles(LibraryQuery(filter: .iMessage, published: [all[1].id])) == ["あいさつ"])
        #expect(titles(LibraryQuery(filter: .unexported, unexported: [all[0].id])) == ["くまの毎日"])
        #expect(titles(LibraryQuery(sort: .date)) == ["あいさつ", "くまの毎日"])
        #expect(titles(LibraryQuery(sort: .size)) == ["くまの毎日", "あいさつ"])
        #expect(titles(LibraryQuery(sort: .title)) == ["あいさつ", "くまの毎日"])
    }
}
