import Foundation

/// What kind of thing this is.
///
/// The field was here before there was a second case, so that film or
/// games could be added later by adding one instead of migrating every
/// row. `.comic` is the first time that paid off: a CBZ needs a
/// different cover shape and a reader with no font controls, and
/// nothing else about it differs.
enum WorkKind: String, Codable, CaseIterable {
    case book
    case comic

    /// Shown on a placeholder cover.
    var label: String {
        switch self {
        case .book: "Book"
        case .comic: "Manga"
        }
    }
}

/// One thing in the library.
struct Work: Identifiable, Codable, Hashable {
    let id: UUID
    var kind: WorkKind
    var title: String
    var author: String?
    var summary: String?
    var language: String?

    /// Cover art from the catalog. Nil until the feed gives one.
    var coverURL: URL?
    /// Where the EPUB came from, so it can be re-fetched.
    var acquisitionURL: URL?
    /// The OPDS feed's own `<id>` for this publication. Preferred over
    /// `acquisitionURL` when deciding whether a book is already in the
    /// library: the id survives the server moving from http to https or
    /// changing host, where the URL does not.
    var entryID: String?
    /// Filename inside the app's Books directory, once downloaded.
    var downloadedFilename: String?

    /// A chapter read straight from its source, with nothing stored.
    ///
    /// The template carries `{pageNumber}`; the server fetches each
    /// page from the source as it is asked for. This is what makes a
    /// manga readable the moment you find it, without a download on
    /// the server or on the phone — and what makes it *unreadable*
    /// when the server is off or the source has taken the chapter
    /// down, which a downloaded file would survive.
    var streamTemplate: String?
    var streamPageCount: Int?

    /// Which source this copy came from: `plugin:path`, read out of the
    /// EPUB the first time it is opened.
    ///
    /// Title is not identity — two sources can carry the same novel
    /// under the same name, in different translations, and a passage in
    /// one does not exist in the other. This is what a book club
    /// compares against. Books downloaded before the server stamped
    /// them have none, and answering "unknown" is the honest result:
    /// guessing from the title is the mistake this exists to avoid.
    var sourceRef: String?

    /// The series this is one chapter of, when it is one.
    ///
    /// Manga arrives a chapter at a time — each one its own file, its
    /// own OPDS entry, its own row here. Without this a series you are
    /// caught up on buries everything else on the shelf.
    var seriesTitle: String?
    /// Where in that series, so chapters sort by number rather than by
    /// the order they happened to be downloaded.
    var seriesOrder: Double?

    /// What the series name is scoped to: the folder its file sits in
    /// on the catalog.
    ///
    /// A series name is a title, and title is not identity — the same
    /// mistake `sourceRef` exists to avoid, one level up. Two
    /// extensions can both carry Black Clover, and an aggregator can
    /// carry it four times over, one per scanlation group. Folding
    /// those into one tile interleaves two translations under one
    /// chapter number, and offers you chapter 40 twice.
    ///
    /// OPDS has no field for "which source", and the catalog adds
    /// none. What it does have is a path for every file it serves, so
    /// a fetcher that keeps each source's series in its own folder has
    /// already answered the question. Reading the folder back is the
    /// whole of it.
    ///
    /// Nil is a normal answer, not a failure: a book that is not part
    /// of a series needs no scope, and neither does a catalog whose
    /// links are not paths.
    var seriesScope: String? {
        guard seriesTitle != nil else { return nil }
        let paths = [
            acquisitionURL?.path,
            streamTemplate.flatMap { URL(string: $0)?.path },
            entryID
        ]
        guard let path = paths.lazy.compactMap({ $0 }).first(where: { $0.contains("/") }),
              let cut = path.lastIndex(of: "/")
        else { return nil }
        return String(path[..<cut])
    }

    /// How the shelf decides two chapters belong to the same tile.
    ///
    /// Scope first, then name. A unit separator joins them because no
    /// filesystem path or series title contains one, so the pair
    /// cannot be forged by a title that happens to contain the
    /// separator.
    var seriesKey: String? {
        seriesTitle.map { "\(seriesScope ?? "")\u{1}\($0)" }
    }

