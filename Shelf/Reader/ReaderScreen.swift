import SwiftUI

/// The reader, as everything else in the app opens it.
///
/// A frame around `BookReader` whose only job is to swap the book inside
/// it: the card at the end of a manga chapter opens the next one in place.
/// Each chapter gets a fresh `BookReader` (`.id` throws the old one away),
/// so nothing from the chapter being left can leak into the next.
struct ReaderScreen: View {
    let work: Work
    /// Opened from Activity, at someone's comment.
    var visit: ReaderVisit?
    /// Opened from a group's comments button, to step through them.
    var tour = false

    @State private var opened: (work: Work, entry: BookReader.Entry)?

    var body: some View {
        let current = opened ?? (work, .saved)
        // A visit is to the book it was opened on. A chapter opened after it
        // is ordinary reading again.
        BookReader(work: current.work, entry: current.entry, visit: opened == nil ? visit : nil, tour: tour) { next, entry in
            withAnimation(.easeInOut(duration: 0.22)) { opened = (next, entry) }
        }
        .id(current.work.id)
        .transition(.opacity)
        .menuLayer()
        .onAppear { ReaderPresence.shared.opened() }
        .onDisappear { ReaderPresence.shared.closed() }
    }
}

/// A book opened at someone's comment, from Activity, rather than where you
/// left it.
///
/// A visit is a look, not a move: your place is not written while you are
/// there, so the book still opens where you were, and the group still sees
/// how far you have read rather than how far a reply took you. "Return to"
/// goes back and carries on from there.
struct ReaderVisit: Hashable {
    let anchor: PassageAnchor
    /// The comment to mark in the open passage.
    let commentID: String?
}

/// Whether a reader is on screen.
///
/// The app's root rebuilds everything under it when the theme changes, so
/// that no color resolved against the old one survives. The reader is
/// presented from inside that tree, so a page picked with "Match app theme"
/// on would close the book it was picked in. The root asks this, and holds
/// the rebuild until the reader has gone.
@MainActor @Observable
final class ReaderPresence {
    static let shared = ReaderPresence()

    private var count = 0

    /// Whether the page is a light or a dark one, for the title bar over it.
    var pageScheme: ColorScheme?

    var isOpen: Bool { count > 0 }

    private init() {
        // Closing the window takes the reader with it and never tells its
        // views, which would keep notifications quiet until the app quits.
        NotificationCenter.default.addObserver(
            forName: UIScene.didDisconnectNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { ReaderPresence.shared.count = 0 }
        }
    }

    func opened() { count += 1 }
    func closed() { count = max(count - 1, 0) }
}
