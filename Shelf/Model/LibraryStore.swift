import Foundation
import Observation

/// The library and the list of sources, persisted as one JSON file.
///
/// Deliberately not SwiftData. A `Codable` file is debuggable with `cat`,
/// has no macros, no schema and no migrations — the right trade while the
/// shape of `Work` is still moving. Swap it for SwiftData once it settles.
@Observable
final class LibraryStore {
    private(set) var works: [Work] = []
    private(set) var sources: [CatalogSource] = []
    /// Logins this phone has asked a server for and not yet been given.
    /// Each becomes an ordinary source once the server's admin says yes.
    private(set) var accessRequests: [AccessRequest] = []
    /// Requests let in while the app has been open, for Discover's
    /// "You're in" and the waiting screen. Not saved: it is news once.
    private(set) var admitted: [AdmittedRequest] = []
    /// The reader's own shelves within the shelf: "Manga", "Summer
    /// reads". Order is the order of the tabs.
    private(set) var collections: [ShelfCollection] = []
    /// A whole series' rating, keyed by `Work.seriesKey`. A book's
    /// rating is on the book; a series of chapters is rated as one
    /// thing, not chapter by chapter.
    private(set) var seriesRatings: [String: Double] = [:]
    /// Ratings restored from a backup for books not on this shelf yet,
    /// keyed by `Work.backupKeys`. Each one moves onto its book when
    /// the book is added again.
    private(set) var pendingRatings: [String: Double] = [:]
    /// A whole series' review, keyed like `seriesRatings`: a book's
    /// words are on the book.
    private(set) var seriesReviews: [String: String] = [:]
    /// Reviews restored from a backup for books not on this shelf yet,
    /// as `pendingRatings` holds ratings.
    private(set) var pendingReviews: [String: String] = [:]
    /// The Profile's Backlog: titles you mean to read, saved from your
    /// sources' catalogs, newest first. See `BacklogItem`.
    private(set) var backlog: [BacklogItem] = []
    /// Books and series taken off the shelf, and when, for your other
    /// devices. Written with the shelf itself, so the two cannot differ.
    @ObservationIgnored private(set) var removedBooks: [String: Date] = [:]
    /// Your place in files you added yourself, on any device, by
    /// `Work.fileID`. Kept so that one added here opens where you left it
    /// elsewhere, with no wait for iCloud.
    @ObservationIgnored private(set) var knownPlaces: [String: SyncedPlace] = [:]

    /// Where the reader is, held back from `works` while you read. See
    /// `setPosition`. Not observed: that is the point of it.
    @ObservationIgnored private var pendingPositions: [Work.ID: PendingPosition] = [:]
    @ObservationIgnored private var positionSave: Task<Void, Never>?

    private struct PendingPosition {
        var progress: Double
        var locatorJSON: String?
        var at: Date
        /// When the place itself last changed.
        var placeAt: Date?
    }

    /// Called after any rating changes, so groups and the backup hear.
    /// Set once by the app.
    @ObservationIgnored var ratingsChanged: (() -> Void)?
    /// Called after the Backlog changes, so the backup hears. Set once
    /// by the app.
    @ObservationIgnored var backlogChanged: (() -> Void)?
    /// A book has a new place, for the server it came from. Called on
    /// every page.
    @ObservationIgnored var placeChanged: (([Work.ID]) -> Void)?
    /// A book added, removed, read or marked, for the iCloud copy.
    @ObservationIgnored var booksChanged: (() -> Void)?
    /// A server added, edited or removed, for the iCloud copy.
    @ObservationIgnored var sourcesChanged: (() -> Void)?

    /// Where an earlier library went that would not open. The one in use
    /// was started empty in its place.
    private(set) var unreadableFile: URL?
    /// The last write failed, so what is on disk is out of date.
    private(set) var saveFailed = false

    @ObservationIgnored private let file: URL

    @ObservationIgnored private let history: ProfileHistory

    init(file: URL = Paths.libraryFile, history: ProfileHistory = ProfileHistory()) {
        self.file = file
        self.history = history
        load()
    }

    // MARK: Reads

    /// Newest first, as the canvas's "Recently logged" shelf shows them.
    var recent: [Work] {
        works.sorted { ($0.lastOpenedAt ?? $0.addedAt) > ($1.lastOpenedAt ?? $1.addedAt) }
    }

    /// The book for the "Reading now" card: furthest along but unfinished.
    var readingNow: Work? {
        works
            .filter { $0.isDownloaded && $0.progress > 0 && $0.progress < 1 }
            .max { ($0.lastOpenedAt ?? .distantPast) < ($1.lastOpenedAt ?? .distantPast) }
    }

    /// The work as it stands, including a reading position not yet
    /// applied to `works`, so a reader that reopens or changes mode
    /// starts where you are rather than where you were.
    func work(id: Work.ID) -> Work? {
        guard var work = works.first(where: { $0.id == id }) else { return nil }
        if let pending = pendingPositions[id] { apply(pending, to: &work) }
        return work
    }

