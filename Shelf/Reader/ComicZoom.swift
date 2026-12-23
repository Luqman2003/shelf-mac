import SwiftUI
import UIKit

/// Zooms whichever page is on screen, for ⌘+, ⌘− and ⌘0.
@MainActor
final class PageZoom {
    fileprivate weak var view: UIScrollView?

    func zoom(larger: Bool) {
        guard let view else { return }
        view.setZoomScale(view.zoomScale * (larger ? 1.5 : 1 / 1.5), animated: true)
    }

    func reset() { view?.setZoomScale(1, animated: false) }
}

/// Zooming, for a comic's page and a picture opened from a book.
///
/// SwiftUI has no zooming scroll view, so the content is hosted in a
/// `UIScrollView`: pinch, or double-click to zoom in on a point and again to
/// zoom out. While zoomed in, two fingers or a drag move around it. Zoomed
/// out, the content is exactly the view's own size and does not scroll, and
/// swipes and clicks do what `gestures` says.
struct Zoomable<Content: View>: UIViewRepresentable {
    var maxScale: CGFloat = 4
    /// Where a double-click lands.
    var doubleClickScale: CGFloat = 2.5
    /// Whether this is the page on screen, not one waiting beside it.
    var isActive = true
    let zoom: PageZoom
    let gestures: PageGestures
    @ViewBuilder let content: Content

    func makeCoordinator() -> Coordinator {
        Coordinator(host: UIHostingController(rootView: content), gestures: gestures, doubleClickScale: doubleClickScale)
    }

    func makeUIView(context: Context) -> ZoomScrollView {
        let view = ZoomScrollView()
        let coordinator = context.coordinator
        let hosted = coordinator.host.view!
        hosted.backgroundColor = .clear
        coordinator.host.safeAreaRegions = []

        view.addSubview(hosted)
        view.zoomed = hosted
        view.delegate = coordinator
        view.minimumZoomScale = 1
        view.maximumZoomScale = maxScale
        view.showsHorizontalScrollIndicator = false
        view.showsVerticalScrollIndicator = false
        view.contentInsetAdjustmentBehavior = .never
        view.backgroundColor = .clear
        // The system's shade under the title bar would lie on the picture.
        view.topEdgeEffect.isHidden = true
        coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ view: ZoomScrollView, context: Context) {
        context.coordinator.host.rootView = content
        context.coordinator.gestures = gestures
        if isActive {
            zoom.view = view
        } else if view.zoomScale > 1 {
            view.setZoomScale(1, animated: false)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        let host: UIHostingController<Content>
        var gestures: PageGestures

        private let doubleClickScale: CGFloat
        private let swipes = PageSwipes()
        private let edgeClick = UITapGestureRecognizer()
        private let drag = UIPanGestureRecognizer()

        init(host: UIHostingController<Content>, gestures: PageGestures, doubleClickScale: CGFloat) {
            self.host = host
            self.gestures = gestures
            self.doubleClickScale = doubleClickScale
        }

        func attach(to view: ZoomScrollView) {
            swipes.gestures = { [weak self, weak view] in
                view?.isZoomedIn == false ? self?.gestures : nil
            }
            swipes.attach(to: view)

            let double = UITapGestureRecognizer(target: self, action: #selector(doubleClicked))
            double.numberOfTapsRequired = 2
            let single = UITapGestureRecognizer(target: self, action: #selector(clicked))
            single.require(toFail: double)
            edgeClick.addTarget(self, action: #selector(clickedEdge))
            drag.addTarget(self, action: #selector(dragged))
            drag.allowedScrollTypesMask = []
            for recognizer in [double, single, edgeClick, drag] {
                recognizer.delegate = self
                view.addGestureRecognizer(recognizer)
            }
        }

        func viewForZooming(in _: UIScrollView) -> UIView? { host.view }

        @objc private func clicked() { gestures.click() }

        @objc private func clickedEdge(_ click: UITapGestureRecognizer) {
            if let way = way(at: click.location(in: click.view?.superview)) { gestures.turn(way) }
        }

        @objc private func dragged(_ drag: UIPanGestureRecognizer) {
            guard let view = drag.view as? UIScrollView else { return }
            let moved = drag.translation(in: view)
            drag.setTranslation(.zero, in: view)
            view.contentOffset = CGPoint(
                x: min(max(view.contentOffset.x - moved.x, 0), view.contentSize.width - view.bounds.width),
                y: min(max(view.contentOffset.y - moved.y, 0), view.contentSize.height - view.bounds.height)
            )
        }

        @objc private func doubleClicked(_ click: UITapGestureRecognizer) {
            guard let view = click.view as? ZoomScrollView else { return }
            if view.isZoomedIn {
                view.setZoomScale(1, animated: true)
                return
            }
            // `zoom(to:)` takes a rect in the zoomed view's own points:
            // the part of it that should fill the screen afterwards.
            let point = click.location(in: host.view)
            let size = CGSize(
                width: view.bounds.width / doubleClickScale,
                height: view.bounds.height / doubleClickScale
            )
            view.zoom(
                to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height),
                animated: true
            )
        }

        private func way(at point: CGPoint) -> ReadingWay? { gestures.wayAtEdge(point) }

        /// A click at the edge turns the page at once, so it is kept from
        /// the two that wait to see whether a click is double.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let view = recognizer.view as? ZoomScrollView else { return true }
            if recognizer === drag { return view.isZoomedIn }
            let isAtEdge = !view.isZoomedIn && way(at: touch.location(in: view.superview)) != nil
            return (recognizer === edgeClick) == isAtEdge
        }
    }
}

/// Keeps the hosted content the size of the view while it is not zoomed,
/// which is what stops it scrolling when it should not.
final class ZoomScrollView: UIScrollView {
    weak var zoomed: UIView?

    var isZoomedIn: Bool { zoomScale > 1.01 }

    /// Two fingers landing on the strip start its scroll first, and a
    /// gesture that has begun normally shuts out every other. A scroll view
    /// is its own pinch's delegate, so this is the place to say the two may
    /// run together.
    @objc func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === pinchGestureRecognizer || other === pinchGestureRecognizer
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let zoomed, zoomScale <= 1.0001, zoomed.frame.size != bounds.size else { return }
        zoomed.frame = CGRect(origin: .zero, size: bounds.size)
        contentSize = bounds.size
    }
}
