import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ImageEncoder {
    static func png(_ raster: Raster) throws -> Data {
        try encode(type: .png, count: 1) { try CGImageDestinationAddImage($0, raster.cgImage(), nil) }
    }

    static func png(_ image: CGImage) throws -> Data {
        try encode(type: .png, count: 1) { CGImageDestinationAddImage($0, image, nil) }
    }

    static func apng(_ frames: [RasterFrame], loopCount: Int) throws -> Data {
        try encode(type: .png, count: frames.count) { destination in
            CGImageDestinationSetProperties(destination, [
                kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGLoopCount: loopCount],
            ] as CFDictionary)
            for frame in frames {
                try Task.checkCancellation()
                try CGImageDestinationAddImage(destination, frame.raster.cgImage(), [
                    kCGImagePropertyPNGDictionary: [
                        kCGImagePropertyAPNGDelayTime: frame.delay,
                        kCGImagePropertyAPNGUnclampedDelayTime: frame.delay,
                    ],
                ] as CFDictionary)
            }
        }
    }

    /// GIFは色が256色まで、透明は「ある・ない」の2段階になる。半透明の縁は、白を混ぜて残すか消すかを決める。
    static func gif(_ frames: [RasterFrame], loopCount: Int) throws -> Data {
        try encode(type: .gif, count: frames.count) { destination in
            // 0は無限、それ以外は合計の再生回数。GIFの中の値への変換はImageIOが行う（実測で確認）。
            CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: loopCount]] as CFDictionary)
            for frame in frames {
                try Task.checkCancellation()
                try CGImageDestinationAddImage(destination, frame.raster.withHardEdges().cgImage(), [
                    kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: frame.delay, kCGImagePropertyGIFUnclampedDelayTime: frame.delay],
                ] as CFDictionary)
            }
        }
    }

    /// 一覧表示用の縮小画像。
    static func thumbnail(of url: URL, maxPixel: Int) throws -> Data {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
              ] as CFDictionary) else { throw ImageError.corrupted }
        return try encode(type: .png, count: 1) { CGImageDestinationAddImage($0, image, nil) }
    }

    private static func encode(type: UTType, count: Int, _ body: (CGImageDestination) throws -> Void) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, count, nil)
        else { throw ImageError.encodingFailed }
        try body(destination)
        guard CGImageDestinationFinalize(destination) else { throw ImageError.encodingFailed }
        return data as Data
    }
}

extension Raster {
    /// 半透明の画素を、完全な不透明か透明にする。
    fileprivate func withHardEdges() -> Raster {
        var result = self
        result.pixels.withUnsafeMutableBytes { raw in
            for i in stride(from: 0, to: raw.count, by: 4) where raw[i + 3] < 255 {
                let alpha = Int(raw[i + 3])
                for k in 0..<3 { raw[i + k] = alpha < 128 ? 0 : UInt8(min(255, Int(raw[i + k]) + 255 - alpha)) }
                raw[i + 3] = alpha < 128 ? 0 : 255
            }
        }
        return result
    }
}