    /// One series' chapters in reading order, first chapter first.
    ///
    /// The same grouping the shelf draws — `seriesKey`, never the name
    /// alone — and the same order its tile uses: numbered chapters by
    /// number, then any without a number in the order they arrived.
    /// The reader walks this to find the chapter after the one open.
    func chapters(inSeries key: String) -> [Work] {
        works
            .filter { $0.seriesKey == key }
            .sorted { a, b in
                switch (a.seriesOrder, b.seriesOrder) {
                case let (x?, y?): x < y
                case (_?, nil): true
                case (nil, _?): false
                default: a.addedAt < b.addedAt
                }
            }
    }

    /// Has this publication already been added?
    ///
    /// Matched on the feed's own entry id first. The acquisition URL is a
    /// poor key: moving the server from http to https, or changing its
    /// host, rewrites every URL in the feed and would silently duplicate
    /// the whole library. The id survives both. URL matching stays as the
    /// fallback for books added before ids were stored, and for feeds
    /// whose ids are not stable.
    func contains(_ entry: OPDSEntry) -> Bool {
        if !entry.id.isEmpty, works.contains(where: { $0.entryID == entry.id }) {
            return true
        }
        guard let url = entry.acquisitionLink?.href else { return false }
        return works.contains { $0.acquisitionURL == url }
    }

    // MARK: Writes

    func add(_ work: Work) {
        var work = work
        claimRatings(for: &work)
        if let place = work.fileID.flatMap({ knownPlaces[$0] }) { work.take(place) }
        if work.sourceRef == nil {
            work.sourceRef = seriesRef(for: work)
        }
        // Added again: later than its removal, by another device's clock too.
        let removals = [work.syncKey, work.seriesKey.map(SyncedLibrary.removalKey(series:))].compactMap { $0.flatMap { removedBooks[$0] } }
        if let removed = removals.max() { work.addedAt = max(work.addedAt, removed.addingTimeInterval(0.001)) }
        works.append(work)
        save()
        booksChanged?()
    }

    /// The stars and words that waited for this book, under every key it
    /// has: one left waiting would go on being sent.
    private func claimRatings(for work: inout Work) {
        let ratings = work.backupKeys.compactMap { pendingRatings.removeValue(forKey: $0) }
        let reviews = work.backupKeys.compactMap { pendingReviews.removeValue(forKey: $0) }
        work.rating = work.rating ?? ratings.first
        work.review = work.review ?? reviews.first
    }

    /// The file of a book that was in the library without one.
    func setFile(_ name: String, for id: Work.ID) {
        guard let index = works.firstIndex(where: { $0.id == id }) else { return }
        works[index].downloadedFilename = name
        save()
    }

    /// The edition a comic chapter belongs to, from the chapters of its
    /// series already on the shelf.
    ///
    /// A manga's ref names the series, not the chapter, so every chapter
    /// of one series carries the same one. That matters because most
    /// chapters are streamed: there is no file on the phone to read a
    /// stamp out of, so a chapter that arrives later — a nightly sync,
    /// a follow still writing — takes the ref its siblings already have.
    ///
    /// Comics only. A light novel's volumes are a series too, but each
    /// volume is its own edition with its own ref.
    private func seriesRef(for work: Work) -> String? {
        guard work.kind == .comic, let key = work.seriesKey else { return nil }
        return works.first { $0.kind == .comic && $0.seriesKey == key && $0.sourceRef != nil }?.sourceRef
    }

    /// Gives every comic chapter without a ref the one its series has.
    /// Returns whether anything changed.
    @discardableResult
    private func shareSeriesRefs() -> Bool {
        var refs: [String: String] = [:]
        for work in works where work.kind == .comic {
            if let key = work.seriesKey, let ref = work.sourceRef, refs[key] == nil { refs[key] = ref }
        }
        var changed = false
        for index in works.indices where works[index].kind == .comic && works[index].sourceRef == nil {
            if let key = works[index].seriesKey, let ref = refs[key] {
                works[index].sourceRef = ref
                changed = true
            }
        }
        return changed
    }

    func update(_ work: Work) {
        guard let index = works.firstIndex(where: { $0.id == work.id }) else { return }
        works[index] = work
        save()
    }

