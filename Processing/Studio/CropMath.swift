import CoreGraphics

/// 切り取り枠の計算。位置と大きさはすべて0〜1に正規化した値。
enum CropMath {
    static let minimum = 0.05

    /// 枠のどこをつかんでいるか。-1が左・上、1が右・下、両方0なら枠全体。
    struct Handle: Equatable, Sendable {
        var x: Int
        var y: Int
        static let move = Handle(x: 0, y: 0)
        static let all: [Handle] = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)].map { Handle(x: $0.0, y: $0.1) }

        func position(in rect: CGRect) -> CGPoint {
            CGPoint(x: rect.midX + CGFloat(x) * rect.width / 2, y: rect.midY + CGFloat(y) * rect.height / 2)
        }
    }

    /// `ratio` は正規化した座標での 横÷縦。nilなら自由な比率。
    static func drag(_ rect: CGRect, _ handle: Handle, by delta: CGPoint, ratio: Double?) -> CGRect {
        guard handle != .move else {
            return CGRect(x: min(max(0, rect.minX + delta.x), 1 - rect.width), y: min(max(0, rect.minY + delta.y), 1 - rect.height),
                          width: rect.width, height: rect.height)
        }
        // つかんでいる辺の反対側を固定する。
        let anchor = CGPoint(x: handle.x < 0 ? rect.maxX : rect.minX, y: handle.y < 0 ? rect.maxY : rect.minY)
        let roomX = handle.x < 0 ? anchor.x : 1 - anchor.x, roomY = handle.y < 0 ? anchor.y : 1 - anchor.y
        var width = handle.x == 0 ? rect.width : min(max(minimum, rect.width + delta.x * CGFloat(handle.x)), roomX)
        var height = handle.y == 0 ? rect.height : min(max(minimum, rect.height + delta.y * CGFloat(handle.y)), roomY)
        if let ratio {
            if handle.x == 0 { width = height * ratio } else if handle.y == 0 { height = width / ratio } else if width / height > ratio { width = height * ratio } else { height = width / ratio }
            // 辺をつかんだときは、もう一方の向きには中央から広げる。
            let limitX = handle.x == 0 ? 2 * min(rect.midX, 1 - rect.midX) : roomX, limitY = handle.y == 0 ? 2 * min(rect.midY, 1 - rect.midY) : roomY
            let scale = min(1, limitX / width, limitY / height)
            width *= scale
            height *= scale
        }
        let x = handle.x == 0 ? rect.midX - width / 2 : handle.x < 0 ? anchor.x - width : anchor.x
        let y = handle.y == 0 ? rect.midY - height / 2 : handle.y < 0 ? anchor.y - height : anchor.y
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// 中心を保って拡大・縮小する。
    static func scale(_ rect: CGRect, by factor: Double) -> CGRect {
        let factor = min(max(factor, minimum / min(rect.width, rect.height)), 1 / max(rect.width, rect.height))
        let (width, height) = (rect.width * factor, rect.height * factor)
        return CGRect(x: min(max(0, rect.midX - width / 2), 1 - width), y: min(max(0, rect.midY - height / 2), 1 - height), width: width, height: height)
    }

    /// 今の枠の中心に、指定した比率でできるだけ大きく置く。
    static func fit(_ rect: CGRect, ratio: Double) -> CGRect {
        var (width, height) = (max(rect.width, rect.height * ratio), max(rect.height, rect.width / ratio))
        let scale = min(1, 1 / width, 1 / height)
        width *= scale
        height *= scale
        return CGRect(x: min(max(0, rect.midX - width / 2), 1 - width), y: min(max(0, rect.midY - height / 2), 1 - height), width: width, height: height)
    }
}
