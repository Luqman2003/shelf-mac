import ReadiumNavigator
import ReadiumShared
import ReadiumStreamer
import SwiftUI

/// Opening the book, and finding its chapters and its pages.
///
/// The parser is Readium's own for EPUBs and comics, used directly, so that
/// the app pulls in no PDF or audio parsing it will never use.
extension BookReader {
    func open() async {
        guard publication == nil, error == nil else { return }
        defer {
            if tour, error == nil {
                isTourReady = true
                goToStop(0)
            }
            bars.reveal()
        }

        // Asked while the file is being opened, so that it seldom adds to
        // the wait. A visit opens somewhere else, and a chapter come to from
        // the one beside it opens at that end.
        let latest = Task {
            guard case .saved = entry, !isVisiting else { return PlaceSync.Found?.none }
            return await places.latest(for: work.id)
        }

        // A streamed chapter has no file and never will: it is a comic by
        // construction, with nothing to parse.
        if let streamed = streamedPages(of: work) {
            if let found = await latest.value {
                progress = found.place.progress(ofPages: streamed.count)
                store.setPosition(progress: progress, locatorJSON: nil, for: work.id)
                places.took(found, for: work.id)
            }
            startComic(of: streamed.count, at: nil)
            // The pager's own word: two pages side by side can reach the end
            // where one would not.
            places.opened(work.id, at: ReadingPlace(
                progress: pager.progress,
                page: ReadingPlace.page(at: pager.progress, of: streamed.count)
            ))
            Task { await findLaterPlace() }
            await loadComicThreads()
            await beginVisit()
            return
        }

        do {
            guard let path = try await store.file(of: work.id), let fileURL = FileURL(url: path) else {
                error = "This book isn’t downloaded."
                return
            }
            let opened = try await PublicationFactory.open(fileURL)
            if entry == .lastPage, let last = opened.readingOrder.last {
                entryLocator = await opened.locate(last)
            }
            offlineRules = try await UntrustedBook.offlineRules()
            if let found = await latest.value { await go(to: found, in: opened) }
            await findSavedPlace(in: opened)
            places.opened(work.id, at: openingPlace(in: opened))
            publication = opened
            // Asked of the file and not the library: a CBZ imported long ago
            // is filed as a book, and still opens as a comic.
            if opened.isComic {
                startComic(of: opened.readingOrder.count, at: savedLocator.flatMap(comicPage(at:)))
            }
            Task { await findLaterPlace() }
            readSourceRef(from: opened)
            await fillInCover(from: opened)
            await loadNavigation(for: opened)
            await loadThreads(for: opened)
            await beginVisit()
        } catch {
            // A book with DRM ends here: Readium can read the file but not
            // unlock it. Its own errors have no words for a reader in them.
            self.error = (error as? LocalizedError)?.errorDescription
                ?? "The file may be damaged, or locked by the store it came from."
        }
    }

    /// Makes a later place from another device the one this book opens at.
    private func go(to found: PlaceSync.Found, in publication: Publication) async {
        // Nowhere in this file to go: this device's own place will do.
        guard let locator = await found.place.locator(in: publication),
              let json = try? locator.jsonString()
        else { return }
        progress = found.place.progress
        store.setPosition(progress: progress, locatorJSON: json, for: work.id)
        places.took(found, for: work.id)
    }

    /// A place that came with the library can be a page and no more, when
    /// the other device streams the pages.
    private func findSavedPlace(in publication: Publication) async {
        let saved = store.work(id: work.id) ?? work
        guard entry == .saved, savedLocator == nil, saved.isStarted,
              let json = try? await saved.place.locator(in: publication)?.jsonString()
        else { return }
        store.setLocator(json, for: work.id)
    }

    /// Where a book with a file opens, to tell reading on from not.
    private func openingPlace(in publication: Publication) -> ReadingPlace {
        let page: Int? = switch entry {
        case .saved: nil
        case .firstPage: 1
        case .lastPage: publication.readingOrder.count
        }
        guard let page else { return (store.work(id: work.id) ?? work).place }
        return ReadingPlace(progress: progress, page: page)
    }

