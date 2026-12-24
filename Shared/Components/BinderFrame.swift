import CoreGraphics

/// 開いた手帳の寸法。左右のページは、リングの軸をはさんで対称に置く。どの画面の手帳もこれで決める。
struct BinderFrame: Equatable {
    /// `rim` は表紙が紙より大きい分。`gap` は軸から紙まで。`punch` は紙の端から穴の中心まで。`binding` は紙の端から中身まで。
    static let rim: CGFloat = 6, gap: CGFloat = 7, punch: CGFloat = 9, binding: CGFloat = 28
    /// 縦向きの画面での、左端から軸まで。左のページは画面の端で切れて見える。
    static let croppedAxis: CGFloat = 26

    /// 紙と表紙が回る軸。リングの中心を通る。
    let axis: CGFloat
    /// 右半分の表紙。
    let right: CGRect

    var left: CGRect { mirrored(right) }
    /// 右のページ。
    var leaf: CGRect { CGRect(x: axis + Self.gap, y: right.minY + Self.rim, width: max(1, right.width - Self.gap - Self.rim), height: max(1, right.height - Self.rim * 2)) }
    var leftLeaf: CGRect { mirrored(leaf) }
    var ringRadius: CGFloat { Self.gap + Self.punch }
    /// リングの高さ。紙の上端から測る。
    var rings: [CGFloat] {
        let count = max(4, Int(leaf.height / 92)), pitch = leaf.height / CGFloat(count)
        return (0..<count).map { pitch * (CGFloat($0) + 0.5) }
    }

    init(axis: CGFloat, top: CGFloat, half: CGSize) {
        self.axis = axis
        right = CGRect(x: axis, y: top, width: max(1, half.width), height: max(1, half.height))
    }

    private func mirrored(_ rect: CGRect) -> CGRect { CGRect(x: 2 * axis - rect.maxX, y: rect.minY, width: rect.width, height: rect.height) }
}
