import Foundation

/// 下のタブ。スタンプを作る順に並べ、標準のタブバーに収まる5つにまとめる。
enum StudioTool: String, CaseIterable, Identifiable {
    case cutout, adjust, decorate, layers, motion
    var id: Self { self }

    var title: String {
        switch self {
        case .cutout: "切り抜き"
        case .adjust: "補正"
        case .decorate: "文字と素材"
        case .layers: "レイヤー"
        case .motion: "動き"
        }
    }

    var symbolName: String {
        switch self {
        case .cutout: "scissors"
        case .adjust: "slider.horizontal.3"
        case .decorate: "textformat"
        case .layers: "square.3.layers.3d"
        case .motion: "film"
        }
    }

    /// タブの中で切り替えられるもの。よく使うものを左に置く。
    var members: [EditorTool] {
        switch self {
        case .cutout: [.background, .eraser, .edge, .crop]
        case .adjust: [.filter, .adjust, .outline, .texture, .retouch, .color]
        case .decorate: [.elements, .text, .shape, .draw]
        case .layers: [.layers, .canvas, .corners, .mask]
        case .motion: [.animation]
        }
    }
}

/// 画像に触れたときの働きと、設定パネルの中身を決めるもの。
enum EditorTool: String, CaseIterable, Identifiable {
    case background, eraser, edge, crop, filter, adjust, outline, texture, retouch, color, elements, text, shape, draw, layers, canvas, corners, mask, animation
    var id: Self { self }

    /// どのタブに含まれるか。
    var group: StudioTool { StudioTool.allCases.first { $0.members.contains(self) } ?? .layers }

    /// タブの中で切り替えるときの名前。
    var title: String {
        switch self {
        case .background: "背景を削除"
        case .eraser: "消しゴム"
        case .edge: "境界線"
        case .crop: "切り取り"
        case .filter: "フィルター"
        case .adjust: "色調補正"
        case .outline: "縁取りと影"
        case .texture: "エフェクト"
        case .retouch: "修復"
        case .color: "色の詳細"
        case .elements: "追加"
        case .text: "文字"
        case .shape: "図形"
        case .draw: "手描き"
        case .layers: "一覧"
        case .canvas: "大きさと位置"
        case .corners: "変形"
        case .mask: "マスク"
        case .animation: "動き"
        }
    }

    /// 形を決めてから「完了」か「キャンセル」で終えるもの。ほかは、変えるとすぐに反映する。
    var needsConfirmation: Bool { self == .crop || self == .corners }

    /// まとめて初期値に戻せる設定があるか。
    var hasReset: Bool { ![.elements, .draw, .layers, .mask, .animation].contains(self) }

    /// 何を選んでいても使えるもの。
    private static let general: Set<EditorTool> = [.draw, .text, .shape, .animation, .elements, .layers]

    func supports(_ layer: StickerLayer) -> Bool {
        if Self.general.contains(self) { return true }
        return switch layer.content {
        case .subject, .image: true
        case .text, .shape, .drawing, .art: [.canvas, .mask, .outline].contains(self)
        case .adjustment: [.mask, .adjust, .color, .filter, .texture].contains(self)
        }
    }

    /// 選んだときに、まず使うもの。
    static func home(for layer: StickerLayer) -> EditorTool {
        switch layer.content {
        case .text: .text
        case .shape: .shape
        case .adjustment: .adjust
        default: .canvas
        }
    }
}

/// 透明な部分の後ろに見せるもの。確認用で、保存する画像には含めない。
enum PreviewBackdrop: String, CaseIterable, Identifiable {
    case checker, white, gray, black, color, original, mask
    var id: Self { self }
    var displayName: String {
        switch self {
        case .checker: "透明"
        case .white: "白"
        case .gray: "グレー"
        case .black: "黒"
        case .color: "好きな色"
        case .original: "元の背景"
        case .mask: "消える部分"
        }
    }
}
