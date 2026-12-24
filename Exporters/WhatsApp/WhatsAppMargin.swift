import Foundation

/// WhatsApp用の画像（512px四方）に付ける、透明な余白の量。
enum WhatsAppMargin: String, CaseIterable, Identifiable, Sendable {
    case none, small, medium, large, custom
    var id: Self { self }

    static let defaultPreset = WhatsAppMargin.none
    static let presetKey = "whatsAppMarginPreset"
    static let customKey = "whatsAppMarginCustom"
    static let customRange = 0...128
    static let defaultCustom = 56

    var displayName: String {
        switch self {
        case .none: "なし"
        case .small: "小"
        case .medium: "中"
        case .large: "大"
        case .custom: "カスタム"
        }
    }

    /// 上下左右それぞれの余白（ピクセル）。
    func pixels(custom: Int) -> Int {
        switch self {
        case .none: 0
        case .small: 32
        case .medium: 56
        case .large: 88
        case .custom: min(max(custom, Self.customRange.lowerBound), Self.customRange.upperBound)
        }
    }
}
