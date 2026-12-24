import CoreGraphics
import Foundation
import ZIPFoundation
@testable import UniversalStickerManager

/// テスト用の画像とZIPをその場で作る。LINEの画像は著作物なのでリポジトリに含めない。
enum Fixtures {
    static func temporaryDirectory() throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "usm-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// 透明な背景に色付きの円を描く。`phase` で位置が変わる。
    static func raster(_ width: Int, _ height: Int, phase: Int = 0) throws -> Raster {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: Raster.colorSpace, bitmapInfo: Raster.bitmapInfo)!
        context.setFillColor(CGColor(srgbRed: 0.9, green: CGFloat(phase % 5) / 5, blue: 0.2, alpha: 1))
        context.fillEllipse(in: CGRect(x: 10 + phase * 6, y: 20, width: width / 2, height: height / 2))
        return try Raster(context.makeImage()!, width: width, height: height)
    }

    static func png(_ width: Int = 320, _ height: Int = 270) throws -> Data { try ImageEncoder.png(raster(width, height)) }

    static func apng(_ width: Int = 320, _ height: Int = 270, frames: Int = 6, delay: Double = 0.1, loops: Int = 3) throws -> Data {
        try ImageEncoder.apng((0..<frames).map { RasterFrame(raster: try raster(width, height, phase: $0), delay: delay) }, loopCount: loops)
    }

    static func metadata(id: Int = 123_456, stickers: Int, type: String? = nil) throws -> Data {
        var object: [String: Any] = [
            "packageId": id, "onSale": true, "validDays": 0,
            "title": ["en": "Test Pack", "ja": "テストパック"], "author": ["en": "Author", "ja": "作者"],
            "stickers": (1...stickers).map { ["id": $0, "width": 160, "height": 135] },
        ]
        if let type {
            object["stickerResourceType"] = type
            object["hasAnimation"] = type.contains("ANIMATION")
            object["hasSound"] = type.contains("SOUND")
        }
        return try JSONSerialization.data(withJSONObject: object)
    }

    static func zip(_ files: [(String, Data)]) throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "usm-\(UUID().uuidString).zip")
        let archive = try Archive(url: url, accessMode: .create)
        for (path, data) in files {
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count), compressionMethod: .deflate) { position, size in
                data.subdata(in: Int(position)..<Int(position) + size)
            }
        }
        return url
    }
}

struct FakeLINEClient: LINEStickerFetching {
    var metadata: Data
    var files: [(String, Data)]
    var missingAnimatedArchive = false

    func resolveProductID(from url: URL) async throws -> String { "123456" }
    func productInfoData(id: String) async throws -> Data { metadata }
    func archive(id: String, animated: Bool, progress: @escaping ProgressHandler) async throws -> URL {
        if animated && missingAnimatedArchive { throw NetworkError.notFound }
        progress(1)
        return try Fixtures.zip(files)
    }

    static func still(count: Int) throws -> FakeLINEClient {
        let png = try Fixtures.png()
        return .init(metadata: try Fixtures.metadata(stickers: count), files: (1...count).map { ("\($0)@2x.png", png) })
    }

    static func animated(count: Int) throws -> FakeLINEClient {
        let (png, apng) = (try Fixtures.png(), try Fixtures.apng())
        return .init(metadata: try Fixtures.metadata(stickers: count, type: "ANIMATION"),
                     files: (1...count).flatMap { [("\($0)@2x.png", png), ("animation@2x/\($0)@2x.png", apng)] })
    }
}

@MainActor
final class HandoffSpy: WhatsAppHandingOff {
    var isInstalled = true
    var error: (any Error)?
    private(set) var payloads: [Data] = []
    func send(_ payload: Data) async throws {
        if let error { throw error }
        payloads.append(payload)
    }
}

@MainActor
struct TestStack {
    let layout: StorageLayout
    let library: FileStickerLibrary
    let useCase: ImportStickerPackUseCase
    let manager: ExportManager
    let handoff = HandoffSpy()

    init(client: any LINEStickerFetching = FakeLINEClient(metadata: Data(), files: []), signal: any SignalStickerFetching = FakeSignalClient(manifestFile: Data()), layout: StorageLayout? = nil, isShared: Bool = true) throws {
        let layout = try layout ?? StorageLayout(root: Fixtures.temporaryDirectory())
        let exporters: [any StickerExporter] = [IMessageExporter(), WhatsAppExporter()]
        self.layout = layout
        library = FileStickerLibrary(layout: layout) { pack in exporters.map { $0.validate(pack: pack) } }
        useCase = ImportStickerPackUseCase(source: StickerSourceRouter(line: LINEStickerRepository(client: client, layout: layout), signal: SignalStickerRepository(client: signal, layout: layout)), library: library)
        manager = ExportManager(exporters: exporters, layout: layout, library: library, isShared: isShared, handoff: handoff)
    }

    func importPack(_ url: String = "https://line.me/S/sticker/123456") async throws -> LocatedPack {
        let info = try await useCase.fetchInfo(from: url)
        return try await useCase.commit(useCase.stage(info) { _ in })
    }
}
