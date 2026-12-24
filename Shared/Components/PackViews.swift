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
    var labelFont = Font.footnote.bold()

    var body: some View {
        let more = others
        CoverBoard(tone: located.thumbnailURL)
            .overlay {
                GeometryReader { proxy in
                    let size = proxy.size, side = min(size.width, size.height)
                    ZStack {
                        if !located.pack.stickers.isEmpty {
                            sticker(located.coverURL, 480, side * 0.6).rotationEffect(.degrees(-3)).position(x: size.width * 0.53, y: size.height * 0.47)
                            if let first = more.first { sticker(located.stillURL(first), 200, side * 0.25).rotationEffect(.degrees(9)).position(x: size.width * 0.82, y: size.height * 0.14) }
                            if more.count > 1 { sticker(located.stillURL(more[1]), 200, side * 0.25).rotationEffect(.degrees(-9)).position(x: size.width * 0.27, y: size.height * 0.13) }
                        }
                        CoverLabel(title: located.pack.title, font: labelFont).dynamicTypeSize(...DynamicTypeSize.accessibility1)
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
            .background { CoverBoard(tone: located.thumbnailURL).brightness(-0.08).offset(x: 4, y: 4).shadow(DS.Shadow.cut) }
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

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            ClosedBook(located: located)
                .overlay(alignment: .topTrailing) { if let isSelected { SelectionMark(isSelected: isSelected).padding(DS.Space.m) } }
            HStack(spacing: DS.Space.xs) {
                Text(located.metaDescription).font(.footnote).foregroundStyle(.secondary).monospacedDigit().padding(.trailing, DS.Space.xs)
                if isPublished { PlatformIcon(platform: .iMessage, size: 16) }
                if isSentToWhatsApp { PlatformIcon(platform: .whatsApp, size: 16) }
            }
            .frame(minHeight: 18)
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

/// パックの画面の最上部。画像を大きく、名前を太く見せる。背景は画面の端まで広げる。
struct PackBanner<Accessory: View>: View {
    let located: LocatedPack
    @ViewBuilder var accessory: Accessory
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        let pack = located.pack
        VStack(alignment: .leading, spacing: DS.Space.m) {
            StickerThumbnail(url: located.coverURL, maxPixel: pack.stickers.isEmpty ? nil : 900)
                .frame(height: verticalSizeClass == .compact ? 130 : 230)
                .frame(maxWidth: .infinity, alignment: .center)
                .shadow(DS.Shadow.sticker)
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(pack.title).headline(.title).fixedSize(horizontal: false, vertical: true)
                Text(pack.author).font(.body.weight(.medium))
                Text(located.metaDescription).font(.footnote).foregroundStyle(DS.Palette.captionOnTone).monospacedDigit()
                if let summary = pack.summary { Text(summary).font(.subheadline).padding(.top, DS.Space.xs) }
            }
            .accessibilityElement(children: .combine)
            accessory
        }
        .padding(.horizontal, DS.Space.margin).padding(.vertical, DS.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        // 引っ張ったときや横向きのときに隙間が見えないよう、上と左右へ余分に塗る。
        .background(alignment: .bottom) { PackBackdrop(url: located.thumbnailURL).padding(.top, -1_200).padding(.horizontal, -100) }
    }
}

extension PackBanner where Accessory == EmptyView {
    init(located: LocatedPack) { self.init(located: located) { EmptyView() } }
}

/// スタンプの一覧に使う列。画像を大きく見せるため、iPhoneでは3列にする。
enum StickerColumns {
    static let grid = [GridItem(.adaptive(minimum: 104, maximum: 180), spacing: DS.Grid.gap)]
}

/// 区切りの見出し。右側に操作を置ける。
struct SectionTitle<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).headline(.section)
            Spacer()
            trailing
        }
        .padding(.horizontal, DS.Space.margin)
    }
}

/// 見出しの右に置く、全体の一覧へ移る操作。
struct ShowAllLabel: View {
    var body: some View { Text("すべて表示").font(.subheadline).foregroundStyle(DS.Palette.active).frame(minHeight: DS.Size.touch).contentShape(.rect) }
}

/// 見出しと中身の組。間隔をそろえる。
struct PageSection<Content: View, Trailing: View>: View {
    let title: String
    @ViewBuilder var content: Content
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            SectionTitle(title: title) { trailing }.frame(minHeight: DS.Size.touch) // 右の操作がなくても、高さをそろえる。
            content
        }
    }
}

extension PageSection where Trailing == EmptyView {
    init(_ title: String, @ViewBuilder content: () -> Content) { self.init(title: title, content: content) { EmptyView() } }
}

extension SectionTitle where Trailing == EmptyView {
    init(_ title: String) { self.init(title: title) { EmptyView() } }
}
