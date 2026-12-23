import Foundation
import Testing
@testable import Shelf

/// Where everyone is in a group's book, as one line of faces.
struct PlaceGroupTests {
    private func place(_ id: String, _ percent: Double, you: Bool = false) -> BookPlace {
        BookPlace(id: id, name: id, face: Face(index: 0), progress: percent / 100, isYou: you)
    }

    private func ids(_ places: [BookPlace]) -> [[String]] {
        PlaceGroup.groups(places).map { $0.places.map(\.id) }
    }

    @Test func peopleNineApartStandAlone() {
        #expect(ids([place("a", 10), place("b", 19.5)]) == [["a"], ["b"]])
        #expect(ids([place("a", 10), place("b", 18)]) == [["a", "b"]])
    }

    /// Each is measured from the person before, not the first in the
    /// group, so a spread-out bunch is still one bunch.
    @Test func aRunOfNearPeopleIsOneGroup() {
        #expect(ids([place("c", 26), place("a", 10), place("b", 18)]) == [["a", "b", "c"]])
    }

    @Test func aGroupWithYouSitsOnYou() {
        let group = PlaceGroup.groups([place("a", 90), place("me", 92, you: true), place("b", 100)])[0]
        #expect(group.centre == 0.92)
        #expect(group.others.count == 2)
    }

    @Test func aGroupWithoutYouSitsInItsMiddle() {
        let group = PlaceGroup.groups([place("a", 40), place("b", 46)])[0]
        #expect(abs(group.centre - 0.43) < 0.0001)
    }

    @Test func nobodyIsNoGroups() {
        #expect(PlaceGroup.groups([]).isEmpty)
    }
}

struct GroupBookTests {
    @Test func aFinishedBookAsksForYourRating() {
        #expect(GroupView.asksForRating(progress: 1, rated: 0))
        #expect(GroupView.asksForRating(progress: 0.99, rated: 0))
    }

    @Test func nearTheEndAsksOnlyOnceSomeoneHasRated() {
        #expect(!GroupView.asksForRating(progress: 0.93, rated: 0))
        #expect(GroupView.asksForRating(progress: 0.93, rated: 1))
        #expect(!GroupView.asksForRating(progress: 0.5, rated: 3))
    }

    /// A week's suggestion says seven days when it is made, not six.
    @Test func timeLeftRoundsUp() {
        let now = Date(timeIntervalSince1970: 0)
        func left(_ hours: Double) -> String { GroupView.timeLeft(until: now.addingTimeInterval(hours * 3600), now: now) }
        #expect(left(167.9) == "7 days")
        #expect(left(24) == "1 day")
        #expect(left(23.2) == "24 hours")
        #expect(left(0.5) == "Under an hour")
        #expect(left(-3) == "Under an hour")
    }

    @Test func chaptersAreCountedFromTheirStarts() {
        let starts = [0, 0.25, 0.5, 0.75]
        #expect(BookChapters.label(0, starts: starts) == "Chapter 1 of 4")
        #expect(BookChapters.label(0.5, starts: starts) == "Chapter 3 of 4")
        #expect(BookChapters.label(1, starts: starts) == "Chapter 4 of 4")
        #expect(BookChapters.label(0.1, starts: [0.05, 0.6]) == "Chapter 1 of 2")
        #expect(BookChapters.label(0.5, starts: []) == nil)
        #expect(BookChapters.label(0.5, starts: [0]) == nil)
    }
}

struct ChapterCountTests {
    private func marks(_ titles: [String]) -> [ChapterMark] {
        titles.enumerated().map { ChapterMark(start: Double($0.offset) / 10, title: $0.element) }
    }

    /// Otherwise the group says "Chapter 4" of a page headed Chapter II.
    @Test func frontMatterIsNotCounted() {
        let counted = ChapterMark.counted(marks(["Dracula", "Contents", "CHAPTER I", "CHAPTER II", "CHAPTER III", "NOTE"]))
        #expect(counted.map(\.title) == ["CHAPTER I", "CHAPTER II", "CHAPTER III"])
    }

    @Test func aBookWithoutNumbersCountsEverything() {
        #expect(ChapterMark.counted(marks(["Dawn", "Noon", "Chapter 1", "Dusk", "Night"])).count == 5)
    }
}

/// Comments further on than the page: which are next, and what to call
/// where they are.
struct CommentsAheadTests {
    private func at(_ chapter: Double?, _ spot: Double) -> CommentPlace { CommentPlace(chapter: chapter, spot: spot) }

    @Test func nextIsEverythingInTheFirstChapterAhead() {
        let places = [at(1, 0.1), at(3, 0.5), at(4, 0.8), at(3, 0.45), at(1, 0.2)]
        #expect(CommentPlace.next(after: at(1, 0.2), among: places) == [1, 3])
    }

    @Test func laterInThisChapterComesFirst() {
        #expect(CommentPlace.next(after: at(1, 0.2), among: [at(2, 0.4), at(1, 0.25)]) == [1])
    }

    @Test func nothingAheadIsNothing() {
        #expect(CommentPlace.next(after: at(5, 0.9), among: [at(1, 0.1), at(5, 0.9)]).isEmpty)
    }

    /// A comic's pages start again in each chapter.
    @Test func aLaterChaptersFirstPageIsAhead() {
        #expect(at(2, 0) > at(1, 40))
        #expect(at(0, 3) > at(nil, 9))
    }

    @Test func chapterNamesKeepTheirNumber() {
        #expect(BookReader.shortChapterName("Chapter II: The Pool of Tears") == "Chapter II")
        #expect(BookReader.shortChapterName("CHAPTER 12 - Arrival") == "Chapter 12")
        #expect(BookReader.shortChapterName("Ch. 7.5") == "Chapter 7.5")
        #expect(BookReader.shortChapterName("Prologue") == "Prologue")
        #expect(BookReader.shortChapterName("The very long name of a chapter with no number") == nil)
        #expect(BookReader.shortChapterName("Chapters of my life") == "Chapters of my life")
    }
}

struct ReadingNowDotTests {
    @Test func fiveDotsAtMostAroundTheCurrentOne() {
        #expect(ReadingNowDotWindow(count: 3, current: 1).range == 0..<3)
        #expect(ReadingNowDotWindow(count: 12, current: 0).range == 0..<5)
        #expect(ReadingNowDotWindow(count: 12, current: 6).range == 4..<9)
        #expect(ReadingNowDotWindow(count: 12, current: 11).range == 7..<12)
    }

    /// Small where there are more books past the edge, full size at the
    /// real first and last.
    @Test func edgeDotsShrinkOnlyWhereThereIsMore() {
        let start = ReadingNowDotWindow(count: 12, current: 0)
        #expect(!start.isSmall(0) && start.isSmall(4))
        let middle = ReadingNowDotWindow(count: 12, current: 6)
        #expect(middle.isSmall(4) && middle.isSmall(8) && !middle.isSmall(6))
    }
}
