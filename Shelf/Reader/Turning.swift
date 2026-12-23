import SwiftUI

/// Forward or back through a book, whichever side of the page that is.
enum ReadingWay {
    case forward, back

    /// The way an arrow key, a swipe or a click at the page's edge goes. In
    /// a book read right to left, the next page is on the left.
    init(toward side: HorizontalEdge, rightToLeft: Bool) {
        self = (side == .trailing) == rightToLeft ? .back : .forward
    }

    /// The side of the page this way is on.
    func side(rightToLeft: Bool) -> HorizontalEdge {
        (self == .forward) == rightToLeft ? .leading : .trailing
    }
}

/// Turns pages one at a time.
///
/// Each turn waits for the one before it, so a held arrow goes page by page
/// and never skips one. Only one more may wait: the pages stop with the key.
@MainActor
final class PageTurns {
    /// About as long as a page takes to slide.
    static let pace = Duration.milliseconds(240)

    /// Longer than the gap between the repeats of a held key, the first
    /// one included.
    private static let pause: TimeInterval = 0.5

    private var last: Task<Void, Never>?
    private var waiting = 0
    private var askedAt = Date.distantPast

    /// Whether this is a fresh press rather than one more from a held key.
    /// Holding an arrow stops at the end of a chapter; pressing again goes on.
    func isFresh(at now: Date = Date()) -> Bool {
        defer { askedAt = now }
        return now.timeIntervalSince(askedAt) > Self.pause
    }

    func add(_ turn: @escaping () async -> Void) {
        guard waiting < 2 else { return }
        waiting += 1
        last = Task { [last] in
            await last?.value
            await turn()
            try? await Task.sleep(for: Self.pace)
            waiting -= 1
        }
    }
}
