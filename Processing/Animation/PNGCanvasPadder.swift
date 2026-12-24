import Foundation
import zlib

/// PNG / APNGのキャンバスを透明な余白で広げる。
///
/// ImageIOでAPNGを書き直すと全フレームが再圧縮され、LINEのファイルが持つ差分フレームの
/// 最適化が失われて容量が増えることがある。ここではチャンクを直接書き換える。
/// 展開して作り直すのはキャンバス全体を占めるデフォルト画像だけで、残りのフレームは
/// 表示位置をずらすだけなので、画質もフレーム間隔もループ回数も変わらない。
///
/// 透明色を表現できない形式（アルファなしのRGBなど）やインターレースPNGではnilを返す。
enum PNGCanvasPadder {
    static func pad(_ data: Data, minWidth: Int, minHeight: Int) -> Data? {
        guard var chunks = PNGChunk.parse(data), let header = chunks.first, header.type == "IHDR", header.body.count == 13
        else { return nil }
        let ihdr = [UInt8](header.body)
        let width = Int(header.body.bigEndianUInt32(at: 0)), height = Int(header.body.bigEndianUInt32(at: 4))
        let depth = Int(ihdr[8]), colorType = ihdr[9]
        guard ihdr[12] == 0, width > 0, height > 0, width <= ImageInspector.maxDimension, height <= ImageInspector.maxDimension
        else { return nil }
        let newWidth = max(width, minWidth), newHeight = max(height, minHeight)
        if newWidth == width, newHeight == height { return data }

        let channels: Int
        switch colorType {
        case 3: channels = 1
        case 4: channels = 2
        case 6: channels = 4
        default: return nil
        }
        // 1画素が1バイト未満の形式でもバイト境界に揃うよう、左の余白は8の倍数にする。
        let offsetX = (newWidth - width) / 2 / 8 * 8
        let offsetY = (newHeight - height) / 2

        var fill: UInt8 = 0
        if colorType == 3 {
            guard let index = transparentIndex(&chunks, depth: depth) else { return nil }
            fill = (0..<(8 / depth)).reduce(UInt8(0)) { value, slot in value | UInt8(index) << UInt8(slot * depth) }
        }

        let bitsPerPixel = channels * depth
        let rowBytes = (width * bitsPerPixel + 7) / 8, newRowBytes = (newWidth * bitsPerPixel + 7) / 8
        let bpp = max(1, bitsPerPixel / 8)
        let compressed = chunks.filter { $0.type == "IDAT" }.reduce(into: Data()) { $0.append($1.body) }
        guard var raw = inflate(compressed, size: (rowBytes + 1) * height), unfilter(&raw, rowBytes: rowBytes, bpp: bpp)
        else { return nil }

        var canvas = [UInt8](repeating: fill, count: newRowBytes * newHeight)
        let left = offsetX * bitsPerPixel / 8
        let trailingBits = (width * bitsPerPixel) % 8
        for row in 0..<height {
            let source = row * (rowBytes + 1) + 1, target = (row + offsetY) * newRowBytes + left
            canvas.replaceSubrange(target..<target + rowBytes, with: raw[source..<source + rowBytes])
            if trailingBits > 0 { // 行末の端数ビットを余白の色で埋める。
                let mask = UInt8(truncatingIfNeeded: 0xFF >> trailingBits)
                canvas[target + rowBytes - 1] = (canvas[target + rowBytes - 1] & ~mask) | (fill & mask)
            }
        }
        guard let idat = deflate(filter(canvas, rowBytes: newRowBytes, bpp: bpp, adaptive: colorType != 3)) else { return nil }

        var output: [PNGChunk] = []
        var wroteImage = false
        for var chunk in chunks {
            switch chunk.type {
            case "IHDR":
                chunk.body.setBigEndian(UInt32(newWidth), at: 0)
                chunk.body.setBigEndian(UInt32(newHeight), at: 4)
            case "IDAT":
                if wroteImage { continue }
                wroteImage = true
                chunk.body = idat
            case "fcTL":
                guard chunk.body.count == 26 else { return nil }
                if !wroteImage { // デフォルト画像がそのまま第1フレームになる場合。
                    chunk.body.setBigEndian(UInt32(newWidth), at: 4)
                    chunk.body.setBigEndian(UInt32(newHeight), at: 8)
                } else {
                    chunk.body.setBigEndian(chunk.body.bigEndianUInt32(at: 12) + UInt32(offsetX), at: 12)
                    chunk.body.setBigEndian(chunk.body.bigEndianUInt32(at: 16) + UInt32(offsetY), at: 16)
                }
            default: break
            }
            output.append(chunk)
        }
        return PNGChunk.serialize(output)
    }

    /// 完全に透明なパレット番号を返す。なければ空きに追加する。
    private static func transparentIndex(_ chunks: inout [PNGChunk], depth: Int) -> Int? {
        guard let palette = chunks.firstIndex(where: { $0.type == "PLTE" }) else { return nil }
        let count = chunks[palette].body.count / 3
        let transparency = chunks.firstIndex { $0.type == "tRNS" }
        if let transparency, let index = [UInt8](chunks[transparency].body).firstIndex(of: 0) { return index }
        guard count < 1 << depth else { return nil }
        chunks[palette].body.append(contentsOf: [0, 0, 0])
        var alpha = transparency.map { [UInt8](chunks[$0].body) } ?? []
        alpha += [UInt8](repeating: 255, count: count - alpha.count) + [0]
        if let transparency { chunks[transparency].body = Data(alpha) }
        else { chunks.insert(PNGChunk(type: "tRNS", body: Data(alpha)), at: palette + 1) }
        return count
    }

    // MARK: フィルター