    /// Record where the reader is. `locatorJSON` is what reopens the book on
    /// the right sentence; `progress` only draws the bar.
    ///
    /// The reader calls this on every page, and in a continuous strip a
    /// page goes by every second or two. So the position is held aside
    /// rather than written into `works`: `works` is what the whole app
    /// watches, the shelf under the reader included, and each change
    /// redrew all of it, sorting and grouping every chapter on the
    /// shelf — a tenth of a second, mid-scroll, once a page.
    ///
    /// Held aside, it still reaches the file, a couple of seconds after
    /// the last page, so a crash loses no more than that. It reaches
    /// `works` when the reader calls `flushPosition` on its way out,
    /// when nobody is scrolling. `work(id:)` sees it at once.
    func setPosition(progress: Double, locatorJSON: String?, for id: Work.ID) {
        guard let work = work(id: id) else { return }
        var pending = pendingPositions[id] ?? PendingPosition(progress: 0, locatorJSON: nil, at: Date())
        pending.progress = min(max(progress, 0), 1)
        pending.at = Date()
        // A book reports its place as it opens, too.
        if abs(pending.progress - work.progress) >= 0.0002 { pending.placeAt = Self.later(than: work.placeAt) }
        if let locatorJSON { pending.locatorJSON = locatorJSON }
        pendingPositions[id] = pending
        placeChanged?([id])

        positionSave?.cancel()
        positionSave = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    /// The place just set is one another device was at, and when.
    func datePlace(_ date: Date, for id: Work.ID) {
        pendingPositions[id]?.placeAt = date
    }

    /// The same place, found in the file: no reading on, so nobody is told.
    func setLocator(_ json: String, for id: Work.ID) {
        guard let index = works.firstIndex(where: { $0.id == id }) else { return }
        works[index].locatorJSON = json
        save()
    }

    /// Now, or just after `date` if this clock is behind the one it is
    /// from: a change made after seeing another one is the newer.
    private static func later(than date: Date?) -> Date {
        max(Date(), (date ?? .distantPast).addingTimeInterval(0.001))
    }

    private func apply(_ pending: PendingPosition, to work: inout Work) {
        work.progress = pending.progress
        work.lastOpenedAt = pending.at
        if let locatorJSON = pending.locatorJSON { work.locatorJSON = locatorJSON }
        if let placeAt = pending.placeAt { work.placeAt = placeAt }
    }

    /// Finished or unread, for several books at once: a whole series
    /// from its menu. One write, not one per chapter. Unread drops the
    /// saved position too, so the book opens at the start.
    func setFinished(_ finished: Bool, for ids: [Work.ID]) {
        let wanted = Set(ids)
        let now = Date()
        for index in works.indices where wanted.contains(works[index].id) {
            works[index].progress = finished ? 1 : 0
            works[index].lastOpenedAt = now
            works[index].placeAt = Self.later(than: works[index].placeAt)
            if !finished { works[index].locatorJSON = nil }
        }
        // A position still held back would put the old progress back.
        for id in ids { pendingPositions[id] = nil }
        save()
        placeChanged?(ids)
        booksChanged?()
    }

    /// Puts any held-back reading position into `works` and writes it
    /// out. Called by the reader when it closes or the app leaves the
    /// foreground.
    func flushPosition() {
        positionSave?.cancel()
        positionSave = nil
        guard !pendingPositions.isEmpty else { return }
        for (id, pending) in pendingPositions {
            guard let index = works.firstIndex(where: { $0.id == id }) else { continue }
            apply(pending, to: &works[index])
        }
        pendingPositions = [:]
        save()
        booksChanged?()
    }

    /// Fills in the source ref for books that are already downloaded.
    ///
    /// Reading it at download time only helps books downloaded since.
    /// Everything already on the shelf — and anything added through a
    /// path that short-circuits, like Discover finding the book is
    /// already in the library — would stay unlabelled forever, and a
    /// club would keep insisting you do not have an edition you are
    /// holding. So the shelf is swept once on launch instead of
    /// trusting any single arrival path to have done it.
    @MainActor func backfillSourceRefs() async {
        let pending = works.filter { $0.sourceRef == nil && $0.fileURL != nil }
        for work in pending {
            guard let url = work.fileURL else { continue }
            if let ref = await SourceRef.of(work, at: url) {
                setSourceRef(ref, for: work.id)
            }
        }
        // One downloaded chapter with a stamp labels its whole series,
        // streamed chapters included.
        if shareSeriesRefs() { save() }

        // A series that is only streamed has no file to read. Ask the
        // catalog for one chapter's ComicInfo.xml instead — a range
        // read of a few kilobytes, once per series.
        var asked: Set<String> = []
        for work in works where work.kind == .comic && work.sourceRef == nil && work.fileURL == nil {
            guard let key = work.seriesKey, !asked.contains(key), let url = work.acquisitionURL else { continue }
            asked.insert(key)
            if let ref = await SourceRef.readRemote(url, authorization: source(matching: url)?.authorizationHeader) {
                setSourceRef(ref, for: work.id)
            }
        }
    }

    /// Finds the fingerprint of each file you added before they were kept,
    /// for your other devices to know it by.
    @MainActor func identifyFiles() async {
        var found: [Work.ID: String] = [:]
        for work in works where work.fileID == nil && work.serverURL == nil {
            guard let file = work.fileURL else { continue }
            found[work.id] = await SourceRef.fingerprint(of: file)
        }
        guard !found.isEmpty else { return }
        for index in works.indices { works[index].fileID = works[index].fileID ?? found[works[index].id] }
        save()
        booksChanged?()
    }

    /// Records the source a downloaded copy came from.
    ///
    /// Written once, when the book is first opened and its package
    /// document can be read. Nothing re-reads it afterwards.
    func setSourceRef(_ ref: String?, for id: Work.ID) {
        guard
            let ref,
            let index = works.firstIndex(where: { $0.id == id }),
            works[index].sourceRef != ref
        else { return }
        works[index].sourceRef = ref
        shareSeriesRefs()
        save()
    }

    func setRating(_ rating: Double?, for id: Work.ID) {
        guard let index = works.firstIndex(where: { $0.id == id }) else { return }
        if rating == nil, works[index].rating != nil { history.record(Forgotten.key(rating: works[index].backupKey)) }
        works[index].rating = rating
        save()
        ratingsChanged?()
    }

    /// Rate and review: the stars and the words together, as one save.
    func setReview(_ text: String?, rating: Double?, for id: Work.ID) {
        guard let index = works.firstIndex(where: { $0.id == id }) else { return }
        let clean = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = works[index].backupKey
        if rating == nil, works[index].rating != nil { history.record(Forgotten.key(rating: key)) }
        if clean?.isEmpty != false, works[index].review != nil { history.record(Forgotten.key(review: key)) }
        works[index].review = clean?.isEmpty == false ? clean : nil
        works[index].reviewedAt = works[index].review == nil ? nil : Date()
        works[index].rating = rating
        save()
        ratingsChanged?()
    }

    func setSeriesRating(_ rating: Double?, forSeries key: String) {
        if rating == nil, seriesRatings[key] != nil { history.record(Forgotten.key(rating: Work.seriesBackupKey(key))) }
        seriesRatings[key] = rating
        save()
        ratingsChanged?()
    }

    /// Rate and review a whole series: the stars and the words together.
    func setSeriesReview(_ text: String?, rating: Double?, forSeries key: String) {
        let clean = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        let backupKey = Work.seriesBackupKey(key)
        if rating == nil, seriesRatings[key] != nil { history.record(Forgotten.key(rating: backupKey)) }
        if clean?.isEmpty != false, seriesReviews[key] != nil { history.record(Forgotten.key(review: backupKey)) }
        seriesReviews[key] = clean?.isEmpty == false ? clean : nil
        seriesRatings[key] = rating
        save()
        ratingsChanged?()
    }

    /// Every rating, keyed so it survives a reinstall: for the backup.
    func backupRatings() -> [String: Double] {
        var ratings = pendingRatings
        for work in works {
            if let rating = work.rating { ratings[work.backupKey] = rating }
        }
        for (key, rating) in seriesRatings { ratings[Work.seriesBackupKey(key)] = rating }
        return ratings
    }

    /// Ratings from a backup. Each lands on its book or series if the
    /// shelf has it, and waits for it otherwise.
    func restoreRatings(_ ratings: [String: Double]) {
        for (key, rating) in ratings {
            if key.hasPrefix("series:") {
                seriesRatings[String(key.dropFirst("series:".count))] = rating
            } else if let index = works.firstIndex(where: { $0.backupKeys.contains(key) }) {
                works[index].rating = rating
            } else {
                pendingRatings[key] = rating
            }
        }
        save()
        ratingsChanged?()
    }

    /// Every review, keyed as `backupRatings` keys ratings.
    func backupReviews() -> [String: String] {
        var reviews = pendingReviews
        for work in works {
            if let review = work.review { reviews[work.backupKey] = review }
        }
        for (key, review) in seriesReviews { reviews[Work.seriesBackupKey(key)] = review }
        return reviews
    }

    /// Reviews from a backup, as `restoreRatings` takes ratings. A
    /// review already written on this phone is kept.
    func restoreReviews(_ reviews: [String: String]) {
        for (key, review) in reviews {
            if key.hasPrefix("series:") {
                let series = String(key.dropFirst("series:".count))
                if seriesReviews[series] == nil { seriesReviews[series] = review }
            } else if let index = works.firstIndex(where: { $0.backupKeys.contains(key) }) {
                if works[index].review == nil { works[index].review = review }
            } else {
                pendingReviews[key] = review
            }
        }
        save()
    }

    /// The keys each book on the shelf answers to in a backup, in the
    /// order of `works`. A key two books could answer to, which happens
    /// with a title, goes to the one that has nothing steadier.
    var backupKeys: [[String]] {
        let keys = works.map(\.backupKeys)
        var owners: [String: Int] = [:]
        for (index, own) in keys.enumerated() where owners[own[0]] == nil { owners[own[0]] = index }
        for (index, own) in keys.enumerated() {
            for key in own where owners[key] == nil { owners[key] = index }
        }
        return keys.enumerated().map { index, own in
            let its = own.filter { owners[$0] == index }
            return its.isEmpty ? [own[0]] : its
        }
    }

    /// Ratings, reviews and Backlog, once another device's have been
    /// merged with these. What is for a book not on this shelf waits for it.
    func takeRatings(_ ratings: [String: Double], reviews: [String: String], backlog merged: [BacklogItem]) {
        var works = works, waitingRatings = ratings, waitingReviews = reviews
        for (index, keys) in backupKeys.enumerated() {
            works[index].rating = keys.lazy.compactMap { ratings[$0] }.first
            works[index].review = keys.lazy.compactMap { reviews[$0] }.first
            if works[index].review == nil { works[index].reviewedAt = nil }
            for key in keys {
                waitingRatings[key] = nil
                waitingReviews[key] = nil
            }
        }
        func series<Value>(_ values: inout [String: Value]) -> [String: Value] {
            let prefix = Work.seriesBackupKey("")
            let own = values.filter { $0.key.hasPrefix(prefix) }
            for key in own.keys { values[key] = nil }
            return Dictionary(uniqueKeysWithValues: own.map { (String($0.key.dropFirst(prefix.count)), $0.value) })
        }
        let ofSeries = (ratings: series(&waitingRatings), reviews: series(&waitingReviews))
        // The backup's items have their blurbs cut short; these do not.
        let backlog = merged.map { item in self.backlog.first { $0.id == item.id } ?? item }

        // Every write redraws the shelf, and most syncs bring nothing.
        let isNew = works != self.works || ofSeries.ratings != seriesRatings || ofSeries.reviews != seriesReviews
        guard isNew || waitingRatings != pendingRatings || waitingReviews != pendingReviews || backlog != self.backlog else { return }
        self.works = works
        seriesRatings = ofSeries.ratings
        seriesReviews = ofSeries.reviews
        pendingRatings = waitingRatings
        pendingReviews = waitingReviews
        self.backlog = backlog
        save()
        if isNew { ratingsChanged?() }
    }

    /// The stars for whatever on the shelf has this source ref: its own,
    /// or its series' for a chapter rated as part of one.
    func rating(forSourceRef ref: String) -> Double? {
        guard let work = works.first(where: { $0.sourceRef == ref }) else { return nil }
        return work.rating ?? work.seriesKey.flatMap { seriesRatings[$0] }
    }

    // MARK: Backlog

    func addToBacklog(_ item: BacklogItem) {
        guard !backlog.contains(where: { $0.id == item.id }) else { return }
        backlog.insert(item, at: 0)
        save()
        backlogChanged?()
    }

    func removeFromBacklog(_ id: BacklogItem.ID) {
        backlog.removeAll { $0.id == id }
        history.record(Forgotten.key(backlog: id))
        save()
        backlogChanged?()
    }

    /// A backup's Backlog, merged into this phone's: nothing here is
    /// lost, and nothing is listed twice.
    func restoreBacklog(_ items: [BacklogItem]) {
        let known = Set(backlog.map(\.id))
        backlog += items.filter { !known.contains($0.id) }
        backlog.sort { $0.addedAt > $1.addedAt }
        save()
    }

    // MARK: Collections

    @discardableResult
    func addCollection(named name: String) -> ShelfCollection {
        let collection = ShelfCollection(name: name.trimmingCharacters(in: .whitespacesAndNewlines))
        collections.append(collection)
        save()
        return collection
    }

    func renameCollection(_ id: ShelfCollection.ID, to name: String) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        collections[i].name = name
        save()
    }

