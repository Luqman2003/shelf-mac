import ReadiumShared

extension ReadingPlace {
    /// Where this is in this copy of the book: the page of a comic, the
    /// passage in a book, or as far in when neither is here.
    func locator(in publication: Publication) async -> Locator? {
        if !publication.isComic, let locator, let exact = try? Locator(jsonString: locator) {
            let target = exact.href.removingFragment()
            if publication.readingOrder.contains(where: { $0.url().removingFragment().isEquivalentTo(target) }) { return exact }
        }
        let positions = (try? await publication.positions().get()) ?? []
        if publication.isComic, let page, positions.indices.contains(page - 1) { return positions[page - 1] }
        return positions.nearest(to: progress)
    }
}

extension [Locator] {
    /// The position closest to a fraction of the whole book.
    func nearest(to fraction: Double) -> Locator? {
        self.min {
            abs(($0.locations.totalProgression ?? 0) - fraction) < abs(($1.locations.totalProgression ?? 0) - fraction)
        }
    }
}
