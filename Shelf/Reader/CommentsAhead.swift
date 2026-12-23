import SwiftUI

// What the groups have said further on than you have read. It stays out
// of sight until you get there, but the comments panel says where the
// next of it is, and lets you read it early if you ask.

/// The next comments past the page on screen, all from one chapter.
struct CommentsAhead {
    /// "Chapter 2", over the comments and in the divider.
    let place: String
    /// "at Chapter 2", or "later in this chapter", which the chapter's
    /// own name would not make clear.
    let whereabouts: String
    let threads: [PassageThread]
}

/// Where a thread is, in an order that works for both kinds of book: a
/// comic's chapter and page, or how far through a book's text it is.
struct CommentPlace: Comparable {
    /// The chapter as the series numbers it, or a book's, from 0. Nil
    /// for a comic that is not a series, and for text before chapter one.
    var chapter: Double?
    /// The page in that chapter, or the fraction of the whole book.
    var spot: Double

    static func < (a: CommentPlace, b: CommentPlace) -> Bool {
        (a.chapter ?? -1, a.spot) < (b.chapter ?? -1, b.spot)
    }

    /// Of places someone has not reached, those in the chapter that
    /// comes first. Their indices, so the caller keeps its own list.
    static func next(after here: CommentPlace, among places: [CommentPlace]) -> [Int] {
        let ahead = places.indices.filter { places[$0] > here }
        guard let first = ahead.min(by: { places[$0] < places[$1] }) else { return [] }
        return ahead.filter { places[$0].chapter == places[first].chapter }
    }
}

extension BookReader {
    /// Where a thread is in this copy.
    func place(of thread: ClubThread) -> CommentPlace? {
        if let page = thread.anchor.page { return CommentPlace(chapter: thread.anchor.chapter, spot: Double(page)) }
        guard let fraction = placed[thread.id]?.locations.totalProgression ?? thread.anchor.progression else { return nil }
        return CommentPlace(chapter: chapterIndex(at: fraction).map(Double.init), spot: fraction)
    }

    private func chapterIndex(at fraction: Double) -> Int? {
        chapterMarks.lastIndex { $0.start <= fraction + 0.0001 }
    }

    /// The end of the page on screen: anything past it is still ahead.
    var pageEnd: CommentPlace {
        if let last = pager.showing.last { return CommentPlace(chapter: chapterNumber, spot: Double(last)) }
        var end = progress
        if let span = chapterSpan, let page = report?.page, let pages = report?.pages, pages > 0 {
            end = span.lowerBound + (span.upperBound - span.lowerBound) * Double(page + 1) / Double(pages)
        } else {
            // Scrolling has no page to end; a position is about a screen.
            end += 1 / Double(max(positions.count, 1))
        }
        return CommentPlace(chapter: chapterIndex(at: max(end - 0.0002, 0)).map(Double.init), spot: end)
    }

    /// The next comments you have not reached, leaving out `known`,
    /// which the panel is already showing.
    func commentsAhead(of here: CommentPlace, known: Set<String> = []) -> CommentsAhead? {
        let waiting = threads.compactMap { thread -> (thread: PassageThread, place: CommentPlace)? in
            guard !known.contains(thread.id), !visibleComments(thread).isEmpty, let place = place(of: thread),
                  let id = threadGroups[thread.id], let group = groups.first(where: { $0.id == id })
            else { return nil }
            return (PassageThread(thread: thread, group: group), place)
        }
        let next = CommentPlace.next(after: here, among: waiting.map(\.place)).map { waiting[$0] }
        guard let first = next.min(by: { $0.place < $1.place }) else { return nil }
        let threads = next.sorted { $0.place < $1.place }.map(\.thread)
        guard let chapter = first.place.chapter else {
            return CommentsAhead(place: "Further on", whereabouts: "further on", threads: threads)
        }
        let name = isComic ? Self.numbered(chapter) : chapterName(Int(chapter))
        return CommentsAhead(
            place: name,
            whereabouts: first.place.chapter == here.chapter ? "later in this chapter" : "at \(name)",
            threads: threads
        )
    }

    static func numbered(_ chapter: Double) -> String {
        "Chapter \(chapter.formatted(.number.precision(.fractionLength(0 ... 2)).grouping(.never)))"
    }

    /// What to call a book's chapter in a few words.
    func chapterName(_ index: Int) -> String {
        guard chapterMarks.indices.contains(index) else { return "Chapter \(index + 1)" }
        return Self.shortChapterName(chapterMarks[index].title) ?? "Chapter \(index + 1)"
    }

    /// "Chapter II" out of "Chapter II: The Pool of Tears"; a title with
    /// no number whole when it is short ("Prologue"). Nil when neither
    /// works. Counting instead would be wrong in most books, whose
    /// contents start with a title page and a dedication.
    static func shortChapterName(_ title: String) -> String? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let number = ChapterMark.number(in: title) { return "Chapter \(number)" }
        return title.isEmpty || title.count > 24 ? nil : title
    }
}
