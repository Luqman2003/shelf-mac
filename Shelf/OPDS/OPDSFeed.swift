import Foundation

/// A link in an OPDS feed or entry.
///
/// Codable, with the entry and its tags, so a title kept in the
/// Backlog can be saved as the catalog gave it.
struct OPDSLink: Hashable, Codable {
    var rel: String?
    var type: String?
    var href: URL
    var title: String?
    /// `pse:count` — how many pages this chapter has, when the link is
    /// a page stream.
    var pageCount: Int?

    /// A chapter served a page at a time, rather than as a file.
    ///
    /// OPDS-PSE is how a comic server offers something it has not got
    /// on disk: the href is a template with `{pageNumber}` in it, and
    /// the server fetches each page from the source as it is asked
    /// for. It is the reason manga can be read without anything being
    /// downloaded anywhere.
    var isPageStream: Bool { rel == "http://vaemendis.net/opds-pse/stream" }

    /// The URL of one page of a streamed chapter.
    func pageURL(_ index: Int) -> URL? {
        let filled = href.absoluteString
            .replacingOccurrences(of: "{pageNumber}", with: String(index))
            .replacingOccurrences(of: "%7BpageNumber%7D", with: String(index))
        return URL(string: filled)
    }

    var isAcquisition: Bool {
        guard let rel else { return false }
        // "http://opds-spec.org/acquisition" and its variants:
        // .../acquisition/open-access, /borrow, /buy, /sample.
        return rel.hasPrefix("http://opds-spec.org/acquisition")
    }

    var isOpenAccessOrGeneric: Bool {
        rel == "http://opds-spec.org/acquisition"
            || rel == "http://opds-spec.org/acquisition/open-access"
    }

    var isCover: Bool { rel == "http://opds-spec.org/image" }
    var isThumbnail: Bool {
        rel == "http://opds-spec.org/image/thumbnail" || rel == "http://opds-spec.org/thumbnail"
    }

    /// An OPDS *entry document*: one publication, served on its own,
    /// rather than a feed to browse.
    ///
    /// The spec marks these `type=entry`, and the difference matters
    /// here. A comic server points each chapter at one of these, and
    /// following it as though it were a feed gives you a list with a
    /// single row in it — or, when the entry has no acquisition link
    /// because the chapter is streamed rather than downloadable, an
    /// empty screen. It should open the chapter instead.
    var isEntryDocument: Bool { type?.contains("type=entry") ?? false }

    /// A link into another feed rather than at a publication.
    var isNavigation: Bool {
        guard let type else { return false }
        return type.contains("profile=opds-catalog") && !isAcquisition
    }

    var isEPUB: Bool { type == "application/epub+zip" }

    /// A comic archive. Suwayomi serves manga chapters as these
    /// through its own OPDS feed, which is why Shelf needs no manga
    /// client of its own: a catalogue of CBZs is a catalogue.
    ///
    /// Several spellings, because servers disagree. The official one
    /// is `application/vnd.comicbook+zip`; plenty send `x-cbz`, and
    /// some send a bare zip with a `.cbz` on the end of the path.
    var isComic: Bool {
        if let type, comicTypes.contains(type) { return true }
        return ["cbz", "cbr", "cb7"].contains(href.pathExtension.lowercased())
    }

    private var comicTypes: Set<String> {
        [
            "application/vnd.comicbook+zip",
            "application/vnd.comicbook-rar",
            "application/x-cbz",
            "application/x-cbr",
        ]
    }

    /// The file extension to save this link under. The reader decides
    /// what a file really is by looking inside it, but the extension
    /// is what the document picker and the Files app go by.
    var fileExtension: String {
        if isComic { return "cbz" }
        if isEPUB { return "epub" }
        let fromPath = href.pathExtension.lowercased()
        return fromPath.isEmpty ? "epub" : fromPath
    }
}

/// One `<entry>`: either a publication or a link to a sub-feed.
struct OPDSEntry: Identifiable, Hashable, Codable {
    var id: String
    var title: String
    var author: String?
    var summary: String?
    var language: String?
    var updated: String?
    /// When the book came out, as the catalog says it: Atom's
    /// `<published>` or Dublin Core's `<dc:issued>`. Free text: a
    /// year, a date, or a full timestamp.
    var issued: String?

    /// The year it came out, when the catalog says: "1869".
    var year: String? {
        guard let issued, issued.count >= 4 else { return nil }
        let first = issued.prefix(4)
        guard first.allSatisfy(\.isNumber), let number = Int(first), (1000 ... 2999).contains(number) else { return nil }
        return String(first)
    }

    /// The series this belongs to, as the catalog states it.
    ///
    /// `calibre:series` and `calibre:series_index`, which OPDShelf
    /// emits for anything it has series metadata for — for a comic
    /// that is `<Series>` and `<Number>` out of the archive's own
    /// `ComicInfo.xml`. Stated beats guessed: the alternative is
    /// reading a series name out of a blurb, which for a manga is the
    /// publisher's synopsis and names no series at all.
    var seriesName: String?
    var seriesIndex: Double?

    var links: [OPDSLink] = []

    /// The catalog's own tags for it: `<category>`, which Calibre-Web,
    /// Kavita and Komga fill with genres and the like. Discover filters
    /// by them and the book page shows them.
    var categories: [OPDSCategory] = []

    /// A comic or manga rather than a book: a comic archive to download,
    /// or pages the catalog streams.
    var isComic: Bool { acquisitionLink?.isComic == true || isStreamable }