    /// Opens at a page, or at how far through you were when there is only
    /// that to go by.
    private func startComic(of count: Int, at page: Int?) {
        isComic = true
        setUpPager()
        pager.open(count: count, at: page ?? ComicPager.page(at: progress, of: count))
    }

    /// Pulls the source ref out of the package document.
    ///
    /// The server writes it under a vocabulary it declares on
    /// `<package>`, so Readium resolves the prefix and hands it over
    /// in `otherMetadata` keyed by the full URI. Books built before
    /// that have no ref, and the library records nothing rather than
    /// inferring one from the title.
    private func readSourceRef(from publication: Publication) {
        guard
            case let .string(ref) = publication.metadata.otherMetadata[SourceRef.metadataKey]
        else { return }
        store.setSourceRef(ref, for: work.id)
    }

    /// A book with no picture of its own, such as one imported before
    /// imports kept the cover, takes the cover inside the file the first
    /// time it is opened.
    private func fillInCover(from publication: Publication) async {
        guard let current = store.work(id: work.id),
              current.customCover == nil, current.coverURL == nil,
              let name = await BookImport.savedCover(of: publication)
        else { return }
        store.useCover(named: name, for: work.id)
    }

    private func loadNavigation(for publication: Publication) async {
        var toc: [TOCEntry] = []
        if let links = try? await publication.tableOfContents().get() {
            toc = TOCEntry.flatten(links)
            contents = toc
        }
        // Positions are computed by walking the whole book, so this can
        // take a moment on a long one. It only gates the scrubber, not
        // the page, so it is awaited after the book is already readable.
        if let locators = try? await publication.positions().get() {
            positions = locators
            if let report { reported(report) }
        }
        if let grouped = try? await publication.positionsByReadingOrder().get() {
            chapterMarks = ChapterMark.build(
                contents: toc,
                readingOrder: publication.readingOrder,
                positionsByResource: grouped
            )
            if !isComic { BookChapters.shared.keep(chapterMarks, for: store.work(id: work.id)?.sourceRef ?? work.sourceRef) }
            placeAtOpening(in: publication, positionsByResource: grouped)
        }
    }

    /// Fills in the chapter and progress a book opens on.
    ///
    /// Readium reports a place once you move, not when the book opens.
    /// Until then there is only the last saved fraction, which is
    /// the old one when a chapter is opened from the book's page: that
    /// saves where to go, and the fraction needs the positions, too slow
    /// to wait for before showing the book. Leaving without turning a
    /// page then kept the old fraction for good.
    private func placeAtOpening(in publication: Publication, positionsByResource: [[Locator]]) {
        guard !isComic, entry == .saved, let saved = savedLocator else { return }
        chapterTitle = chapterTitle ?? saved.title

        // A fraction in the locator came from Readium, so it was saved
        // along with the right progress.
        guard saved.locations.totalProgression == nil else { return }
        let target = saved.href.removingFragment()
        guard
            let index = publication.readingOrder.firstIndex(where: {
                $0.url().removingFragment().isEquivalentTo(target)
            }),
            index < positionsByResource.count,
            let start = positionsByResource[index].first?.locations.totalProgression
        else { return }
        progress = start
        guard !isVisiting else { return }
        store.setPosition(progress: start, locatorJSON: nil, for: work.id)
    }

    /// The pages of a chapter read straight from a server, if this is one.
    ///
    /// The catalog that serves the pages is found by origin, the same
    /// way cover art is, so the request carries that catalog's
    /// credentials. A comic server behind Basic auth answers 401 to an
    /// unsigned image request, and from the reader that looks exactly
    /// like a page that would not load.
    func streamedPages(of work: Work) -> StreamedPages? {
        guard
            let template = work.streamTemplate,
            let count = work.streamPageCount, count > 0
        else { return nil }

        let probe = URL(string: template.replacingOccurrences(of: "{pageNumber}", with: "0"))
        return StreamedPages(
            template: template,
            count: count,
            authorization: probe.flatMap { store.source(matching: $0)?.authorizationHeader }
        )
    }
}
