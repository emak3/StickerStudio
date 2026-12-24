import UIKit

enum WhatsAppHandoffError: LocalizedError {
    case notInstalled, openFailed

    var errorDescription: String? {
        switch self {
        case .notInstalled: "WhatsAppがインストールされていません。App StoreからインストールしてWhatsAppの初期設定を済ませてから、もう一度お試しください。"
        case .openFailed: "WhatsAppを開けませんでした。もう一度お試しください。"
        }
    }
}

@MainActor
protocol WhatsAppHandingOff: Sendable {
    var isInstalled: Bool { get }
    func send(_ payload: Data) async throws
}

/// WhatsAppが公式に提供する唯一のiOS連携方式。
/// ペーストボードにパックを置き、`whatsapp://stickerPack` でWhatsAppを開く。
/// 追加を確定するのはWhatsApp側の画面で、結果はアプリに返されない。
@MainActor
struct WhatsAppHandoff: WhatsAppHandingOff {
    private static let pasteboardType = "net.whatsapp.third-party.sticker-pack"

    var isInstalled: Bool { UIApplication.shared.canOpenURL(URL(string: "whatsapp://")!) }

    func send(_ payload: Data) async throws {
        guard isInstalled else { throw WhatsAppHandoffError.notInstalled }
        UIPasteboard.general.setItems([[Self.pasteboardType: payload]], options: [
            .localOnly: true, .expirationDate: Date(timeIntervalSinceNow: 60),
        ])
        guard await UIApplication.shared.open(URL(string: "whatsapp://stickerPack")!) else {
            throw WhatsAppHandoffError.openFailed
        }
    }
}
