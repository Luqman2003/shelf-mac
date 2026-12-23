import CoreGraphics
import Foundation
import ReadiumShared
import Testing
@testable import Shelf

/// How many pages show, which way the keys go, and what is at a chapter's
/// end.
@MainActor
struct ReaderTurningTests {
    @Test func twoPagesOnlyWhereTheyFit() {
        func isTwoPages(_ width: CGFloat, wanted: Bool = true) -> Bool {
            PageLayout(area: CGSize(width: width, height: 800), margins: .normal, wantsTwoPages: wanted).isTwoPages
        }
        #expect(isTwoPages(1100))
        #expect(!isTwoPages(1099))
        #expect(!isTwoPages(1700, wanted: false))
        // The comments panel takes its room from the page.
        #expect(!isTwoPages(1200 - 380))
    }

    @Test(arguments: [1100, 1200, 1700, 2560] as [CGFloat])
    func twoPagesLeaveTheMarginsFree(width: CGFloat) {
        for margins in PageMargins.allCases {
            let layout = PageLayout(area: CGSize(width: width, height: 800), margins: margins, wantsTwoPages: true)
            let outerMargin = (width - layout.bookWidth + PageLayout.gap) / 2
            #expect(outerMargin >= PageLayout.edge)
        }
    }

    @Test func aComicsCoverStandsAlone() {
        #expect(ComicSpreads(count: 6, isPaired: true).spreads == [[0], [1, 2], [3, 4], [5]])
        #expect(ComicSpreads(count: 3, isPaired: false).spreads == [[0], [1], [2]])
    }

    @Test func aWidePageTakesTheScreen() {
        let spreads = ComicSpreads(count: 7, isPaired: true, wide: [2])
        #expect(spreads.spreads == [[0], [1], [2], [3, 4], [5, 6]])
        #expect(spreads.index(of: 4) == 3)
    }

    @Test func aStripIsReadAtItsFootHoweverShortTheLastPage() {
        let pager = ComicPager()
        pager.isStrip = true
        pager.open(count: 5, at: 3)
        pager.scrolled = .init(offset: 900, room: 1000, height: 800)
        #expect(pager.progress == 0.75)
        pager.scrolled = .init(offset: 1000, room: 1000, height: 800)
        #expect(pager.showing == [3, 4])
        #expect(pager.progress == 1)
    }

    @Test func theFirstTurnInAChapterIsAMove() throws {
        let locator = try Locator(href: #require(AnyURL(string: "two.xhtml")), mediaType: .xhtml)
        func report(_ href: String, moves: Int) -> PageScript.Report? {
            PageScript.Report(["href": href, "moves": moves])
        }
        // Readium names the new chapter before its page has said anything.
        let arrived = BookReader.Move(to: locator, report: report("one.xhtml", moves: 1))
        let turned = BookReader.Move(to: locator, report: report("two.xhtml", moves: 1))
        #expect(arrived != turned)
        #expect(arrived == BookReader.Move(to: locator, report: report("two.xhtml", moves: 0)))
    }

    @Test func aBooksOwnScriptCannotSendNumbersTheReaderTripsOver() throws {
        let report = try #require(PageScript.Report([
            "href": "one.xhtml", "page": Int.max, "pages": 0, "fraction": Double.infinity,
        ]))
        #expect(report.pages == 1)
        #expect(report.page == 0)
        #expect(report.fraction == 0)
    }

    @Test func theNextPageIsOnTheLeftInARightToLeftBook() {
        #expect(ReadingWay(toward: .trailing, rightToLeft: false) == .forward)
        #expect(ReadingWay(toward: .leading, rightToLeft: true) == .forward)
        #expect(ReadingWay(toward: .trailing, rightToLeft: true) == .back)
        #expect(ReadingWay.forward.side(rightToLeft: true) == .leading)
        #expect(ReadingWay.back.side(rightToLeft: true) == .trailing)
    }

    @Test func aHeldKeyIsNotAFreshPress() {
        let turns = PageTurns(), start = Date()
        #expect(turns.isFresh(at: start))
        #expect(!turns.isFresh(at: start.addingTimeInterval(0.4)))
        #expect(!turns.isFresh(at: start.addingTimeInterval(0.8)))
        #expect(turns.isFresh(at: start.addingTimeInterval(1.4)))
    }

    @Test func aHeldKeyTurnsNoFurtherThanOnePageMore() async throws {
        let turns = PageTurns()
        var turned = 0
        for _ in 0 ..< 10 { turns.add { turned += 1 } }
        try await Task.sleep(for: PageTurns.pace * 4)
        #expect(turned == 2)
    }

    @Test func theEndCardSaysWhatIsNext() {
        let next = ChapterNeighbor(place: .section(4), label: "Chapter 5")
        var end = ChapterEnd(way: .forward, current: "Chapter 4", neighbor: next)
        #expect(end.eyebrow == "End of chapter 4")
        #expect(end.button == "Next: Chapter 5")
        #expect(end.message == nil)

        end.state = .unavailable
        #expect(end.message == "Chapter 5 isn’t downloaded.")
        #expect(end.button == "Try again")

        let last = ChapterEnd(way: .forward, current: "Chapter 5", neighbor: nil)
        #expect(last.eyebrow == "Last chapter")
        #expect(last.button == nil)
    }
}
