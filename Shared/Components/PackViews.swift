import SwiftUI

extension LocatedPack {
    /// 動かない状態で大きく見せるための画像。
    func stillURL(_ sticker: Sticker) -> URL { directory.appending(path: sticker.stillFile ?? sticker.originalFile) }

    /// 表紙にする画像。アイコンは小さいので、同じ絵のスタンプがあればその元画像を使う。
    var coverURL: URL {
        if pack.originalMetadata["customIcon"] != nil { return thumbnailURL }
        if let cover = pack.originalMetadata["coverFile"] { return directory.appending(path: cover) }
        let sticker = pack.stickers.first { $0.thumbnailFile == pack.thumbnailFile } ?? pack.stickers.first
        return sticker.map(stillURL) ?? thumbnailURL
    }

    var metaDescription: String {
        "\(pack.stickers.count)個"
    }

    /// 読み上げる名前。名前がなければ、パックの中の順番で区別する。
    func spokenName(_ sticker: Sticker) -> String {
        let number = pack.stickers.firstIndex { $0.id == sticker.id }.map { "スタンプ\($0 + 1)" }
        return [sticker.metadata["name"] ?? number, sticker.metadata["emoji"], sticker.isAnimated ? "アニメーション" : nil].compactMap(\.self).joined(separator: "、")
    }
}

/// シール帳の表紙。代表のスタンプを貼り、名前をラベルに書く。
struct PackCover: View {
    let located: LocatedPack
    var labelStyle = Font.TextStyle.footnote

    var body: some View {
        let more = others
        CoverBoard(tone: .pack(located.thumbnailURL))
            .overlay {
                GeometryReader { proxy in
                    let size = proxy.size, side = min(size.width, size.height)
                    ZStack {
                        if !located.pack.stickers.isEmpty {
                            sticker(located.coverURL, 480, side * 0.6).rotationEffect(.degrees(-3)).position(x: size.width * 0.53, y: size.height * 0.47)
                            if let first = more.first { sticker(located.stillURL(first), 200, side * 0.25).rotationEffect(.degrees(9)).position(x: size.width * 0.82, y: size.height * 0.14) }
                            if more.count > 1 { sticker(located.stillURL(more[1]), 200, side * 0.25).rotationEffect(.degrees(-9)).position(x: size.width * 0.27, y: size.height * 0.13) }
                        }
                        CoverLabel(title: located.pack.title, style: labelStyle).dynamicTypeSize(...DynamicTypeSize.accessibility1)
                            .frame(width: size.width * 0.78).position(x: size.width * 0.54, y: size.height * 0.85)
                    }
                }
            }
            .accessibilityHidden(true)
    }

    private func sticker(_ url: URL, _ pixels: Int, _ side: CGFloat) -> some View {
        StickerThumbnail(url: url, maxPixel: pixels, isDieCut: true).frame(width: side, height: side).shadow(color: .black.opacity(0.28), radius: 1.5, y: 1)
    }

    /// 表紙のほかに貼る、小さいスタンプ。
    private var others: [Sticker] {
        let cover = located.coverURL
        return Array(located.pack.stickers.lazy.filter { located.stillURL($0) != cover }.prefix(2))
    }
}

/// 閉じたシール帳。表紙の下に、中の紙と裏表紙の端が見える。
struct ClosedBook: View {
    let located: LocatedPack

    var body: some View {
        PackCover(located: located)
            .background { LeafShape(radius: 12).fill(Paper.leaf).shadow(color: .black.opacity(0.25), radius: 0.5).padding(.leading, 6).offset(x: 2, y: 2) }
            .background { CoverBoard(tone: .pack(located.thumbnailURL)).brightness(-0.08).offset(x: 4, y: 4).shadow(DS.Shadow.book) }
            .overlay(alignment: .leading) {
                VStack { ForEach(0..<5, id: \.self) { _ in BinderRing(length: 13, thickness: 4).frame(maxHeight: .infinity) } }.padding(.vertical, DS.Space.m).offset(x: -4)
            }
            .padding(.trailing, 4).padding(.bottom, 4)
            .aspectRatio(0.8, contentMode: .fit)
    }
}

/// シール帳と、中の数。一覧で使う。名前は表紙に書いてある。
struct PackTile: View {
    let located: LocatedPack
    var isPublished = false
    var isSentToWhatsApp = false
    var isSelected: Bool?
    /// 手帳の下に付く、数の高さ。
    static let caption: CGFloat = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ClosedBook(located: located)
                .overlay(alignment: .topTrailing) { if let isSelected { SelectionMark(isSelected: isSelected).padding(DS.Space.m) } }
            HStack(spacing: DS.Space.xs) {
                Text(located.metaDescription).font(.footnote).foregroundStyle(.secondary).monospacedDigit().padding(.trailing, DS.Space.xs)
                if isPublished { PlatformIcon(platform: .iMessage, size: 16) }
                if isSentToWhatsApp { PlatformIcon(platform: .whatsApp, size: 16) }
            }
            .frame(height: Self.caption).dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(description)
        .accessibilityAddTraits(isSelected == true ? .isSelected : [])
    }

    private var description: String {
        let parts: [String?] = [located.pack.title, located.pack.author, located.metaDescription, isPublished ? "iMessageに追加済み" : nil,
                                isSentToWhatsApp ? "WhatsAppに渡したことがある" : nil]
        return parts.compactMap(\.self).joined(separator: "、")
    }
}

struct SelectionMark: View {
    let isSelected: Bool
    var body: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle").font(.title2)
            .symbolRenderingMode(.palette)
            .foregroundStyle(isSelected ? DS.Palette.ink : .secondary, DS.Palette.signal)
            .background { if !isSelected { Circle().fill(.background.opacity(0.7)) } }
            .accessibilityHidden(true)
    }
}

/// スタンプの一覧に使う列。画像を大きく見せるため、iPhoneでは3列にする。
enum StickerColumns {
    static let grid = [GridItem(.adaptive(minimum: 104, maximum: 180), spacing: DS.Grid.gap)]
}
