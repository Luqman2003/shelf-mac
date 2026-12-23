import SwiftUI

/// A drag that only starts sideways, so one going up or down is left to
/// scroll the page.
///
/// SwiftUI's own `DragGesture` takes every direction once it starts, and
/// a stack of covers is most of the Library's first screen: there was hardly
/// anywhere left to scroll from.
struct SidewaysPan: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let onMove: (_ across: CGFloat) -> Void
    /// How far it went, and how far it would have gone if left to coast.
    let onEnd: (_ across: CGFloat, _ flung: CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        // Two fingers on a trackpad, as well as a drag.
        pan.allowedScrollTypesMask = .continuous
        pan.delegate = context.coordinator
        pan.isEnabled = isEnabled
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        if pan.isEnabled != isEnabled { pan.isEnabled = isEnabled }
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let across = pan.translation(in: pan.view).x
        switch pan.state {
        case .began, .changed:
            onMove(across)
        case .ended:
            // A quarter of a second on, as `predictedEndTranslation` has it.
            onEnd(across, across + pan.velocity(in: pan.view).x / 4)
        case .cancelled, .failed:
            onEnd(0, 0)
        default:
            break
        }
    }
}
