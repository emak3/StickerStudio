import Foundation

enum StickerImageFormat: String, Codable, Sendable, CaseIterable {
    case png, apng, gif, jpeg, webp

    var displayName: String {
        switch self {
        case .png: "PNG"
        case .apng: "APNG"
        case .gif: "GIF"
        case .jpeg: "JPEG"
        case .webp: "WebP"
        }
    }

    var fileExtension: String {
        switch self {
        case .png, .apng: "png"
        case .gif: "gif"
        case .jpeg: "jpg"
        case .webp: "webp"
        }
    }
}

/// 特定のメッセージングサービスに依存しない、共通のスタンプ表現。
///
/// ファイルはパックのディレクトリからの相対パスで持つ。App Groupコンテナの絶対パスは
/// 再インストールや再署名で変わるため、絶対URLは保存しない。
struct Sticker: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var originalFile: String
    /// アニメーションスタンプに付属する静止画（ある場合）。
    var stillFile: String?
    /// 付属する音声の元データ（ある場合）。書き出しには使わず、元データとして保持する。
    var soundFile: String?
    var thumbnailFile: String
    var originalFormat: StickerImageFormat
    var isAnimated: Bool
    var width: Int
    var height: Int
    var fileSize: Int
    var frameCount: Int
    /// 1ループの長さ（秒）。静止画は0。
    var duration: Double
    var metadata: [String: String]

    /// パックのフォルダにある、このスタンプのファイル。
    var files: [String] { [originalFile, stillFile, soundFile, thumbnailFile].compactMap(\.self) }
}
