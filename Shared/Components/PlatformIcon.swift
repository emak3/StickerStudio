import SwiftUI

/// 書き出し先のアプリの、実際のアイコン。名前は隣の文字か読み上げで伝える。
struct PlatformIcon: View {
    let platform: ExportPlatform
    var size: CGFloat = 28

    var body: some View {
        Image(decorative: platform.iconName).resizable().interpolation(.high).frame(width: size, height: size)
    }
}

extension ExportPlatform {
    var iconName: String { switch self { case .iMessage: "PlatformIMessage"; case .whatsApp: "PlatformWhatsApp" } }
    /// メニューは画像を元の大きさで表示するので、小さい版を使う。
    var menuIconName: String { iconName + "Menu" }
}
