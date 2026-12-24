import Foundation
import libwebp

/// ImageIOはWebPを読めるが書けないため、libwebpで書き出す。
enum WebPEncoder {
    static func encode(_ raster: Raster, quality: Float) throws -> Data {
        var config = try makeConfig(quality: quality)
        return try withPicture(raster) { picture in
            var writer = WebPMemoryWriter()
            WebPMemoryWriterInit(&writer)
            defer { WebPMemoryWriterClear(&writer) }
            return try withUnsafeMutablePointer(to: &writer) { pointer in
                picture.pointee.writer = WebPMemoryWrite
                picture.pointee.custom_ptr = UnsafeMutableRawPointer(pointer)
                guard WebPEncode(&config, picture) != 0, let bytes = pointer.pointee.mem else { throw ImageError.encodingFailed }
                return Data(bytes: bytes, count: pointer.pointee.size)
            }
        }
    }

    /// 無限ループのアニメーションWebPを作る。
    static func encode(_ frames: [RasterFrame], quality: Float) throws -> Data {
        guard let first = frames.first else { throw ImageError.encodingFailed }
        var options = WebPAnimEncoderOptions()
        guard WebPAnimEncoderOptionsInit(&options) != 0 else { throw ImageError.encodingFailed }
        options.anim_params.loop_count = 0
        options.allow_mixed = 1 // ベタ塗りの多い絵柄は、フレームごとに可逆圧縮の方が小さくなることがある。
        guard let encoder = WebPAnimEncoderNew(Int32(first.raster.width), Int32(first.raster.height), &options)
        else { throw ImageError.encodingFailed }
        defer { WebPAnimEncoderDelete(encoder) }

        var config = try makeConfig(quality: quality)
        var elapsed = 0.0
        for frame in frames {
            try Task.checkCancellation()
            let timestamp = Int32((elapsed * 1_000).rounded())
            try withPicture(frame.raster) { picture in
                guard WebPAnimEncoderAdd(encoder, picture, timestamp, &config) != 0 else { throw ImageError.encodingFailed }
            }
            elapsed += frame.delay
        }
        guard WebPAnimEncoderAdd(encoder, nil, Int32((elapsed * 1_000).rounded()), nil) != 0 else { throw ImageError.encodingFailed }

        var output = WebPData()
        WebPDataInit(&output)
        defer { WebPDataClear(&output) }
        guard WebPAnimEncoderAssemble(encoder, &output) != 0, let bytes = output.bytes else { throw ImageError.encodingFailed }
        return markingAlpha(Data(bytes: bytes, count: output.size))
    }

    /// 透明な余白があることを、ファイル全体の透過フラグ（VP8Xの0x10）で示す。
    ///
    /// libwebpは余白を切り落とした範囲だけをコマとして保存する。その範囲がすべて不透明だと
    /// 透過フラグが立たず、余白を不透明に塗る表示側がある。
    private static func markingAlpha(_ data: Data) -> Data {
        guard data.count > 20, data[12..<16].elementsEqual("VP8X".utf8) else { return data }
        var data = data
        data[20] |= 0x10
        return data
    }

    private static func makeConfig(quality: Float) throws -> WebPConfig {
        var config = WebPConfig()
        guard WebPConfigPreset(&config, WEBP_PRESET_DRAWING, quality) != 0 else { throw ImageError.encodingFailed }
        config.method = 4
        config.alpha_quality = quality >= 60 ? 100 : 80
        guard WebPValidateConfig(&config) != 0 else { throw ImageError.encodingFailed }
        return config
    }

    private static func withPicture<T>(_ raster: Raster, _ body: (UnsafeMutablePointer<WebPPicture>) throws -> T) throws -> T {
        var picture = WebPPicture()
        guard WebPPictureInit(&picture) != 0 else { throw ImageError.encodingFailed }
        defer { WebPPictureFree(&picture) }
        picture.use_argb = 1
        picture.width = Int32(raster.width)
        picture.height = Int32(raster.height)
        let imported = try raster.unpremultiplied().withUnsafeBytes {
            WebPPictureImportRGBA(&picture, $0.bindMemory(to: UInt8.self).baseAddress, Int32(raster.width * 4))
        }
        guard imported != 0 else { throw ImageError.encodingFailed }
        return try body(&picture)
    }
}
