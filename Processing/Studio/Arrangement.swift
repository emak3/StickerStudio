import CoreGraphics
import Foundation

/// 指で並べるときの、角度の吸い付き。
enum Arrangement {
    /// 吸い付いた角度。45度ごとは強く、15度ごとは弱く引き寄せる。近くになければnil。
    static func snappedAngle(_ degrees: Double) -> Double? {
        for (step, reach) in [(45.0, 5.0), (15, 2)] {
            let nearest = (degrees / step).rounded() * step
            if abs(degrees - nearest) <= reach { return nearest }
        }
        return nil
    }
}
