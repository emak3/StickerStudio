import SwiftUI

/// ゆっくり流れる色の面。近い色の光が漂う。動きは画面の仕組みに任せ、1コマごとの処理をしない。
struct FlowingTone: UIViewRepresentable {
    let color: Color
    let isMoving: Bool

    func makeUIView(context: Context) -> FlowView { FlowView() }

    func updateUIView(_ view: FlowView, context: Context) {
        (view.color, view.isMoving) = (UIColor(color), isMoving)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: FlowView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }

    final class FlowView: UIView {
        /// 光の色のずれと、大きさと、通り道（面の大きさに対する割合）と、往復にかける秒数。
        private static let lights: [(hue: CGFloat, gain: CGFloat, size: CGFloat, path: [CGPoint], time: Double)] = [
            (0.05, 1.5, 1.5, [CGPoint(x: 0.1, y: 0.05), CGPoint(x: 0.75, y: 0.2), CGPoint(x: 0.35, y: 0.5)], 13),
            (-0.05, 1.32, 1.3, [CGPoint(x: 0.95, y: 0.4), CGPoint(x: 0.3, y: 0.3), CGPoint(x: 0.8, y: 0.0)], 17),
            (0.015, 0.72, 1.1, [CGPoint(x: 0.6, y: 0.7), CGPoint(x: 0.1, y: 0.45), CGPoint(x: 0.9, y: 0.6)], 21)]
        private let layers = lights.map { _ in CAGradientLayer() }
        private var size = CGSize.zero
        var color = UIColor.clear { didSet { if color != oldValue { paint() } } }
        var isMoving = false { didSet { if isMoving != oldValue { restart() } } }

        override init(frame: CGRect) {
            super.init(frame: frame)
            (clipsToBounds, isUserInteractionEnabled) = (true, false)
            for light in layers {
                (light.type, light.startPoint, light.endPoint) = (.radial, CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1))
                layer.addSublayer(light)
            }
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            restart()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != size else { return }
            size = bounds.size
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (light, plan) in zip(layers, Self.lights) {
                let side = max(size.width, size.height) * plan.size
                light.bounds = CGRect(x: 0, y: 0, width: side, height: side)
                light.position = place(plan.path[0])
            }
            CATransaction.commit()
            restart()
        }

        private func place(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * size.width, y: point.y * size.height) }

        private func paint() {
            backgroundColor = color
            var (hue, saturation, brightness, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
            for (light, plan) in zip(layers, Self.lights) {
                let tone = UIColor(hue: (hue + plan.hue + 1).truncatingRemainder(dividingBy: 1), saturation: saturation, brightness: min(1, brightness * plan.gain), alpha: 1)
                light.colors = [0.85, 0.45, 0].map { tone.withAlphaComponent($0).cgColor }
                light.locations = [0, 0.45, 1]
            }
        }

        private func restart() {
            for (light, plan) in zip(layers, Self.lights) {
                light.removeAnimation(forKey: "flow")
                guard isMoving, window != nil, size.width > 0 else { continue }
                let flow = CAKeyframeAnimation(keyPath: "position")
                flow.values = (plan.path + [plan.path[0]]).map { NSValue(cgPoint: place($0)) }
                (flow.calculationMode, flow.duration, flow.repeatCount, flow.isRemovedOnCompletion) = (.cubicPaced, plan.time, .infinity, false)
                // 時刻から決まる位置で始めるので、カードを広げても流れがつながる。
                flow.beginTime = light.convertTime(CACurrentMediaTime(), from: nil) - Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: plan.time)
                flow.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
                light.add(flow, forKey: "flow")
            }
        }
    }
}