    /// How two entries are decided to be the same series.
    ///
    /// The folder the file sits in, then the series name — the same
    /// rule as `Work.seriesKey`, and for the same reason: a series
    /// name is a title, and two sources' copies of one title are two
    /// series. Nil for anything the catalog gives no series for, which
    /// is every standalone book.
    var seriesKey: String? {
        guard let seriesName else { return nil }
        let paths: [String?] = [
            acquisitionLink?.href.path,
            streamLink?.href.path,
            id
        ]
        let scope = paths.lazy.compactMap { $0 }
            .first { $0.contains("/") }
            .flatMap { path in path.lastIndex(of: "/").map { String(path[..<$0]) } }
        return "\(scope ?? "")\u{1}\(seriesName)"
    }

    /// The file to download. Prefers a link that says what it is —
    /// an EPUB or a comic archive — then any open-access or generic
    /// acquisition link.
    var acquisitionLink: OPDSLink? {
        links.first { $0.isAcquisition && ($0.isEPUB || $0.isComic) }
            ?? links.first { $0.isAcquisition && $0.isOpenAccessOrGeneric }
            ?? links.first(where: \.isAcquisition)
    }

    /// A chapter that can be read page by page without downloading it.
    var streamLink: OPDSLink? { links.first(where: \.isPageStream) }
    var isStreamable: Bool { streamLink != nil }

    var coverLink: OPDSLink? { links.first(where: \.isCover) }
    var thumbnailLink: OPDSLink? { links.first(where: \.isThumbnail) }

    /// Thumbnail if there is one, else the full cover.
    var artworkURL: URL? { (thumbnailLink ?? coverLink)?.href }

    /// For navigation entries ("Recently added", "Authors", …).
    var subsectionLink: OPDSLink? {
        links.first { $0.rel == "subsection" } ?? links.first(where: \.isNavigation)
    }

    var isPublication: Bool { acquisitionLink != nil }

    /// Build a library entry from this feed entry.
    func makeWork() -> Work {
        Work(
            kind: acquisitionLink?.isComic == true ? .comic : .book,
            title: title,
            author: author,
            summary: summary,
            language: language,
            coverURL: artworkURL,
            acquisitionURL: acquisitionLink?.href,
            entryID: id,
            // What the catalog says, falling back to what can be read
            // out of the title and blurb. Without this every chapter
            // of a manga is its own tile on the shelf, because the
            // blurb is the publisher's synopsis and the series name
            // is nowhere in it.
            seriesTitle: seriesName ?? SeriesNaming.series(fromSummary: summary),
            seriesOrder: seriesIndex ?? SeriesNaming.order(fromTitle: title),
            // The catalog's tags become the book's own, so the shelf
            // can be filtered by them from the start.
            tags: categories.isEmpty ? nil : categories.map(\.name)
        )
    }
}

/// One of a catalog's tags for an entry. `scheme` says which kind of
/// tag it is, when the catalog says (a genre, a form, an audience).
struct OPDSCategory: Hashable, Codable {
    var term: String
    var label: String?
    var scheme: String?

    /// What to call it: the label, or the term when there is none.
    var name: String { (label?.isEmpty == false ? label : nil) ?? term }

    /// The kind of tag, from the last part of the scheme's address:
    /// "https://example.com/schemes/genre" is "Genre". Nil when the
    /// catalog gives no scheme.
    var group: String? {
        guard let scheme, !scheme.isEmpty else { return nil }
        let last = scheme.split(whereSeparator: { "/#:".contains($0) }).last.map(String.init) ?? scheme
        let words = last.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        guard !words.isEmpty, words.count < 24 else { return nil }
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}

/// A parsed OPDS feed.
struct OPDSFeed {
    var title: String
    var links: [OPDSLink] = []
    var entries: [OPDSEntry] = []
    /// How many entries there are over all pages, when the feed says.
    var total: Int?

    var publications: [OPDSEntry] { entries.filter(\.isPublication) }

    /// Everything you could open: a file to download, or a chapter the
    /// catalog will stream. Kept apart from `publications`, which means
    /// specifically "there is a file here", because the download path
    /// still needs that narrower question answered.
    var readable: [OPDSEntry] { entries.filter { $0.isPublication || $0.isStreamable } }

    var navigation: [OPDSEntry] { entries.filter { !$0.isPublication && !$0.isStreamable } }

    /// Next page, when the server paginates.
    var nextPageURL: URL? { links.first { $0.rel == "next" }?.href }

    /// Last page, when the server says. With `next` it can give every
    /// page's address up front.
    var lastPageURL: URL? { links.first { $0.rel == "last" }?.href }

    /// OpenSearch template, e.g. `/opds/search?q={searchTerms}`.
    var searchTemplate: String? {
        links.first {
            $0.rel == "search" && ($0.type?.contains("opds-catalog") ?? false)
        }?.href.absoluteString
    }

    /// Fill a search template with a query.
    /// Fill in the OpenSearch template the feed advertises.
    ///
    /// The feed writes `?q={searchTerms}`, but braces are not legal in a
    /// URL query, so parsing the link into a `URL` percent-encodes them
    /// to `%7BsearchTerms%7D`. Substituting only the literal braces
    /// therefore matched nothing and left the placeholder in place — the
    /// app would dutifully search the catalog for the string
    /// "{searchTerms}" and get no results, every time, with no error to
    /// show for it.
    func searchURL(for query: String) -> URL? {
        guard let template = searchTemplate else { return nil }
        let escaped = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? query

        var filled = template
        for token in ["{searchTerms}", "%7BsearchTerms%7D"] {
            filled = filled.replacingOccurrences(
                of: token,
                with: escaped,
                options: [.caseInsensitive]
            )
        }
        return URL(string: filled)
    }
}