    private static func paeth(_ a: Int, _ b: Int, _ c: Int) -> Int {
        let p = a + b - c, pa = abs(p - a), pb = abs(p - b), pc = abs(p - c)
        return pa <= pb && pa <= pc ? a : (pb <= pc ? b : c)
    }

    private static func unfilter(_ raw: inout [UInt8], rowBytes: Int, bpp: Int) -> Bool {
        let stride = rowBytes + 1
        return raw.withUnsafeMutableBufferPointer { p in
            for row in 0..<(p.count / stride) {
                let start = row * stride + 1, kind = p[start - 1]
                guard kind <= 4 else { return false }
                if kind == 0 { continue }
                for i in 0..<rowBytes {
                    let a = i >= bpp ? Int(p[start + i - bpp]) : 0
                    let b = row > 0 ? Int(p[start + i - stride]) : 0
                    let c = row > 0 && i >= bpp ? Int(p[start + i - stride - bpp]) : 0
                    let predictor = switch kind {
                    case 1: a
                    case 2: b
                    case 3: (a + b) / 2
                    default: paeth(a, b, c)
                    }
                    p[start + i] = p[start + i] &+ UInt8(truncatingIfNeeded: predictor)
                }
            }
            return true
        }
    }

    private static func filter(_ canvas: [UInt8], rowBytes: Int, bpp: Int, adaptive: Bool) -> [UInt8] {
        let rows = canvas.count / rowBytes
        var output = [UInt8]()
        output.reserveCapacity((rowBytes + 1) * rows)
        canvas.withUnsafeBufferPointer { p in
            var candidate = [UInt8](repeating: 0, count: rowBytes), best = candidate
            for row in 0..<rows {
                let start = row * rowBytes
                guard adaptive else {
                    output.append(0)
                    output.append(contentsOf: p[start..<start + rowBytes])
                    continue
                }
                var bestScore = Int.max, bestKind: UInt8 = 0
                for kind: UInt8 in 0...4 {
                    var score = 0
                    for i in 0..<rowBytes {
                        let a = i >= bpp ? Int(p[start + i - bpp]) : 0
                        let b = row > 0 ? Int(p[start + i - rowBytes]) : 0
                        let c = row > 0 && i >= bpp ? Int(p[start + i - rowBytes - bpp]) : 0
                        let predictor = switch kind {
                        case 0: 0
                        case 1: a
                        case 2: b
                        case 3: (a + b) / 2
                        default: paeth(a, b, c)
                        }
                        let value = p[start + i] &- UInt8(truncatingIfNeeded: predictor)
                        candidate[i] = value
                        score += abs(Int(Int8(bitPattern: value)))
                    }
                    if score < bestScore { bestScore = score; bestKind = kind; swap(&best, &candidate) }
                }
                output.append(bestKind)
                output.append(contentsOf: best)
            }
        }
        return output
    }

    // MARK: zlib

    private static func inflate(_ data: Data, size: Int) -> [UInt8]? {
        var output = [UInt8](repeating: 0, count: size)
        var length = uLongf(size)
        let status = data.withUnsafeBytes { source in
            uncompress(&output, &length, source.bindMemory(to: Bytef.self).baseAddress, uLong(data.count))
        }
        return status == Z_OK && Int(length) == size ? output : nil
    }

    private static func deflate(_ bytes: [UInt8]) -> Data? {
        var length = compressBound(uLong(bytes.count))
        var output = Data(count: Int(length))
        let status = output.withUnsafeMutableBytes { target in
            compress2(target.bindMemory(to: Bytef.self).baseAddress, &length, bytes, uLong(bytes.count), Z_BEST_COMPRESSION)
        }
        return status == Z_OK ? output.prefix(Int(length)) : nil
    }
}

struct PNGChunk {
    static let signature = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    var type: String
    var body: Data

    static func parse(_ data: Data) -> [PNGChunk]? {
        let data = Data(data)
        guard data.starts(with: signature) else { return nil }
        var chunks: [PNGChunk] = [], offset = 8
        while offset + 12 <= data.count {
            let length = Int(data.bigEndianUInt32(at: offset))
            guard offset + 12 + length <= data.count,
                  let type = String(data: data[offset + 4..<offset + 8], encoding: .ascii) else { return nil }
            chunks.append(PNGChunk(type: type, body: Data(data[offset + 8..<offset + 8 + length])))
            if type == "IEND" { return chunks }
            offset += 12 + length
        }
        return nil
    }

    /// 中身をコピーせずに、チャンクがIENDまで途切れずに続いているかだけを調べる。
    static func isComplete(_ data: Data) -> Bool {
        var offset = 8
        while offset + 12 <= data.count {
            let start = data.startIndex + offset + 4
            if data[start..<start + 4].elementsEqual("IEND".utf8) { return true }
            offset += 12 + Int(data.bigEndianUInt32(at: offset))
        }
        return false
    }

    static func serialize(_ chunks: [PNGChunk]) -> Data {
        var output = signature
        for chunk in chunks {
            var length = Data(count: 4), checksum = Data(count: 4)
            length.setBigEndian(UInt32(chunk.body.count), at: 0)
            let payload = Data(chunk.type.utf8) + chunk.body
            let crc = payload.withUnsafeBytes { crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt(payload.count)) }
            checksum.setBigEndian(UInt32(crc), at: 0)
            output += length + payload + checksum
        }
        return output
    }
}

extension Data {
    func bigEndianUInt32(at offset: Int) -> UInt32 {
        (0..<4).reduce(0) { $0 << 8 | UInt32(self[startIndex + offset + $1]) }
    }

    mutating func setBigEndian(_ value: UInt32, at offset: Int) {
        for i in 0..<4 { self[startIndex + offset + i] = UInt8(truncatingIfNeeded: value >> UInt32(24 - i * 8)) }
    }
}