    /// 0...5 in half steps, as the canvas shows ("4.5 ★"). Nil = unrated.
    var rating: Double?
    /// What you wrote about it, from Rate and review. Yours alone until
    /// you post it to a group.
    var review: String?
    /// When the review was last saved.
    var reviewedAt: Date?
    /// A picture the reader chose instead of the catalog's, stored in
    /// `Paths.covers` under this name.
    var customCover: String?
    /// The reader's own labels for the book: "Comfort read", "Re-read".
    var tags: [String]?
    /// 0...1. The reader writes this; the Library card reads it.
    var progress: Double
    /// Readium `Locator`, serialized, so a book reopens on the exact
    /// sentence rather than at `progress`, which is only good enough to
    /// draw a bar. Kept as an opaque string so this layer needs no
    /// Readium import; `ReaderScreen` does the encoding.
    var locatorJSON: String?
    var addedAt: Date
    var lastOpenedAt: Date?
    /// When you last read on or marked it, which opening it is not. Between
    /// two devices the later place wins; see `LibrarySync`.
    var placeAt: Date?
    /// The fingerprint of a file you added yourself, which is how your other
    /// devices know they have the same one. Nil for a server's book.
    var fileID: String?

    init(
        id: UUID = UUID(),
        kind: WorkKind = .book,
        title: String,
        author: String? = nil,
        summary: String? = nil,
        language: String? = nil,
        coverURL: URL? = nil,
        acquisitionURL: URL? = nil,
        entryID: String? = nil,
        downloadedFilename: String? = nil,
        streamTemplate: String? = nil,
        streamPageCount: Int? = nil,
        seriesTitle: String? = nil,
        seriesOrder: Double? = nil,
        tags: [String]? = nil,
        rating: Double? = nil,
        progress: Double = 0,
        locatorJSON: String? = nil,
        addedAt: Date = Date(),
        lastOpenedAt: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.author = author
        self.summary = summary
        self.language = language
        self.coverURL = coverURL
        self.acquisitionURL = acquisitionURL
        self.entryID = entryID
        self.downloadedFilename = downloadedFilename
        self.streamTemplate = streamTemplate
        self.streamPageCount = streamPageCount
        self.seriesTitle = seriesTitle
        self.seriesOrder = seriesOrder
        self.tags = tags
        self.rating = rating
        self.progress = progress
        self.locatorJSON = locatorJSON
        self.addedAt = addedAt
        self.lastOpenedAt = lastOpenedAt
    }

    var isDownloaded: Bool { downloadedFilename != nil }

    /// The page you are on, from the saved place: Readium's position,
    /// one page of the book as Readium counts them. Nil until the book
    /// has been opened.
    var page: Int? {
        guard
            let data = locatorJSON?.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let locations = object["locations"] as? [String: Any]
        else { return nil }
        return (locations["position"] as? NSNumber)?.intValue
    }

    /// The cover to paint: the reader's own choice, else the catalog's.
    var displayCoverURL: URL? {
        customCover.map { Paths.covers.appendingPathComponent($0) } ?? coverURL
    }
    var isStreamed: Bool { streamTemplate != nil && downloadedFilename == nil }
    /// Whether there is anything to open at all.
    var isReadable: Bool { isDownloaded || streamTemplate != nil || acquisitionURL != nil }
    /// In the library by way of another device: the file is still to come.
    var needsDownload: Bool { !isDownloaded && streamTemplate == nil && acquisitionURL != nil }

    /// Where the file lives on disk, if it has been downloaded.
    var fileURL: URL? {
        downloadedFilename.map { Paths.books.appendingPathComponent($0) }
    }

    /// "4.5 ★" — the canvas's format. Empty when unrated.
    var ratingLabel: String {
        guard let rating else { return "" }
        let whole = rating.rounded(.down) == rating
        return (whole ? String(Int(rating)) : String(format: "%.1f", rating)) + " ★"
    }
}

/// Directories the app writes to. Created on first access.
enum Paths {
    static var support: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()

    /// Downloaded EPUBs.
    static var covers: URL = {
        let dir = support.appendingPathComponent("Covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static var books: URL = {
        let dir = support.appendingPathComponent("Books", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// The library index.
    static var libraryFile: URL {
        support.appendingPathComponent("library.json")
    }
}
