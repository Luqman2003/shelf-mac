import ReadiumNavigator
import ReadiumShared
import SwiftUI
import WebKit

/// A handle on Readium's page, so SwiftUI can drive it.
///
/// `UIViewControllerRepresentable` gives the view controller to its
/// coordinator, not to the view, and the bars, the keyboard and the comments
/// all need to tell the page where to go.
@MainActor
final class ReaderController {
    weak var navigator: EPUBNavigatorViewController?

    /// The last thing the page on screen said about itself.
    var report: PageScript.Report?

    // MARK: Moving

    /// Turns to the next page, or the previous one, over the end of a
    /// chapter if need be. False when there is nowhere to go, which while
    /// scrolling is the end of the chapter.
    func turn(_ way: ReadingWay) async -> Bool {
        let isAnimated = !UIAccessibility.isReduceMotionEnabled
        if await run("shelfPage.turn(\(way == .forward ? 1 : -1), \(isAnimated))") as? Bool == true { return true }
        guard let navigator, !navigator.presentation.scroll else { return false }

        // Readium refuses to move while it loads the chapters around this
        // one, which it is still doing just after a chapter opens.
        for _ in 0 ..< 15 {
            if await go(way, animated: isAnimated) { return true }
            guard hasChapter(way) else { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    /// Readium's own step: the next chapter's first page, or the previous
    /// one's last.
    func go(_ way: ReadingWay, animated: Bool) async -> Bool {
        guard let navigator else { return false }
        let options = NavigatorGoOptions(animated: animated)
        let moved = way == .forward
            ? await navigator.goForward(options: options)
            : await navigator.goBackward(options: options)
        if moved { await readPage() }
        return moved
    }

    func scroll(by distance: CGFloat) async -> Bool {
        await run("shelfPage.scroll(\(Int(distance)), \(!UIAccessibility.isReduceMotionEnabled))") as? Bool ?? false
    }

    func go(to link: ReadiumShared.Link) async {
        _ = await navigator?.go(to: link)
        await readPage()
    }

    /// Goes to a passage. Scrolling, Readium puts it at the very top of the
    /// view, under the running title, so it is brought down from there.
    func go(to locator: Locator) async {
        _ = await navigator?.go(to: locator)
        if let navigator, navigator.presentation.scroll {
            _ = await scroll(by: -(PageLayout.textTop + 24))
        }
        await readPage()
    }

    /// Whether the book goes on past the chapter on screen.
    private func hasChapter(_ way: ReadingWay) -> Bool {
        guard let navigator else { return false }
        let order = navigator.publication.readingOrder
        let index = if let report {
            order.firstIndex { $0.href == report.href }
        } else {
            navigator.currentLocation.flatMap { here in
                order.firstIndex { $0.url().isEquivalentTo(here.href.removingFragment()) }
            }
        }
        guard let index else { return false }
        return order.indices.contains(way == .forward ? index + 1 : index - 1)
    }

    /// Asks the page on screen where it is, and to keep its place from now on.
    func readPage() async {
        _ = await run("shelfPage.read()")
    }

    @discardableResult
    private func run(_ script: String) async -> Any? {
        guard case let .success(value) = await navigator?.evaluateJavaScript(script) else { return nil }
        return value
    }

    func isOnScreen(_ web: WKWebView) -> Bool {
        guard let page = navigator?.view, web.window != nil else { return false }
        return web.convert(web.bounds, to: page).contains(CGPoint(x: page.bounds.midX, y: page.bounds.midY))
    }

    /// Copying needs the page to have the keyboard, and so does showing what
    /// is selected.
    func giveKeysToPage() {
        func web(in view: UIView) -> WKWebView? {
            if let web = view as? WKWebView { return isOnScreen(web) ? web : nil }
            return view.subviews.lazy.compactMap(web).first
        }
        if let page = navigator?.view { _ = web(in: page)?.becomeFirstResponder() }
    }

    // MARK: How it looks

    func apply(_ preferences: EPUBPreferences) {
        navigator?.submitPreferences(preferences)
    }

    /// Returns once the page is showing the background `hex`.
    ///
    /// Readium sends the page its colors in a task of its own and does not
    /// say when they have landed, so the page is asked what it is painting.
    /// Bounded, so that a page that never answers does not hold the bars in
    /// the old colors.
    func settle(toBackground hex: String, timeout: Duration = .milliseconds(600)) async {
        let script = "document.documentElement.style.getPropertyValue('--USER__backgroundColor').trim().toLowerCase()"
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline, !Task.isCancelled {
            if let painted = await run(script) as? String,
               painted.replacingOccurrences(of: " ", with: "") == hex.lowercased() { return }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    // MARK: Comments

    /// The groups of marks Readium keeps apart.
    private enum Marks {
        /// Passages people have commented on.
        static let comments = "club"
        /// The passage a comment is being written about.
        static let draft = "offer"
    }

    /// The words selected, and where they are in the page view.
    var selection: Selection? { navigator?.currentSelection }

    /// Around the words selected, in the page area.
    var selectionBox: CGRect? {
        guard let page = navigator?.view, let frame = selection?.frame else { return nil }
        return page.convert(frame, to: page.superview)
    }

    func clearSelection() { navigator?.clearSelection() }

    /// Marks the passage a comment is about to go on, or nothing.
    func mark(_ locator: Locator?, tint: UIColor) {
        let mark = locator.map {
            Decoration(id: Marks.draft, locator: $0, style: .highlight(tint: tint, isActive: true))
        }
        navigator?.apply(decorations: mark.map { [$0] } ?? [], in: Marks.draft)
    }

    /// Draws the marks on commented passages, in place of those there were.
    func apply(decorations: [Decoration]) {
        navigator?.apply(decorations: decorations, in: Marks.comments)
    }

    /// Calls back when a commented passage is clicked.
    func observeHighlightClicks(_ handler: @escaping (Decoration.Id) -> Void) {
        navigator?.observeDecorationInteractions(inGroup: Marks.comments) { event in
            handler(event.decoration.id)
        }
    }

    /// The commented passages with any of their words on the page now.
    ///
    /// Asked of the page. Working it out from how far through the book each
    /// one is can be a page out, and then the panel would say nobody has
    /// commented beside a highlight in plain sight.
    func markedPassagesOnPage() async -> Set<String> {
        Set(await run("shelfPage.marksShowing('\(Marks.comments)')") as? [String] ?? [])
    }

    /// Whether the passage being commented on is still on the page.
    func isDraftOnPage() async -> Bool {
        (await run("shelfPage.marksShowing('\(Marks.draft)')") as? [String])?.isEmpty == false
    }

    /// Keeps a passage on the page when the comments panel takes part of its
    /// room: a thread's, or the one being commented on.
    func hold(thread: String?) async {
        let mark = thread.map { "'\(Marks.comments)', '\($0)'" } ?? "'\(Marks.draft)', '\(Marks.draft)'"
        // A new mark takes Readium a moment to draw.
        for _ in 0 ..< 5 {
            if await run("shelfPage.hold(\(mark))") as? Bool == true { return }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    func firstParagraphOnPage() async -> Locator? {
        await navigator?.firstVisibleElementLocator()
    }
}
