import SwiftUI

/// When the bars over the page show.
///
/// They come with the pointer near the top or bottom and go once it has
/// been still for a moment, or a page turns. A click on the page brings
/// them to stay, until the next click or page turn.
@MainActor
@Observable
final class ReaderBars {
    nonisolated static let delay = Duration.seconds(2.5)
    /// How near the top or bottom the pointer brings them.
    static let reach: CGFloat = 72

    private(set) var isShown = true

    /// Something needs them where they are: the pointer or the keyboard is
    /// on one, a card is open, or VoiceOver is on.
    var isHeld = false {
        didSet {
            guard isHeld != oldValue else { return }
            if isHeld { show() } else { hideSoon() }
        }
    }

    @ObservationIgnored private let delay: Duration
    @ObservationIgnored private var hiding: Task<Void, Never>?
    @ObservationIgnored private var isPinned = false

    init(delay: Duration = ReaderBars.delay) {
        self.delay = delay
    }

    /// The book has opened, or something else worth showing them for.
    func reveal() {
        show()
        hideSoon()
    }

    func clicked() {
        isPinned = !isShown
        if isShown { hide() } else { show() }
    }

    func turnedPage() {
        isPinned = false
        hide()
    }

    func pointerMoved(toY y: CGFloat, in height: CGFloat) {
        if y < Self.reach || y > height - Self.reach { show() }
        if isShown { hideSoon() }
    }

    private func show() {
        hiding?.cancel()
        if !isShown { isShown = true }
    }

    private func hide() {
        hiding?.cancel()
        if !isHeld, isShown { isShown = false }
    }

    private func hideSoon() {
        hiding?.cancel()
        guard !isPinned, !isHeld else { return }
        hiding = Task { [delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            hide()
        }
    }
}