    func removeCollection(_ id: ShelfCollection.ID) {
        collections.removeAll { $0.id == id }
        save()
    }

    /// The order of the collections, which is the order of the tabs on
    /// the shelf.
    func moveCollections(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.sorted().map { collections[$0] }
        var rest = collections.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let at = destination - source.filter { $0 < destination }.count
        rest.insert(contentsOf: moving, at: min(max(at, 0), rest.count))
        collections = rest
        save()
    }

    /// Puts a shelf item in or takes it out of a collection. Items are
    /// keyed the way the shelf keys its tiles: `book-<id>` or
    /// `series-<key>`.
    func setItem(_ item: String, in id: ShelfCollection.ID, included: Bool) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        collections[i].items.removeAll { $0 == item }
        if included { collections[i].items.append(item) }
        save()
    }

    // MARK: Covers and tags

    /// Saves a picture as the book's cover, replacing any earlier one.
    func setCover(_ data: Data?, for id: Work.ID) {
        guard let index = works.firstIndex(where: { $0.id == id }) else { return }
        if let old = works[index].customCover {
            try? FileManager.default.removeItem(at: Paths.covers.appendingPathComponent(old))
        }
        works[index].customCover = nil
        if let data {
            let name = "\(UUID().uuidString).jpg"
            if (try? data.write(to: Paths.covers.appendingPathComponent(name), options: .atomic)) != nil {
                works[index].customCover = name
            }
        }
        save()
    }

    /// A cover already written to `Paths.covers`, for a book that had
    /// none.
    func useCover(named name: String, for id: Work.ID) {
        guard let index = works.firstIndex(where: { $0.id == id }), works[index].customCover == nil else {
            try? FileManager.default.removeItem(at: Paths.covers.appendingPathComponent(name))
            return
        }
        works[index].customCover = name
        save()
    }

    func setTags(_ tags: [String], for id: Work.ID) {
        guard let index = works.firstIndex(where: { $0.id == id }) else { return }
        let clean = tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        works[index].tags = clean.isEmpty ? nil : clean
        save()
    }

    func remove(_ work: Work) {
        if let file = work.fileURL { try? FileManager.default.removeItem(at: file) }
        works.removeAll { $0.id == work.id }
        if let key = work.syncKey { removedBooks[key] = Self.later(than: work.addedAt) }
        save()
        booksChanged?()
    }

    /// Every chapter of one series, in one step.
    ///
    /// A series is a group on the shelf but a chapter is the only
    /// thing with a detail screen, so without this the only way out of
    /// a four-hundred-chapter series is four hundred removals that the
    /// interface does not even offer a route to.
    ///
    /// Keyed, not named — see `Work.seriesKey`. Removing "Black
    /// Clover" by name would take a second source's copy with it.
    func removeSeries(key: String) {
        let chapters = works.filter { $0.seriesKey == key }
        for file in chapters.compactMap(\.fileURL) { try? FileManager.default.removeItem(at: file) }
        works.removeAll { $0.seriesKey == key }
        if chapters.contains(where: { $0.syncKey != nil }) {
            removedBooks[SyncedLibrary.removalKey(series: key)] = Self.later(than: chapters.map(\.addedAt).max())
        }
        save()
        booksChanged?()
    }

    // MARK: Your other devices

    /// The library once another device's has been merged with this one.
    /// Returns the books whose place is now one read elsewhere.
    ///
    /// A book from a server this device does not have is left out: there
    /// would be no opening it. It stays in the copy, and comes when the
    /// server does.
    func takeBooks(_ merged: SyncedLibrary) -> [Work] {
        let isNews = merged.places ?? [:] != knownPlaces
        removedBooks = merged.removed
        knownPlaces = merged.places ?? [:]
        var works = works, moved: [Work] = [], known: Set<String> = []
        for index in works.indices {
            guard let key = works[index].syncKey else {
                if let place = works[index].fileID.flatMap({ merged.places?[$0] }), works[index].take(place) { moved.append(works[index]) }
                continue
            }
            guard let book = merged.books[key] else { continue }
            known.insert(key)
            // Added again elsewhere after a removal: with its old date here, the
            // removal would go on taking the chapters found on this device.
            works[index].addedAt = book.addedAt
            if works[index].sourceRef == nil { works[index].sourceRef = book.sourceRef }
            if works[index].take(book.reading) { moved.append(works[index]) }
        }
        let gone = works.filter { work in work.syncKey.map { merged.books[$0] == nil } ?? false }
        let ids = Set(gone.map(\.id))
        works.removeAll { ids.contains($0.id) }
        for (key, book) in merged.books where !known.contains(key) {
            var work = book.makeWork()
            guard let url = work.serverURL, source(matching: url) != nil else { continue }
            claimRatings(for: &work)
            works.append(work)
        }
        // Every write redraws the shelf, and most syncs bring nothing.
        guard works != self.works else {
            if isNews { save() }
            return []
        }
        self.works = works
        save()
        for file in gone.compactMap(\.fileURL) { try? FileManager.default.removeItem(at: file) }
        return moved
    }

    /// For another Apple account, which removed none of these books and was
    /// at none of these places.
    func forgetOtherDevices() {
        removedBooks = [:]
        knownPlaces = [:]
        save()
    }

    // MARK: Sources

    /// Saves an edited source. A nil password leaves the stored one.
    func updateSource(_ source: CatalogSource, password: String?) {
        guard let i = sources.firstIndex(where: { $0.id == source.id }) else { return }
        let password = password ?? Credentials.password(for: source.credentialKey)
        let old = sources[i]
        sources[i] = Self.underItsOwnLogin(source, was: old)
        if !sources[i].isSameServer(as: old) { recordReplacement(of: old, by: sources[i]) }
        if let password { Credentials.save(password: password, for: sources[i].credentialKey) }
        save()
        sourcesChanged?()
    }

    /// A source signed in as someone else, under a new id. Its password is
    /// synchronised under the old one, and another device may still be
    /// signing in with that and the old name.
    private static func underItsOwnLogin(_ source: CatalogSource, was old: CatalogSource) -> CatalogSource {
        guard let name = old.username, !name.isEmpty, name != source.username else { return source }
        DiscoverCache.forget(old)
        return CatalogSource(name: source.name, rootURL: source.rootURL, username: source.username)
    }

    /// Another address or login is another server to your other devices:
    /// the old one gone, and this one added.
    private func recordReplacement(of old: CatalogSource, by new: CatalogSource) {
        if new.id != old.id { history.record(Forgotten.key(source: old.id)) }
        if !sources.contains(where: { $0.isSameServer(as: old) }) { history.record(Forgotten.key(server: old)) }
        history.record(Forgotten.key(added: new))
    }

    /// `byReader` is false for the one a new install starts with: adding
    /// that must not bring it back where it was removed.
    func addSource(_ source: CatalogSource, password: String?, byReader: Bool = true) {
        sources.append(source)
        if byReader { history.record(Forgotten.key(added: source)) }
        if let password { Credentials.save(password: password, for: source.credentialKey) }
        save()
        sourcesChanged?()
    }

    /// Your servers, once another device's have been merged with these.
    /// Their passwords come through iCloud Keychain under the same id, so
    /// nothing is asked for here; one that does not arrive leaves the
    /// server asking you to sign in.
    func takeSources(_ merged: [CatalogSource]) {
        guard merged != sources else { return }
        for gone in sources where !merged.contains(where: { $0.id == gone.id }) { DiscoverCache.forget(gone) }
        sources = merged
        save()
    }

    /// Which source serves this URL, so cover loading can reuse its
    /// credentials. Matched on origin: a catalog's artwork and its feed are
    /// served by the same host.
    func source(matching url: URL) -> CatalogSource? {
        sources.first { $0.serves(url) }
    }

    /// Signs an existing source in as someone else: a new account on the
    /// same server replaces the login, and the source keeps its place.
    func signIn(_ source: CatalogSource, username: String?, password: String?) {
        guard let index = sources.firstIndex(where: { $0.id == source.id }) else { return }
        let old = sources[index]
        var signedIn = old
        signedIn.username = username
        signedIn = Self.underItsOwnLogin(signedIn, was: old)
        sources[index] = signedIn
        recordReplacement(of: old, by: signedIn)
        if let password {
            Credentials.save(password: password, for: signedIn.credentialKey)
        } else {
            Credentials.delete(signedIn.credentialKey)
        }
        save()
        sourcesChanged?()
    }

    /// The phone made up the password; it waits in the Keychain under the
    /// source it will become, so approving needs nothing more from anyone.
    func addAccessRequest(_ request: AccessRequest, password: String) {
        Credentials.save(password: password, for: request.source.credentialKey)
        accessRequests.removeAll { $0.id == request.id }
        accessRequests.append(request)
        save()
    }

    func setAccessStatus(_ status: AccessRequest.Status, for id: String) {
        guard let index = accessRequests.firstIndex(where: { $0.id == id }) else { return }
        accessRequests[index].status = status
        save()
    }

    /// Approved: the request becomes the source, password and all.
    ///
    /// Once only. Sources and Discover both check on a waiting request,
    /// and two checks that met at the server both came back "approved":
    /// the server was added twice under one id, so editing either edited
    /// both and Discover drew every book twice.
    func admit(_ request: AccessRequest, name: String) {
        guard accessRequests.contains(where: { $0.id == request.id }),
              !sources.contains(where: { $0.id == request.source.id })
        else { return }
        accessRequests.removeAll { $0.id == request.id }
        var source = request.source
        source.name = name
        sources.append(source)
        history.record(Forgotten.key(added: source))
        admitted.append(AdmittedRequest(id: request.id, source: source, askedAt: request.askedAt, admittedAt: Date()))
        save()
        sourcesChanged?()
    }

    /// "You're in" has been seen: Discover's card goes.
    func markAdmittedSeen(_ id: String) {
        guard let index = admitted.firstIndex(where: { $0.id == id }), !admitted[index].seen else { return }
        admitted[index].seen = true
    }

    func removeAccessRequest(_ request: AccessRequest) {
        Credentials.delete(request.source.credentialKey)
        accessRequests.removeAll { $0.id == request.id }
        save()
    }

    func removeSource(_ source: CatalogSource) {
        Credentials.delete(source.credentialKey)
        DiscoverCache.forget(source)
        sources.removeAll { $0.id == source.id }
        history.record(Forgotten.key(source: source.id))
        // Not when it was in the list twice: the other one stays.
        if !sources.contains(where: { $0.isSameServer(as: source) }) {
            history.record(Forgotten.key(server: source))
        }
        save()
        sourcesChanged?()
    }

    // MARK: Persistence

    /// Sources that share an id, pulled apart: each after the first gets
    /// an id of its own and a copy of the password, so the two can be
    /// edited, or one removed, without the other. They came from a
    /// request let in twice; see `admit`.
    private static func separated(_ sources: [CatalogSource]) -> [CatalogSource] {
        var seen: Set<UUID> = []
        return sources.map { source in
            guard seen.insert(source.id).inserted else {
                let own = CatalogSource(name: source.name, rootURL: source.rootURL, username: source.username)
                if let password = Credentials.password(for: source.credentialKey) {
                    Credentials.save(password: password, for: own.credentialKey)
                }
                return own
            }
            return source
        }
    }

    private struct Snapshot: Codable {
        var works: [Work]
        var sources: [CatalogSource]
        /// Optional so a library file written before this existed loads.
        var accessRequests: [AccessRequest]?
        var collections: [ShelfCollection]?
        var seriesRatings: [String: Double]?
        var pendingRatings: [String: Double]?
        var seriesReviews: [String: String]?
        var pendingReviews: [String: String]?
        var backlog: [BacklogItem]?
        var removedBooks: [String: Date]?
        var knownPlaces: [String: SyncedPlace]?
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let snapshot: Snapshot
        do {
            snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: file))
        } catch {
            setAside()
            return
        }
        // Chapters downloaded before the shelf knew about series keep
        // their summary, and the series is in it. Filled in on load
        // rather than migrated: it costs a string scan per book and
        // means there is no version of this to get wrong.
        // Every row is kept, streamed ones included.
        //
        // This used to drop them on load. That was right while a
        // separate `Series` model owned manga and a streamed row was
        // a leftover pointer at a manga server. `Series` is gone: a
        // chapter is a file in the catalog, and a row that streams it
        // is the ordinary way to have one on the shelf. Filtering
        // them here emptied the shelf of a whole followed series
        // every time the app was relaunched.
        works = snapshot.works
        works = works.map { work in
            guard work.seriesTitle == nil else { return work }
            var filled = work
            filled.seriesTitle = SeriesNaming.series(fromTitle: work.title)
                ?? SeriesNaming.series(fromSummary: work.summary)
            filled.seriesOrder = filled.seriesOrder ?? SeriesNaming.order(fromTitle: work.title)
            return filled
        }
        sources = Self.separated(snapshot.sources)
        accessRequests = snapshot.accessRequests ?? []
        collections = snapshot.collections ?? []
        seriesRatings = snapshot.seriesRatings ?? [:]
        pendingRatings = snapshot.pendingRatings ?? [:]
        seriesReviews = snapshot.seriesReviews ?? [:]
        pendingReviews = snapshot.pendingReviews ?? [:]
        backlog = snapshot.backlog ?? []
        removedBooks = snapshot.removedBooks ?? [:]
        knownPlaces = snapshot.knownPlaces ?? [:]
        // Pulled-apart sources keep their new ids from now on.
        if sources.map(\.id) != snapshot.sources.map(\.id) { save() }
    }

    /// The reader has been told.
    func dismissUnreadableFile() { unreadableFile = nil }

    /// Moves a library that would not open out of the way of the next
    /// save, which would write an empty one over it.
    private func setAside() {
        let kept = file.deletingLastPathComponent()
            .appendingPathComponent("library-unreadable-\(Int(Date().timeIntervalSince1970)).json")
        do {
            try FileManager.default.moveItem(at: file, to: kept)
            unreadableFile = kept
        } catch {
            // It stays put, and is safe there: a save replaces the file,
            // which takes the same permission as moving it.
            unreadableFile = file
        }
    }

    /// Writes the library out, off the main thread.
    ///
    /// The file is every work on the shelf — a few megabytes once a
    /// long manga is followed chapter by chapter — and encoding it took
    /// longer than a frame. Done on the main thread, the position save
    /// the reader makes as you read was a hitch in the scroll once a
    /// second. Taking the snapshot here is cheap (the arrays are copied
    /// on write, so at most `works` is copied, to lay a held-back
    /// reading position over it); the encoding and the write go
    /// to a serial queue, in order. A snapshot that a newer one has
    /// overtaken by the time its turn comes is skipped: the newer one
    /// says everything it would have.
    private func save() {
        var works = works
        if !pendingPositions.isEmpty {
            for index in works.indices {
                if let pending = pendingPositions[works[index].id] { apply(pending, to: &works[index]) }
            }
        }
        let snapshot = Snapshot(
            works: works, sources: sources, accessRequests: accessRequests, collections: collections,
            seriesRatings: seriesRatings, pendingRatings: pendingRatings,
            seriesReviews: seriesReviews, pendingReviews: pendingReviews, backlog: backlog,
            removedBooks: removedBooks, knownPlaces: knownPlaces
        )
        let generation = writer.next()
        writer.queue.async { [writer, file] in
            guard writer.isLatest(generation) else { return }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            var failed = false
            do { try encoder.encode(snapshot).write(to: file, options: .atomic) } catch { failed = true }
            DispatchQueue.main.async { [weak self] in
                if let self, saveFailed != failed { saveFailed = failed }
            }
        }
    }

    /// Waits for any write still queued, and tries a failed one again.
    /// For the window closing and the app quitting.
    func finishWriting() {
        if saveFailed { save() }
        writer.queue.sync {}
    }

    /// The one queue every library write goes through, and the count
    /// that lets a write see it has been overtaken.
    @ObservationIgnored private let writer = Writer()

    private final class Writer: @unchecked Sendable {
        let queue = DispatchQueue(label: "shelf.library.save", qos: .utility)
        private let lock = NSLock()
        private var latest = 0

        func next() -> Int {
            lock.lock(); defer { lock.unlock() }
            latest += 1
            return latest
        }

        func isLatest(_ generation: Int) -> Bool {
            lock.lock(); defer { lock.unlock() }
            return generation == latest
        }
    }
}

/// One of the reader's own shelves.
struct ShelfCollection: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var items: [String] = []
}
