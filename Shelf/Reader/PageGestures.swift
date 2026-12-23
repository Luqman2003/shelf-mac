import SwiftUI
import UIKit

/// What the pointer and the trackpad do on the page. The same for a book
/// and a comic.
@MainActor
struct PageGestures {
    enum Swipes: Equatable {
        /// Each swipe along this axis turns a page.
        case turn(Axis)
        /// The page scrolls. A swipe past the end of it is all that counts.
        case scroll
        /// The page is zoomed in, and a swipe moves around it.
        case ignore

        var turnsPages: Bool { if case .turn = self { true } else { false } }
    }

    let swipes: Swipes
    /// The way a click here turns the page, at the edges of it. Nil
    /// anywhere else, and where there is no page that way.
    let wayAtEdge: (CGPoint) -> ReadingWay?
    let turn: (ReadingWay) -> Void
    let swipe: (PageSwipes.Direction) -> Void
    /// A click anywhere but the edges.
    let click: () -> Void

    /// For a picture on its own, with no page to turn.
    static func none(click: @escaping () -> Void) -> PageGestures {
        PageGestures(swipes: .ignore, wayAtEdge: { _ in nil }, turn: { _ in }, swipe: { _ in }, click: click)
    }
}

/// Reads two-finger swipes, one turn for each.
///
/// Readium's own pages follow the fingers, but it stops listening while a
/// chapter loads and until the last page has settled, so some swipes did
/// nothing. This takes every swipe over the page, and holds back the scroll
/// views under it.
@MainActor
final class PageSwipes: NSObject, UIGestureRecognizerDelegate {
    enum Direction { case left, right, up, down }

    var gestures: () -> PageGestures? = { nil }

    private var hasTurned = false

    /// Which way a swipe goes, once it has gone far enough to count.
    ///
    /// A page turns early, while the fingers still move, or on a flick too
    /// short for that. Only the axis the pages turn along is measured, so
    /// fingers that drift do not spoil a swipe. A page that scrolls asks for
    /// more: there a swipe leaves the chapter.
    nonisolated static func direction(
        moved: CGPoint, velocity: CGPoint, hasEnded: Bool, swipes: PageGestures.Swipes
    ) -> Direction? {
        let sideways: Bool, isFar: Bool
        switch swipes {
        case .ignore: return nil
        case .scroll:
            sideways = abs(moved.x) > abs(moved.y)
            isFar = max(abs(moved.x), abs(moved.y)) >= 40
        case let .turn(axis):
            sideways = axis == .horizontal
            let (along, across, speed) = sideways ? (moved.x, moved.y, velocity.x) : (moved.y, moved.x, velocity.y)
            let isFlick = hasEnded && abs(along) >= 3 && speed * along > 0 && abs(speed) >= 150
            isFar = abs(along) > abs(across) && (abs(along) >= 14 || isFlick)
        }
        guard isFar else { return nil }
        return sideways ? (moved.x < 0 ? .left : .right) : (moved.y < 0 ? .up : .down)
    }

    func attach(to view: UIView) {
        let swipe = UIPanGestureRecognizer(target: self, action: #selector(swiped))
        swipe.allowedScrollTypesMask = .continuous
        // A mouse wheel turns nothing. Taken only so that the page does not
        // slide partway to the next one.
        let wheel = UIPanGestureRecognizer()
        wheel.allowedScrollTypesMask = .discrete
        for recognizer in [swipe, wheel] {
            recognizer.allowedTouchTypes = []
            recognizer.delegate = self
            view.addGestureRecognizer(recognizer)
        }
    }

    @objc private func swiped(_ swipe: UIPanGestureRecognizer) {
        if swipe.state == .began { hasTurned = false }
        guard !hasTurned, let direction = Self.direction(
            moved: swipe.translation(in: swipe.view),
            velocity: swipe.velocity(in: swipe.view),
            hasEnded: swipe.state == .ended,
            swipes: mode
        ) else { return }
        hasTurned = true
        gestures()?.swipe(direction)
    }

    private var mode: PageGestures.Swipes { gestures()?.swipes ?? .ignore }

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        let isWheel = (recognizer as? UIPanGestureRecognizer)?.allowedScrollTypesMask == .discrete
        return isWheel ? mode.turnsPages : mode != .ignore
    }

    func gestureRecognizer(_: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        mode.turnsPages && other is UIPanGestureRecognizer
    }

    func gestureRecognizer(
        _: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer
    ) -> Bool {
        mode == .scroll
    }
}

extension View {
    /// Lets a card in the middle of the page take swipes as the page does:
    /// it comes up under the pointer that was turning pages.
    func swipesLikePage(_ gestures: PageGestures) -> some View {
        overlay { SwipeLayer(gestures: gestures).accessibilityHidden(true) }
    }
}

private struct SwipeLayer: UIViewRepresentable {
    let gestures: PageGestures

    func makeUIView(context: Context) -> LayerView { LayerView() }
    func updateUIView(_ view: LayerView, context: Context) { view.swipes.gestures = { gestures } }

    final class LayerView: UIView {
        let swipes = PageSwipes()

        override init(frame: CGRect) {
            super.init(frame: frame)
            swipes.attach(to: self)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        /// Clicks go through to the card.
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            event?.type == .scroll ? super.hitTest(point, with: event) : nil
        }
    }
}
