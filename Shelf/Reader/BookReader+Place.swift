import ReadiumNavigator
import ReadiumShared
import SwiftUI

/// Where you are in the book: keeping it, saying it, and going elsewhere.
extension BookReader {
    // MARK: A book of text

    /// Where this book was left. Nil is the first page. A place saved in an
    /// older copy of the file may no longer be found, and Readium then opens
    /// at the start.
    var savedLocator: Locator? {
        switch entry {
        case .saved: break
        case .firstPage: return nil
        case .lastPage: return entryLocator
        }
        // The store's copy: `work` may be from before the last sitting.
        guard let json = (store.work(id: work.id) ?? work).locatorJSON else { return nil }
        return try? Locator(jsonString: json)
    }

    /// Readium's word on the place, which is what is saved.
    func located(at locator: Locator) {
        progress = locator.locations.totalProgression ?? progress
        chapterTitle = locator.title ?? chapterTitle
        guard !isVisiting else { return }
        // Only when you have moved. A page laid out for another width starts
        // a little earlier in the text, and saving that each time would walk
        // the book backward.
        let move = Move(to: locator, report: report)
        guard move != lastMove else { return }
        let saved = store.work(id: work.id) ?? work
        let isWhereLeft = lastMove == nil && entry == .saved && saved.locatorJSON != nil
        lastMove = move
        // The book was opened either way, which the store notes too.
        store.setPosition(
            progress: isWhereLeft ? saved.progress : progress,
            locatorJSON: isWhereLeft ? nil : try? locator.jsonString(),
            for: work.id
        )
    }

    /// The page's own word, a moment sooner: a new chapter takes up its name
    /// and its part of the book, and the percentage moves with the page.
    func reported(_ now: PageScript.Report) {
        let isNewChapter = now.href != report?.href
        let hasTurned = isNewChapter || now.page != report?.page
        // The page says it is turning as it starts to, and that you have
        // moved once it has.
        let hasMoved = isNewChapter || now.moves != report?.moves
        // The span waits for the positions, which take a while to work out.
        if isNewChapter || chapterSpan == nil, let href = AnyURL(string: now.href) {
            chapterSpan = span(of: href)
            chapterTitle = chapterSpan.flatMap { chapterTitle(at: $0.lowerBound) } ?? chapterTitle
        }
        report = now
        if let chapterSpan {
            let part = if let page = now.page, let pages = now.pages { Double(page) / Double(max(pages, 1)) } else { now.fraction }
            progress = chapterSpan.lowerBound + (chapterSpan.upperBound - chapterSpan.lowerBound) * part
        }
        selected(now.hasSelection)
        if hasTurned { closeEnd() }
        if hasMoved { followPage() }
    }

    /// The chapter's first position and the next chapter's, as parts of the
    /// whole book.
    private func span(of resource: AnyURL) -> ClosedRange<Double>? {
        let href = resource.removingFragment()
        guard let first = positions.firstIndex(where: { $0.href.removingFragment().isEquivalentTo(href) }),
              let start = positions[first].locations.totalProgression
        else { return nil }
        let next = positions[first...].first { !$0.href.removingFragment().isEquivalentTo(href) }
        let end = next?.locations.totalProgression ?? 1
        return end > start ? start ... end : nil
    }

    // MARK: A comic

    /// What decides how a comic's pages are laid out.
    var pagerSettings: [Bool] { [isComic, scrolls, layout.isTwoPages] }

    func setUpPager() {
        pager.isStrip = scrolls
        pager.isPaired = layout.isTwoPages
    }

    /// The first page of a comic on screen.
    var comicPage: Int? { isComic && pager.count > 0 ? pager.page : nil }

    func comicPageChanged() {
        guard isComic, pager.count > 0, isTourReady || !tour else { return }
        progress = pager.progress
        closeEnd()
        followPage()
        guard !isVisiting else { return }
        // The same locator Readium would save, so the place means the same
        // on an iPhone. A streamed chapter has none, only the fraction.
        let locator = positions.indices.contains(pager.page) ? positions[pager.page] : nil
        store.setPosition(progress: progress, locatorJSON: locator.flatMap { try? $0.jsonString() }, for: work.id)
    }

    /// Which page of a comic a locator is on. A page is a whole file, so its
    /// address says it exactly.
    func comicPage(at locator: Locator) -> Int? {
        let target = locator.href.removingFragment()
        return publication?.readingOrder.firstIndex { $0.url().removingFragment().isEquivalentTo(target) }
    }

    // MARK: Both

    /// The card past the last page goes when a page is showing again.
    private func closeEnd() {
        if end != nil { withAnimation(fade) { end = nil } }
    }

    /// The chapter being read, for the list of chapters.
    var currentChapter: String? { chapterTitle ?? chapterTitle(at: progress) }

    /// The chapter at a fraction of the book: the last that starts at or
    /// before it.
    func chapterTitle(at fraction: Double) -> String? {
        chapterMarks.last { $0.start <= fraction }?.title ?? chapterMarks.first?.title ?? chapterTitle
    }

    /// Goes to a fraction of the whole book. Readium goes only to a
    /// `Locator`, and the nearest of the book's positions is the page there.
    func seek(to fraction: Double) {
        if isComic {
            pager.go(to: ComicPager.page(at: fraction, of: pager.count))
            return
        }
        guard let target = positions.nearest(to: fraction) else { return }
        progress = target.locations.totalProgression ?? fraction
        Task { await controller.go(to: target) }
    }

    /// Tells the groups how far along you are, once, on the way out of the
    /// book and not page by page. The last page turn is usually still held
    /// back, so it is written out first.
    @discardableResult
    func recordClosing() -> [Task<Void, Never>] {
        store.flushPosition()
        Task { await places.closed(work.id) }
        guard let current = store.work(id: work.id) else { return [] }
        return clubs.shareProgress(sourceRef: current.sourceRef ?? work.sourceRef)
    }

    /// The same as Shelf quits, which it does as soon as this returns: holds
    /// it until the groups have heard, but not for a server that is off.
    func recordQuitting() { LastRequests.wait(for: recordClosing()) }
}
