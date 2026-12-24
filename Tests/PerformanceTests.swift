import CoreGraphics
import SwiftUI
import Testing
import UIKit
@testable import UniversalStickerManager

/// 速さとメモリの計測。時間がかかるので、ふだんは動かさない。
///
///     TEST_RUNNER_USM_PERF=1 xcodebuild test -only-testing:UniversalStickerManagerTests/PerformanceTests …
///
/// 画像はその場で作った図形で、実在するスタンプではない。
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["USM_PERF"] != nil))
struct PerformanceTests {
    @Test(arguments: [100, 500, 1_000]) func library(_ count: Int) async throws {
        let layout = try StorageLayout(root: Fixtures.temporaryDirectory())
        defer { try? FileManager.default.removeItem(at: layout.root) }
        try SyntheticLibrary.make(stickers: count, in: layout)
        let load = try await median { _ = try await FileStickerLibrary(layout: layout) { _ in [] }.loadPacks() }
        let packs = try await FileStickerLibrary(layout: layout) { _ in [] }.loadPacks()
        let library = FileStickerLibrary(layout: layout) { _ in [] }
        let usage = try await median { _ = await library.storageUsage() }
        let search = try await median { _ = LibraryQuery(text: "パック 1", filter: .all, sort: .title, published: [], unexported: []).stickers(packs) }
        let urls = packs.flatMap { pack in pack.pack.stickers.map { pack.thumbnailURL($0) } }
        let before = footprint()
        var images: [UIImage] = []
        let decode = try await median(1) { images = urls.compactMap { UIImage(contentsOfFile: $0.path)?.preparingForDisplay() } }
        #expect(images.count == count)
        print("PERF \(count)件 読み込み \(load)ms 容量の計算 \(usage)ms 検索 \(search)ms 縮小画像の展開 \(decode)ms 展開後のメモリ増 \((footprint() - before) / 1_048_576)MB 容量 \(FileManager.default.directorySize(layout.root) / 1_048_576)MB")
    }

    /// 一度見た画像は、画面に戻ったときの最初の描画から出ているか。
    @MainActor @Test func cachedImageAppearsAtOnce() async throws {
        let folder = try Fixtures.temporaryDirectory(), url = folder.appending(path: "a.png")
        try Fixtures.png(240, 240).write(to: url)
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        func show() -> UIWindow {
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 120, height: 120)
            window.rootViewController = UIHostingController(rootView: StickerThumbnail(url: url).background(.white))
            window.isHidden = false
            window.layoutIfNeeded()
            return window
        }
        func ink(_ window: UIWindow) throws -> Int {
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { window.layer.render(in: $0.cgContext) }
            let raster = try Raster(#require(image.cgImage), width: 60, height: 60)
            return stride(from: 0, to: raster.pixels.count, by: 4).count { raster.pixels[$0 + 2] < 128 && raster.pixels[$0 + 3] > 128 }
        }
        let first = show()
        try await Task.sleep(for: .seconds(1))
        let settled = try ink(first), again = try ink(show())
        print("PERF 2回目の最初の描画 \(again) / \(settled)画素")
        #expect(settled > 100)
        #expect(again == settled)
    }

    /// 画面の確認に使うライブラリを、指定した場所に作る。
    @Test(.enabled(if: ProcessInfo.processInfo.environment["USM_SEED"] != nil)) func seed() throws {
        let path = try #require(ProcessInfo.processInfo.environment["USM_SEED"])
        try SyntheticLibrary.make(stickers: 1_000, in: StorageLayout(root: URL(filePath: path)))
    }

    private func median(_ times: Int = 5, _ body: () async throws -> Void) async throws -> Double {
        var results: [Double] = []
        for _ in 0..<times {
            let start = ContinuousClock.now
            try await body()
            results.append(Double((ContinuousClock.now - start).components.attoseconds) / 1e15 + Double((ContinuousClock.now - start).components.seconds) * 1_000)
        }
        return (results.sorted()[times / 2] * 10).rounded() / 10
    }

    private func footprint() -> Int {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return status == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }
}

/// 透明な背景、いろいろな大きさと形式の図形を並べたライブラリ。40個で1パック、5個に1個は動く。
enum SyntheticLibrary {
    static func make(stickers count: Int, in layout: StorageLayout) throws {
        try layout.createDirectories()
        for (number, start) in stride(from: 0, to: count, by: 40).enumerated() {
            let ids = (start..<min(start + 40, count)).map(String.init), id = UUID()
            let info = ProductInfo(source: StickerSource(platform: .lineImported, productID: String(900_000 + number)), title: "計測用パック \(number + 1)", author: "合成データ",
                                   kind: .unknown, resourceType: "STATIC", hasSound: false, items: ids.map { .init(id: $0) }, rawData: Data("{}".utf8))
            let directory = layout.pack(id)
            try PackBuilder.prepare(directory, info: info)
            for (index, name) in ids.enumerated() {
                let side = [320, 512, 740][index % 3], phase = index + number
                let (data, type) = switch index % 10 {
                case 0, 5: (try Fixtures.apng(320, 270, frames: 8), "png")
                case 3: (try ImageEncoder.gif((0..<6).map { RasterFrame(raster: try Fixtures.raster(240, 240, phase: $0 + phase), delay: 0.1) }, loopCount: 0), "gif")
                default: (try ImageEncoder.png(Fixtures.raster(side, side, phase: phase % 20)), "png")
                }
                try data.write(to: directory.appending(path: "originals/\(name).\(type)"))
            }
            let pack = try PackBuilder.build(in: directory, info: info, id: id, importedAt: Date(timeIntervalSinceNow: -Double(number) * 60))
            try JSONFile.write(pack, to: directory.appending(path: PackBuilder.packFile))
            try JSONFile.write(pack, to: directory.appending(path: PackBuilder.packBackupFile))
        }
    }
}
