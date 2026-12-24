import SwiftUI
import UIKit

/// 1本指のドラッグと2本指の操作を区別して受け取る。Apple Pencilのドラッグは1本指と同じ扱いになる。
struct GestureSurface: UIViewRepresentable {
    enum Phase { case began, changed, ended, cancelled }
    enum Event {
        case tap(CGPoint)
        case doubleTap(CGPoint)
        /// 長押し。このあと `menu` の項目を表示する。
        case longPress(CGPoint)
        /// `start` は指を置いた位置、`location` は今の位置。
        case drag(Phase, start: CGPoint, location: CGPoint)
        /// 前回からの移動量。
        case pan(Phase, CGPoint)
        /// 前回からの倍率と、2本の指の間の位置。
        case pinch(Phase, CGFloat, CGPoint)
        /// 前回からの角度（度）と、2本の指の間の位置。
        case rotate(Phase, Double, CGPoint)
    }

    /// 長押しした場所に出す項目。空なら何も出さない。
    var menu: () -> [UIMenuElement] = { [] }
    /// VoiceOverに伝える内容と操作。
    var spoken = Spoken()
    let onEvent: (Event) -> Void

    /// SwiftUIのaccessibilityElementでは、枠が後ろの背景の大きさになるため、ビューに直接持たせる。
    struct Spoken {
        var label = ""
        var value: String?
        /// 読み上げの枠。画像の見えている範囲に合わせる。
        var frame = CGRect.zero
        /// 上下のスワイプで、大きくする（true）か小さくする。
        var resize: ((Bool) -> Void)?
        var actions: [(name: String, perform: () -> Void)] = []
    }

    final class SpokenView: UIView {
        var spoken = Spoken() {
            didSet {
                isAccessibilityElement = true
                accessibilityLabel = spoken.label
                accessibilityValue = spoken.value
                accessibilityTraits = spoken.resize == nil ? .image : [.image, .adjustable]
                accessibilityCustomActions = spoken.actions.map { action in UIAccessibilityCustomAction(name: action.name) { _ in action.perform(); return true } }
            }
        }
        override var accessibilityFrame: CGRect {
            get { UIAccessibility.convertToScreenCoordinates(spoken.frame.intersection(bounds), in: self) }
            set {}
        }
        override func accessibilityIncrement() { spoken.resize?(true) }
        override func accessibilityDecrement() { spoken.resize?(false) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SpokenView {
        let view = SpokenView(), target = context.coordinator
        let drag = UIPanGestureRecognizer(target: target, action: #selector(Coordinator.drag))
        drag.maximumNumberOfTouches = 1
        let pan = UIPanGestureRecognizer(target: target, action: #selector(Coordinator.pan))
        pan.minimumNumberOfTouches = 2
        let double = UITapGestureRecognizer(target: target, action: #selector(Coordinator.doubleTap))
        double.numberOfTapsRequired = 2
        let recognizers = [drag, pan, double, UITapGestureRecognizer(target: target, action: #selector(Coordinator.tap)),
                           UIPinchGestureRecognizer(target: target, action: #selector(Coordinator.pinch)),
                           UIRotationGestureRecognizer(target: target, action: #selector(Coordinator.rotate))]
        let press = UILongPressGestureRecognizer(target: target, action: #selector(Coordinator.longPress))
        let interaction = UIEditMenuInteraction(delegate: target)
        view.addInteraction(interaction)
        target.interaction = interaction
        for recognizer in recognizers + [press] {
            recognizer.delegate = target
            view.addGestureRecognizer(recognizer)
        }
        target.simultaneous = [pan, recognizers[4], recognizers[5]]
        return view
    }

    func updateUIView(_ view: SpokenView, context: Context) {
        view.spoken = spoken
        context.coordinator.onEvent = onEvent
        context.coordinator.menu = menu
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate, @MainActor UIEditMenuInteractionDelegate {
        var onEvent: (Event) -> Void = { _ in }
        var menu: () -> [UIMenuElement] = { [] }
        weak var interaction: UIEditMenuInteraction?
        var simultaneous: [UIGestureRecognizer] = []
        private var start = CGPoint.zero

        private func phase(_ recognizer: UIGestureRecognizer) -> Phase? {
            switch recognizer.state {
            case .began: .began
            case .changed: .changed
            case .ended: .ended
            case .cancelled, .failed: .cancelled
            default: nil
            }
        }

        @objc func tap(_ recognizer: UITapGestureRecognizer) { onEvent(.tap(recognizer.location(in: recognizer.view))) }
        @objc func doubleTap(_ recognizer: UITapGestureRecognizer) { onEvent(.doubleTap(recognizer.location(in: recognizer.view))) }

        @objc func longPress(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began else { return }
            let point = recognizer.location(in: recognizer.view)
            onEvent(.longPress(point))
            guard !menu().isEmpty else { return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            interaction?.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: point))
        }

        func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]) -> UIMenu? {
            UIMenu(children: menu())
        }

        @objc func drag(_ recognizer: UIPanGestureRecognizer) {
            guard let phase = phase(recognizer) else { return }
            let location = recognizer.location(in: recognizer.view)
            if phase == .began { // 認識されるまでに動いた分を戻し、最初に触れた位置から始める。
                let moved = recognizer.translation(in: recognizer.view)
                start = CGPoint(x: location.x - moved.x, y: location.y - moved.y)
            }
            onEvent(.drag(phase, start: start, location: location))
        }

        @objc func pan(_ recognizer: UIPanGestureRecognizer) {
            guard let phase = phase(recognizer) else { return }
            onEvent(.pan(phase, recognizer.translation(in: recognizer.view)))
            recognizer.setTranslation(.zero, in: recognizer.view)
        }

        @objc func pinch(_ recognizer: UIPinchGestureRecognizer) {
            guard let phase = phase(recognizer) else { return }
            onEvent(.pinch(phase, recognizer.scale, recognizer.location(in: recognizer.view)))
            recognizer.scale = 1
        }

        @objc func rotate(_ recognizer: UIRotationGestureRecognizer) {
            guard let phase = phase(recognizer) else { return }
            onEvent(.rotate(phase, recognizer.rotation * 180 / .pi, recognizer.location(in: recognizer.view)))
            recognizer.rotation = 0
        }

        func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool {
            simultaneous.contains(a) && simultaneous.contains(b)
        }
    }
}
