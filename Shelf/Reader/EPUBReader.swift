@_spi(ExperimentalTargetElement) import ReadiumNavigator
import ReadiumShared
import SwiftUI
import UIKit
import WebKit

/// Hosts Readium's `EPUBNavigatorViewController` in SwiftUI.
///
/// The page is the book's own HTML in a web view, so the app's color tokens
/// do not reach it: Readium is given the page's colors, and everything else
/// about how it looks, in `preferences`.
struct EPUBReader: UIViewControllerRepresentable {
    let publication: Publication
    /// Keeps the pages to what is in the book; see `UntrustedBook`.
    let offlineRules: WKContentRuleList
    let initialLocation: Locator?
    let preferences: EPUBPreferences
    let layout: PageLayout
    /// Whether a group is reading this edition. Without one there is nobody
    /// to comment to, and no Comment in the menu.
    let canComment: Bool
    let controller: ReaderController
    let gestures: PageGestures
    /// Readium's word on where you are, which is what is saved.
    let onLocationChange: (Locator) -> Void
    /// The page's own word, which comes sooner.
    let onReport: (PageScript.Report) -> Void
    /// A picture in the text was double-clicked.
    let onImage: (BookImage) -> Void
    /// Comment was picked in the selection menu.
    let onComment: (Locator) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(reader: self) }

    func makeUIViewController(context: Context) -> UIViewController {
        do {
            let navigator = try EPUBNavigatorViewController(
                publication: publication,
                initialLocation: initialLocation,
                config: .init(
                    preferences: preferences,
                    // Ours beside the system's Copy, Look Up and Translate.
                    editingActions: EditingAction.defaultActions + [commentEditingAction],
                    // A scrolling chapter goes on to the next from the card
                    // at its end, never by a sideways swipe.
                    disablePageTurnsWhileScrolling: true,
                    decorationTemplates: PageStyles.templates(),
                    // The page cannot see a bundled font otherwise.
                    fontFamilyDeclarations: ReaderFont.declarations()
                )
            )
            let coordinator = context.coordinator
            navigator.delegate = coordinator
            navigator.addObserver(PressObserver { [weak coordinator] in coordinator?.pressed($0) })
            controller.navigator = navigator

            let host = ReaderHostController(navigator: navigator)
            // What a selection is drawn in.
            host.view.tintColor = UIColor(rgb: Accent.fill)
            host.pageWidth = layout.bookWidth
            host.coordinator = coordinator
            host.swipes.gestures = { [weak coordinator] in coordinator?.reader.gestures }
            coordinator.host = host
            return host
        } catch {
            onError(error.localizedDescription)
            return UIViewController()
        }
    }

    func updateUIViewController(_: UIViewController, context: Context) {
        let coordinator = context.coordinator
        let old = coordinator.reader
        coordinator.reader = self
        coordinator.host?.pageWidth = layout.bookWidth
        if old.preferences != preferences { controller.apply(preferences) }
        // Readium asks for the insets again when the safe area changes, and
        // has no other way to be told.
        if old.layout.insets != layout.insets {
            coordinator.host?.navigator.additionalSafeAreaInsets = layout.insets
        }
    }

    @MainActor
    final class Coordinator: NSObject, EPUBNavigatorDelegate {
        /// The latest, so that every callback is the current one.
        var reader: EPUBReader
        weak var host: ReaderHostController?

        /// The picture under the pointer when it was last pressed.
        private var pressedImage: BookImage?
        /// False when the press only cleared a selection.
        private var isPlainPress = true
        /// A click waiting to see whether it is the first of two.
        private var pendingClick: Task<Void, Never>?
        private var doubleClickedAt = Date.distantPast

        init(reader: EPUBReader) {
            self.reader = reader
        }

        // MARK: Clicks

        /// Readium's own observer for clicks on pictures cannot be held
        /// back, so what is under each press is kept for the double-click,
        /// which is only told where it was.
        fileprivate func pressed(_ event: PointerEvent) {
            switch event.phase {
            case .down:
                isPlainPress = true
                pressedImage = event.targetElement.flatMap(BookImage.init)
            // How Readium reports a press while words are selected.
            case .cancel:
                isPlainPress = false
                pressedImage = nil
            default: break
            }
        }

        /// Readium keeps clicks on links and on commented passages to
        /// itself; every other click on its page comes here.
        func navigator(_ navigator: VisualNavigator, didTapAt point: CGPoint) {
            guard isPlainPress, let host, let page = self.host?.navigator.view else { return }
            clicked(at: host.view.convert(point, from: page))
        }

        /// At the page's edge a click turns it at once. Anywhere else it
        /// waits, so that a double-click does not flash the bars.
        func clicked(at point: CGPoint) {
            guard Date().timeIntervalSince(doubleClickedAt) > 0.4 else { return }
            if let way = reader.gestures.wayAtEdge(point) {
                reader.gestures.turn(way)
                return
            }
            pendingClick?.cancel()
            pendingClick = Task {
                try? await Task.sleep(for: .milliseconds(280))
                guard !Task.isCancelled else { return }
                reader.gestures.click()
            }
        }

        func doubleClicked() {
            pendingClick?.cancel()
            doubleClickedAt = Date()
            // A fixed-layout book's pages are pictures edge to edge, not
            // pictures in a text.
            if let pressedImage, reader.publication.metadata.layout != .fixed { reader.onImage(pressedImage) }
        }

        // MARK: The page

        /// These go into each chapter as it loads, before Readium lays it
        /// out, so nothing they change moves a line under you.
        func navigator(
            _: EPUBNavigatorViewController,
            setupUserScripts userContentController: WKUserContentController
        ) {
            userContentController.add(reader.offlineRules)
            userContentController.add(PageListener(self), name: PageScript.messages)
            let rules = PageStyles.rules(for: reader.publication, insets: reader.layout.insets)
            for source in [rules, PageStyles.chapterOpening, PageStyles.chapterEnding, PageStyles.lonePicture, PageScript.source] {
                userContentController.addUserScript(WKUserScript(
                    source: source,
                    injectionTime: .atDocumentEnd,
                    forMainFrameOnly: true
                ))
            }
            // The chapter's view goes in right after this, with the shade on.
            Task { host?.navigator.view.hideTopEdgeEffect() }
        }

        /// The chapters either side are loaded too, and speak up when they
        /// are laid out: only the one on screen counts.
        fileprivate func heard(_ message: WKScriptMessage) {
            // The shade comes back with a chapter that loads after the last layout.
            host?.navigator.view.hideTopEdgeEffect()
            guard let web = message.webView, reader.controller.isOnScreen(web),
                  let report = PageScript.Report(message.body)
            else { return }
            reader.controller.report = report
            reader.onReport(report)
        }

        func navigator(_: Navigator, locationDidChange locator: Locator) {
            reader.onLocationChange(locator)
            Task { await reader.controller.readPage() }
        }

        func navigatorContentInset(_: VisualNavigator) -> UIEdgeInsets? {
            reader.publication.metadata.layout == .fixed ? .zero : reader.layout.insets
        }

        func navigator(
            _: SelectableNavigator,
            canPerformAction action: EditingAction,
            for _: Selection
        ) -> Bool {
            action == commentEditingAction ? reader.canComment : true
        }

        func navigator(_: Navigator, presentExternalURL url: URL) {
            let sinceClick = host?.clickedAt.map { Date().timeIntervalSince($0) }
            // VoiceOver follows a link without a click to see.
            guard UntrustedBook.opens(url, sinceClick: UIAccessibility.isVoiceOverRunning ? 0 : sinceClick) else { return }
            // One click, one link.
            host?.clickedAt = nil
            UIApplication.shared.open(url)
        }

        func navigator(_: Navigator, presentError error: NavigatorError) {
            reader.onError(error.localizedDescription)
        }
    }
}

/// Hears every press as it starts, and claims none of them.
private final class PressObserver: InputObserving {
    private let onPress: @MainActor (PointerEvent) -> Void

    init(onPress: @escaping @MainActor (PointerEvent) -> Void) {
        self.onPress = onPress
    }

    func didReceive(_ event: PointerEvent) async -> Bool {
        await onPress(event)
        return false
    }

    func didReceive(_: KeyEvent) async -> Bool { false }
}

/// WebKit keeps whoever listens to a page for as long as the page lives, so
/// it is given this in place of the coordinator.
private final class PageListener: NSObject, WKScriptMessageHandler {
    private weak var coordinator: EPUBReader.Coordinator?

    init(_ coordinator: EPUBReader.Coordinator) {
        self.coordinator = coordinator
    }

    func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
        coordinator?.heard(message)
    }
}
