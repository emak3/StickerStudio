import SwiftUI
import Testing
@testable import UniversalStickerManager

@MainActor @Suite struct OpticalIconTests {
    private func image(_ size: CGSize = CGSize(width: 60, height: 60), _ draw: @escaping (CGContext) -> Void) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { draw($0.cgContext) }
    }

    @Test func symmetricShapesStayCentered() throws {
        let square = try #require(OpticalCenter.measure(image { $0.fill(CGRect(x: 10, y: 10, width: 40, height: 40)) }))
        #expect(abs(square.width) < 0.01 && abs(square.height) < 0.01)
        #expect(OpticalCenter.measure(image { _ in }) == nil) // 何も描かれていない。
        for symbol in ["gearshape", "stop.fill", "face.smiling"] { #expect(OpticalCenter.shift(of: symbol) == .zero) }
    }

    /// 重い側と反対へ、上限の範囲で動かす。
    @Test func movesAgainstTheVisualWeight() throws {
        let heavyBottom = try #require(OpticalCenter.measure(image {
            $0.fill(CGRect(x: 28, y: 0, width: 4, height: 30)); $0.fill(CGRect(x: 5, y: 30, width: 50, height: 30))
        }))
        #expect(heavyBottom.height > 0.05 && abs(heavyBottom.width) < 0.01)
        #expect(OpticalCenter.shift(of: "play.fill").width > 0) // 左が重い三角形は、右へ。
        #expect(OpticalCenter.shift(of: "folder.badge.plus").width < 0) // 右に張り出したバッジの分、左へ。
        #expect(OpticalCenter.shift(of: "lock.fill").height < 0) // 下が重い錠前は、上へ。
        #expect(OpticalCenter.shift(of: "line.3.horizontal.decrease").height > 0) // 上が重い線は、下へ。
        for symbol in ["square.and.arrow.down", "rotate.right", "folder.badge.plus"] {
            let shift = OpticalCenter.shift(of: symbol)
            #expect(max(abs(shift.width), abs(shift.height)) <= OpticalCenter.limit)
        }
        #expect(OpticalCenter.shift(of: "存在しない名前") == .zero)
    }
}
