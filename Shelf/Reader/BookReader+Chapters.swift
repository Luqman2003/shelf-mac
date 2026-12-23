import ReadiumNavigator
import ReadiumShared
import SwiftUI

/// What comes after a chapter, and going there without leaving the reader.
extension BookReader {
    // MARK: Either side

    /// The chapter past the end of this one, where the pages do not simply
    /// run on into it: another chapter of a manga, or the next part of a
    /// novel that scrolls.
    func neighbor(_ way: ReadingWay) -> ChapterNeighbor? {
        let step = way == .forward ? 1 : -1
        if isComic {
            guard let key = work.seriesKey else { return nil }
            let chapters = store.chapters(inSeries: key)
            guard let here = chapters.firstIndex(where: { $0.id == work.id }),
                  chapters.indices.contains(here + step)
            else { return nil }
            let chapter = chapters[here + step]
            return ChapterNeighbor(place: .work(chapter.id), label: Self.chapterLabel(chapter), title: chapter.title)
        }
        guard scrolls, let order = publication?.readingOrder, let report,
              let here = order.firstIndex(where: { $0.href == report.href }),
              order.indices.contains(here + step)
        else { return nil }
        let title = contents.first { $0.link.url().removingFragment().isEquivalentTo(order[here + step].url()) }?.title
        return ChapterNeighbor(
            place: .section(here + step),
            label: title.flatMap(Self.shortChapterName) ?? (way == .forward ? "Next chapter" : "Previous chapter"),
            title: title
        )
    }

    private var currentLabel: String? {
        isComic ? (work.seriesKey == nil ? nil : Self.chapterLabel(work)) : currentChapter.flatMap(Self.shortChapterName)
    }

    func showEnd(_ way: ReadingWay) {
        guard end?.way != way else { return }
        withAnimation(fade) { end = ChapterEnd(way: way, current: currentLabel, neighbor: neighbor(way)) }
    }

    /// Opens the chapter the card offers.
    func openNeighbor(_ way: ReadingWay) {
        guard let neighbor = neighbor(way), end?.state != .opening else { return }
        switch neighbor.place {
        case let .work(id):
            guard let chapter = store.work(id: id) else { return }
            discardingDraft { open(chapter, way) }
        case .section:
            Task {
                // Forward lands at the top of the next chapter, back at the
                // bottom of the one before.
                _ = await controller.go(way, animated: false)
                withAnimation(fade) { end = nil }
            }
        }
    }

    /// Going forward off the last page is finishing the chapter, so it is
    /// marked finished outright. That also moves the series on for your
    /// groups, which are told when this reader goes away.
    private func open(_ chapter: Work, _ way: ReadingWay) {
        end = ChapterEnd(way: way, current: currentLabel, neighbor: neighbor(way), state: .opening)
        Task {
            do {
                let target = Self.canOpen(chapter) ? chapter : try await store.download(chapter)
                // The card may have been closed, to go on reading here.
                guard end?.state == .opening else { return }
                if way == .forward {
                    progress = 1
                    store.setFinished(true, for: [work.id])
                }
                store.flushPosition()
                onOpenChapter(target, way == .forward ? .firstPage : .lastPage)
            } catch {
                end?.state = .unavailable
            }
        }
    }

    // MARK: By command

    func hasChapter(_ way: ReadingWay) -> Bool {
        guard canRead else { return false }
        return neighbor(way) != nil || (!isComic && contentsRow(way) != nil)
    }

    /// ⌥⌘→ and ⌥⌘←. In a book of text these go through its contents, always
    /// to the top of a chapter.
    func openChapter(_ way: ReadingWay) {
        if isComic {
            showEnd(way)
            openNeighbor(way)
        } else if let row = contentsRow(way) {
            Task { await controller.go(to: contents[row].link) }
        }
    }

    private func contentsRow(_ way: ReadingWay) -> Int? {
        let here = currentChapter.flatMap { title in contents.firstIndex { $0.title == title } }
        guard let here else { return way == .forward && !contents.isEmpty ? 0 : nil }
        let next = here + (way == .forward ? 1 : -1)
        return contents.indices.contains(next) ? next : nil
    }

    var hasChapters: Bool {
        if isComic, let key = work.seriesKey { return store.chapters(inSeries: key).count > 1 }
        return !contents.isEmpty
    }

    // MARK: The list of chapters

    /// The rows of the Chapters card: the book's contents, or for a
    /// manga the other chapters of its series on the shelf. The one being
    /// read says how far through; the one after it, "Up next".
    var chapterRows: [ChapterRow] {
        if isComic, let key = work.seriesKey {
            let chapters = store.chapters(inSeries: key)
            let here = chapters.firstIndex { $0.id == work.id }
            return chapters.enumerated().map { index, chapter in
                let current = index == here
                let open = Self.canOpen(chapter)
                let detail: String? = if current {
                    "Reading · \(Int(progress * 100))%"
                } else if !open {
                    "Not downloaded"
                } else if let here, index == here + 1 {
                    "Up next"
                } else if chapter.progress >= 0.999 {
                    "Read"
                } else {
                    nil
                }
                return ChapterRow(
                    id: chapter.id.uuidString,
                    number: chapter.seriesOrder.map { $0.rounded() == $0 ? String(Int($0)) : String($0) } ?? "\(index + 1)",
                    title: chapter.title,
                    detail: detail,
                    isCurrent: current,
                    canOpen: open || current
                )
            }
        }
        let here = currentChapter.flatMap { title in contents.firstIndex { $0.title == title } }
        return contents.enumerated().map { index, entry in
            let detail: String? = if index == here {
                "Reading · \(Int(progress * 100))%"
            } else if let here, index == here + 1 {
                "Up next"
            } else {
                nil
            }
            return ChapterRow(
                id: entry.id.uuidString,
                number: "\(index + 1)",
                title: entry.title,
                detail: detail,
                isCurrent: index == here,
                depth: entry.depth
            )
        }
    }

    /// Goes to a row of the Chapters card: a place in this book, or
    /// another chapter of the series, opened in place of this one.
    func openChapterRow(_ row: ChapterRow) {
        if let entry = contents.first(where: { $0.id.uuidString == row.id }) {
            Task { await controller.go(to: entry.link) }
            return
        }
        guard !row.isCurrent, let id = UUID(uuidString: row.id), let target = store.work(id: id) else { return }
        discardingDraft {
            store.flushPosition()
            onOpenChapter(target, .saved)
        }
    }

    /// "Chapter 43", from the number the shelf sorts on; the title when
    /// there is no number.
    static func chapterLabel(_ chapter: Work) -> String {
        guard let order = chapter.seriesOrder else { return chapter.title }
        let number = order.rounded() == order ? String(Int(order)) : String(order)
        return "Chapter \(number)"
    }

    /// Whether there is anything on this Mac to read. A streamed
    /// chapter nobody has opened yet has no page count, and this reader
    /// would only say it was not downloaded.
    static func canOpen(_ chapter: Work) -> Bool {
        chapter.isDownloaded || (chapter.streamTemplate != nil && (chapter.streamPageCount ?? 0) > 0)
    }
}
