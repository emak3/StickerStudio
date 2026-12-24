import CommonCrypto
import CryptoKit
import Foundation

enum SignalStickerError: LocalizedError {
    case unreadable
    var errorDescription: String? { "スタンプのデータを読み取れませんでした。リンクが途中で切れていないか確認してください。" }
}

/// 共有リンクの鍵で、配信されているファイルを元に戻す。
///
/// 形式は、先頭16バイトの初期化ベクトル、AES-256-CBCの本体、末尾32バイトのHMAC-SHA256。
/// 鍵は、リンクの鍵からHKDF-SHA256で作る64バイトの前半と後半。
struct SignalStickerCipher: Sendable {
    private let key: Data
    private let macKey: SymmetricKey

    init(packKey: String) throws {
        let digits = Array(packKey.utf8)
        let bytes = stride(from: 0, to: digits.count - 1, by: 2).compactMap { UInt8(String(decoding: digits[$0...$0 + 1], as: UTF8.self), radix: 16) }
        guard bytes.count == 32, digits.count == 64 else { throw SignalStickerError.unreadable }
        let derived = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: bytes), salt: Data(count: 32),
                                             info: Data("Sticker Pack".utf8), outputByteCount: 64).withUnsafeBytes { Data($0) }
        key = derived.prefix(32)
        macKey = SymmetricKey(data: derived.suffix(32))
    }

    func open(_ file: Data) throws -> Data {
        let file = Data(file) // 添字を0から始める。
        guard file.count >= 16 + kCCBlockSizeAES128 + 32 else { throw SignalStickerError.unreadable }
        let signed = file.dropLast(32), body = signed.dropFirst(16)
        guard body.count % kCCBlockSizeAES128 == 0,
              HMAC<SHA256>.isValidAuthenticationCode(file.suffix(32), authenticating: signed, using: macKey) else { throw SignalStickerError.unreadable }
        var output = Data(count: body.count), written = 0
        let status = output.withUnsafeMutableBytes { out in
            Data(body).withUnsafeBytes { input in
                Data(file.prefix(16)).withUnsafeBytes { iv in
                    key.withUnsafeBytes { key in
                        CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding), key.baseAddress, key.count,
                                iv.baseAddress, input.baseAddress, input.count, out.baseAddress, out.count, &written)
                    }
                }
            }
        }
        guard status == kCCSuccess else { throw SignalStickerError.unreadable }
        return output.prefix(written)
    }
}

/// パックの名前と、入っているスタンプの一覧。
struct SignalManifest: Equatable, Sendable {
    struct Entry: Equatable, Sendable { var id = 0; var emoji = "" }
    /// 壊れたデータで大量に取得しないための上限。Signalで作れるのは1パック200個まで。
    static let maxStickers = 400

    var title = ""
    var author = ""
    var cover: Entry?
    var stickers: [Entry] = []

    init(_ data: Data) throws {
        for field in try ProtobufReader.fields(data) {
            switch field {
            case (1, .bytes(let value)): title = String(decoding: value, as: UTF8.self)
            case (2, .bytes(let value)): author = String(decoding: value, as: UTF8.self)
            case (3, .bytes(let value)): cover = try Self.entry(value)
            case (4, .bytes(let value)): stickers.append(try Self.entry(value))
            default: break // 今後増える項目は読み飛ばす。
            }
        }
        var seen: Set<Int> = []
        stickers = stickers.filter { seen.insert($0.id).inserted }
        guard !stickers.isEmpty, stickers.count <= Self.maxStickers else { throw SignalStickerError.unreadable }
    }

    private static func entry(_ data: Data) throws -> Entry {
        var entry = Entry()
        for field in try ProtobufReader.fields(data) {
            switch field {
            case (1, .number(let value)):
                guard let id = UInt32(exactly: value) else { throw SignalStickerError.unreadable }
                entry.id = Int(id)
            case (2, .bytes(let value)): entry.emoji = String(decoding: value, as: UTF8.self)
            default: break
            }
        }
        return entry
    }
}

/// Protocol Buffersのうち、必要な種類だけを読む。
private enum ProtobufReader {
    enum Value { case number(UInt64), bytes(Data) }

    static func fields(_ data: Data) throws -> [(Int, Value)] {
        let bytes = [UInt8](data)
        var position = 0, fields: [(Int, Value)] = []

        func number() throws -> UInt64 {
            var value: UInt64 = 0
            for shift in stride(from: UInt64(0), to: 64, by: 7) {
                guard position < bytes.count else { break }
                let byte = bytes[position]
                position += 1
                value |= UInt64(byte & 0x7f) << shift
                if byte < 0x80 { return value }
            }
            throw SignalStickerError.unreadable
        }
        func take(_ count: UInt64) throws -> Data {
            guard count <= UInt64(bytes.count - position) else { throw SignalStickerError.unreadable }
            defer { position += Int(count) }
            return Data(bytes[position..<position + Int(count)])
        }

        while position < bytes.count {
            let tag = try number(), field = Int(tag >> 3)
            switch tag & 7 {
            case 0: fields.append((field, .number(try number())))
            case 1: _ = try take(8)
            case 2: fields.append((field, .bytes(try take(number()))))
            case 5: _ = try take(4)
            default: throw SignalStickerError.unreadable
            }
        }
        return fields
    }
}
