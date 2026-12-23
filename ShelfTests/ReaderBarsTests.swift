import Testing
@testable import Shelf

/// When the bars over the page come and go, and what a comment being
/// written holds back.
@MainActor
struct ReaderBarsTests {
    private let bars = ReaderBars(delay: .milliseconds(40))

    private func wait() async throws { try await Task.sleep(for: .milliseconds(200)) }

    @Test func theyGoOnceTheBookHasOpened() async throws {
        bars.reveal()
        #expect(bars.isShown)
        try await wait()
        #expect(!bars.isShown)
    }

    @Test func thePointerBringsThemOnlyNearTheTopAndBottom() {
        bars.turnedPage()
        bars.pointerMoved(toY: 400, in: 800)
        #expect(!bars.isShown)
        bars.pointerMoved(toY: 790, in: 800)
        #expect(bars.isShown)
    }

    @Test func aClickKeepsThemUntilThePageTurns() async throws {
        bars.turnedPage()
        bars.clicked()
        bars.pointerMoved(toY: 400, in: 800)
        try await wait()
        #expect(bars.isShown)
        bars.turnedPage()
        #expect(!bars.isShown)
    }

    @Test func anOpenCardHoldsThem() async throws {
        bars.isHeld = true
        bars.turnedPage()
        try await wait()
        #expect(bars.isShown)
        bars.isHeld = false
        try await wait()
        #expect(!bars.isShown)
    }

    /// The comments panel follows the page only while this is empty.
    @Test func aDraftIsSomethingToLose() {
        let draft = CommentDraft()
        #expect(draft.isEmpty)
        draft.text = " \n"
        #expect(draft.isEmpty)
        draft.text = "Curious."
        #expect(!draft.isEmpty)
        draft.clear()
        draft.edit = .init(id: "1", original: "Curious.", text: "Curious.")
        #expect(draft.isEmpty)
        draft.edit?.text = "Curiouser."
        #expect(!draft.isEmpty)
    }
}
