import Foundation

// The library as your devices share it: which books are in it and how far
// you are in each, never the files.
//
// It has an iCloud record of its own, beside the profile's. A version up to
// 2.1.2 writes the profile's again without what it does not know, and would
// drop a library kept there.
//
// How two devices agree:
//
// - A book missing from one says nothing. Only a removal, which has a date,
//   takes it away, and only if it was in the library by then.
// - A series is removed as a whole, chapters another device has found since
//   included. Added again afterwards, it stays.
// - Of two places in a book, the one read last wins.

/// One book, for another device to have it too.
struct SyncedBook: Codable, Equatable {
    var kind: WorkKind
    var title: String
    var author: String?
    var summary: String?
    var language: String?
    var coverURL: URL?
    var acquisitionURL: URL?
    var entryID: String?
    var streamTemplate: String?
    var streamPageCount: Int?
    var sourceRef: String?
    var seriesTitle: String?
    var seriesOrder: Double?
    var addedAt: Date
    var lastOpenedAt: Date?
    /// Nil for a book not begun.
    var place: ReadingPlace?
    /// When that was where you were, also for one marked unread since.
    var placeAt: Date?

    init(_ work: Work) {
        kind = work.kind
        title = work.title
        author = work.author
        summary = work.summary
        language = work.language
        coverURL = work.coverURL
        acquisitionURL = work.acquisitionURL
        entryID = work.entryID
        streamTemplate = work.streamTemplate
        streamPageCount = work.streamPageCount
        // A fingerprint is of the file, which does not come along.
        sourceRef = work.sourceRef.flatMap { SourceRef.isFingerprint($0) ? nil : $0 }
        seriesTitle = work.seriesTitle
        seriesOrder = work.seriesOrder
        addedAt = work.addedAt
        lastOpenedAt = work.lastOpenedAt
        place = work.isStarted ? work.place.forServer : nil
        // Streamed pages leave behind the locator of a file once here.
        if work.isStreamed { place?.locator = nil }
        // Before places were dated, opening a book was all there was.
        placeAt = work.placeAt ?? (work.isStarted ? work.lastOpenedAt ?? work.addedAt : nil)
    }

    func makeWork() -> Work {
        var work = Work(
            kind: kind, title: title, author: author, summary: summary, language: language,
            coverURL: coverURL, acquisitionURL: acquisitionURL, entryID: entryID,
            streamTemplate: streamTemplate, streamPageCount: streamPageCount,
            seriesTitle: seriesTitle, seriesOrder: seriesOrder, addedAt: addedAt
        )
        work.sourceRef = sourceRef
        work.take(self)
        return work
    }

    var seriesKey: String? {
        Work(title: title, acquisitionURL: acquisitionURL, entryID: entryID, streamTemplate: streamTemplate, seriesTitle: seriesTitle).seriesKey
    }

    /// This device's word on a book and the copy's, as one.
    func merged(with other: Self) -> Self {
        var both = self
        both.sourceRef = sourceRef ?? other.sourceRef
        both.addedAt = min(addedAt, other.addedAt)
        both.lastOpenedAt = [lastOpenedAt, other.lastOpenedAt].compactMap(\.self).max()
        // The same moment is the same place, which a file and streamed
        // pages word differently. The copy's words stay, or two devices
        // would go on correcting each other.
        if other.placeAt ?? .distantPast >= placeAt ?? .distantPast {
            both.place = other.place
            both.placeAt = other.placeAt
        }
        return both
    }
}

struct SyncedLibrary: Codable, Equatable {
    var version = 1
    /// By `Work.syncKey`.
    var books: [String: SyncedBook] = [:]
    /// What was removed, by `Work.syncKey` or `removalKey(series:)`, and when.
    var removed: [String: Date] = [:]

    static func removalKey(series key: String) -> String { "series:\(key)" }

    func merged(with other: Self) -> Self {
        let removed = removed.merging(other.removed) { max($0, $1) }
        return Self(
            books: books(without: removed).merging(other.books(without: removed)) { $0.merged(with: $1) },
            removed: removed
        )
    }

    /// A series counts from its first chapter here: one found since the
    /// series was removed elsewhere goes with the rest.
    private func books(without removed: [String: Date]) -> [String: SyncedBook] {
        guard !removed.isEmpty else { return books }
        let series = books.mapValues(\.seriesKey)
        var since: [String: Date] = [:]
        for (key, book) in books {
            if let series = series[key] ?? nil { since[series] = min(since[series] ?? .distantFuture, book.addedAt) }
        }
        return books.filter { key, book in
            if let gone = removed[key], gone >= book.addedAt { return false }
            if let series = series[key] ?? nil, let gone = removed[Self.removalKey(series: series)], let since = since[series] {
                return gone < since
            }
            return true
        }
    }
}

extension Work {
    /// What your devices know this book by. Nil for a file added by hand,
    /// which no other device has a way to get.
    var syncKey: String? {
        guard let url = serverURL else { return nil }
        if let entryID, !entryID.isEmpty { return "entry:\(entryID)" }
        return "url:\(url.absoluteString)"
    }

    /// Takes a place read elsewhere, if it was read after this one.
    /// Returns whether it did.
    @discardableResult
    mutating func take(_ book: SyncedBook) -> Bool {
        if sourceRef == nil { sourceRef = book.sourceRef }
        if let opened = book.lastOpenedAt { lastOpenedAt = max(lastOpenedAt ?? .distantPast, opened) }
        guard let readAt = book.placeAt, readAt > SyncedBook(self).placeAt ?? .distantPast else { return false }
        placeAt = readAt
        guard let place = book.place else {
            progress = 0
            locatorJSON = nil
            return true
        }
        progress = isStreamed ? place.progress(ofPages: streamPageCount ?? 0) : place.progress
        // Read from streamed pages there: the page is all there is, and the
        // reader finds it in the file.
        locatorJSON = isStreamed ? nil : place.locator ?? place.page.map { "{\"locations\":{\"position\":\($0)}}" }
        return true
    }
}

// MARK: This device's library

extension LibraryStore {
    /// What this device would tell the others.
    var synced: SyncedLibrary {
        var books: [String: SyncedBook] = [:]
        for work in works {
            guard let key = work.syncKey else { continue }
            let book = SyncedBook(work)
            books[key] = books[key]?.merged(with: book) ?? book
        }
        return SyncedLibrary(books: books, removed: removedBooks)
    }

    /// Where a book's file is, once it is here. One that came from another
    /// device is downloaded the first time it is opened. Nil when there is
    /// nowhere to get it.
    func file(of id: Work.ID) async throws -> URL? {
        guard let work = work(id: id) else { return nil }
        if let file = work.fileURL { return file }
        guard let url = work.acquisitionURL, let source = source(matching: url) else { return nil }
        let name = try await OPDSClient(source: source).download(from: url, named: OPDSClient.filename(for: work, url: url))
        setFile(name, for: id)
        let file = Paths.books.appendingPathComponent(name)
        if work.sourceRef == nil { setSourceRef(await SourceRef.of(work, at: file), for: id) }
        return file
    }
}
