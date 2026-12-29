import Foundation
import Observation

/// Keeps your place in a book on the Shelf server the book came from, so
/// that you can carry on with it on another device.
///
/// Only for a server you are signed in to, and only one that says it
/// keeps places: nothing is sent to any other. The place read last wins.
/// It is looked up when a book opens and never while one is open, so the
/// page never moves under you. An answer that comes once the book is open
/// is only offered (`late`).
///
/// Times go to and from the server as how long ago, so two devices whose
/// clocks disagree still agree on which place is the later one.
@Observable
@MainActor
final class PlaceSync {
    private(set) var isOn: Bool
    /// Turned off, with a server that could not be reached to delete from.
    private(set) var isDeleting = false

    /// A later place than this device's, from another one.
    struct Found {
        let place: ReadingPlace
        fileprivate let readAt: Date
    }

    private struct Saved: Codable {
        /// By `key(of:)`: the address and the login, so that someone else
        /// signing in starts with nothing of yours.
        var servers: [String: Server] = [:]
        /// Servers whose places are still to be deleted.
        var deleting: Set<String> = []
    }

    private struct Server: Codable {
        /// This device's name on that server, to know its own places by.
        var writer = UUID().uuidString
        /// When each book was last read here, by its id in the catalog.
        var readAt: [String: Date] = [:]
        /// Books read since the server last heard.
        var waiting: Set<String> = []
    }

    /// The server a book came from and what it calls the book.
    private struct Book {
        let id: String
        let source: CatalogSource
        let key: String
    }

    static let onKey = "reader.keepPlace"

    @ObservationIgnored private let store: LibraryStore
    @ObservationIgnored private let file: URL
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let clock: () -> Date
    /// How often a place is sent while you read.
    @ObservationIgnored private let pace: Duration
    /// How long a book waits for the server before it opens without it.
    @ObservationIgnored private let patience: Duration
    @ObservationIgnored private let session: URLSession

    /// Read when first needed, which is after the phone is unlocked: iOS
    /// can start the app before that, when the file cannot be read.
    @ObservationIgnored private lazy var saved = load()
    /// Where each open book was when it opened, or when you last read on.
    @ObservationIgnored private var opened: [Work.ID: ReadingPlace] = [:]
    /// Whether each server keeps places, and when it said so.
    @ObservationIgnored private var keeps: [String: (yes: Bool, asked: Date)] = [:]
    /// Books whose later place is still being asked for.
    @ObservationIgnored private var lookups: [Work.ID: Task<Found?, Never>] = [:]
    @ObservationIgnored private var nextSend: Task<Void, Never>?
    @ObservationIgnored private var sending: Task<Void, Never>?

    init(
        store: LibraryStore,
        file: URL = Paths.support.appendingPathComponent("places.json"),
        defaults: UserDefaults = .standard,
        clock: @escaping () -> Date = { Date() },
        pace: Duration = .seconds(20),
        patience: Duration = .seconds(1.5),
        session: URLSession = .app
    ) {
        self.store = store
        self.file = file
        self.defaults = defaults
        self.clock = clock
        self.pace = pace
        self.patience = patience
        self.session = session
        isOn = defaults.object(forKey: Self.onKey) as? Bool ?? true
    }

    // MARK: Opening a book

    /// The place to open at, if another device read this book after this
    /// one did. Nil if it did not, or if the server takes too long: its
    /// answer is then `late`.
    func latest(for id: Work.ID) async -> Found? {
        guard let work = store.work(id: id), let book = book(of: work) else { return nil }
        let readHere = readAt(work, book)
        let lookup = Task { await find(book, readAfter: readHere) }
        lookups[id]?.cancel()
        lookups[id] = lookup

        let (answers, answer) = AsyncStream<(found: Found?, isLate: Bool)>.makeStream()
        Task { answer.yield((await lookup.value, false)) }
        let wait = Task { [patience] in
            try? await Task.sleep(for: patience)
            answer.yield((nil, true))
        }
        defer { wait.cancel() }
        guard let first = await answers.first(where: { _ in true }), !first.isLate else { return nil }
        if lookups[id] == lookup { lookups[id] = nil }
        return first.found
    }

    /// What `latest` gave up waiting for, once the server has said. Nil if
    /// it had answered in time, if there is no later place, or if the book
    /// is there already. Going to it is reading, like turning a page.
    func late(for id: Work.ID) async -> ReadingPlace? {
        guard let lookup = lookups[id] else { return nil }
        let found = await lookup.value
        if lookups[id] == lookup { lookups[id] = nil }
        guard let found, let work = store.work(id: id), !work.place.isSameSpot(as: found.place) else { return nil }
        return found.place
    }

    private func find(_ book: Book, readAfter readHere: Date?) async -> Found? {
        // A server that cannot be reached is no reason to keep a book
        // shut: it opens at this device's place.
        guard (try? await keepsPlaces(book.source, key: book.key)) == true,
              let theirs = try? await client(for: book.source).place(in: book.id),
              theirs.writer != saved.servers[book.key]?.writer
        else { return nil }
        let readAt = clock().addingTimeInterval(-theirs.ago / 1000)
        if let readHere, readHere >= readAt { return nil }
        return Found(place: theirs.place, readAt: readAt)
    }

    /// When the book was last read here, or nil if it never was.
    private func readAt(_ work: Work, _ book: Book) -> Date? {
        saved.servers[book.key]?.readAt[book.id] ?? (work.isStarted ? work.lastOpenedAt : nil)
    }

    /// The reader has gone to `found`, and saved it as this device's place.
    func took(_ found: Found, for id: Work.ID) {
        guard let work = store.work(id: id), let book = book(of: work) else { return }
        store.datePlace(found.readAt, for: id)
        saved.servers[book.key, default: Server()].readAt[book.id] = found.readAt
        saved.servers[book.key]?.waiting.remove(book.id)
        save()
    }

    /// Places that came with the library from another device, which sends
    /// them to the server itself.
    func took(_ works: [Work]) {
        for work in works {
            guard let book = book(of: work), let readAt = work.placeAt else { continue }
            saved.servers[book.key, default: Server()].readAt[book.id] = readAt
            saved.servers[book.key]?.waiting.remove(book.id)
        }
        save()
    }

    /// A book is on screen at `place`. Until it moves from there it has
    /// not been read, and a later place on the server stands.
    func opened(_ id: Work.ID, at place: ReadingPlace) {
        guard let work = store.work(id: id), let book = book(of: work) else { return }
        opened[id] = place
        // Fixed now: `lastOpenedAt` also moves when nothing is read.
        saved.servers[book.key, default: Server()].readAt[book.id] = readAt(work, book)
    }

    func closed(_ id: Work.ID) async {
        opened[id] = nil
        lookups.removeValue(forKey: id)?.cancel()
        await send()
    }

    // MARK: Reading

    /// The library has a new place for these books: a page turned, or a
    /// series marked finished or unread.
    func moved(_ ids: [Work.ID]) {
        var hasMoved = false, isNew = false
        for id in ids {
            guard let work = store.work(id: id), let book = book(of: work) else { continue }
            if let last = opened[id] {
                if work.place.isSameSpot(as: last) { continue }
                opened[id] = work.place
            }
            saved.servers[book.key, default: Server()].readAt[book.id] = clock()
            hasMoved = true
            if saved.servers[book.key]?.waiting.insert(book.id).inserted == true { isNew = true }
        }
        // A page turned in a book already waiting is written by `send`.
        if isNew { save() }

        guard hasMoved, nextSend == nil else { return }
        nextSend = Task { [weak self, pace] in
            try? await Task.sleep(for: pace)
            guard !Task.isCancelled else { return }
            self?.nextSend = nil
            await self?.send()
        }
    }

    /// Sends what is waiting. What cannot be sent goes on waiting, for
    /// the next page turned or the next time the app is opened.
    func send() async {
        // One at a time, so an older place never lands after a newer one.
        let task = Task { [sending] in
            await sending?.value
            // Until a slow server has said where another device got to, a
            // place sent from here would replace that one.
            for lookup in lookups.values { _ = await lookup.value }
            await deleteWaiting()
            await sendWaiting()
        }
        sending = task
        await task.value
    }

    private func sendWaiting() async {
        // With the server off for hours, the file must still say when each
        // book was last read, not when it was first.
        if saved.servers.values.contains(where: { !$0.waiting.isEmpty }) { save() }
        for source in store.sources where isOn && isSignedIn(source) {
            let key = key(of: source)
            guard let waiting = saved.servers[key]?.waiting, !waiting.isEmpty,
                  let keeps = try? await keepsPlaces(source, key: key)
            else { continue }
            guard keeps else {
                saved.servers[key] = nil
                save()
                continue
            }
            let batches = batches(for: source)
            // Without books taken off the shelf since.
            saved.servers[key]?.waiting.formIntersection(batches.flatMap(\.places).map(\.book))
            let readAt = saved.servers[key]?.readAt ?? [:]
            for batch in batches where isOn {
                do { try await batch.send() } catch { break }
                // One read on since goes again.
                for book in batch.places.map(\.book) where saved.servers[key]?.readAt[book] == readAt[book] {
                    saved.servers[key]?.waiting.remove(book)
                }
            }
            save()
        }
    }

    /// Places for one server, no more than it takes at once.
    struct Batch {
        let client: AccountsClient
        let writer: String
        let places: [AccountsClient.SentPlace]

        func send() async throws {
            try await client.savePlaces(places, writer: writer)
        }
    }

    /// What is waiting for a server.
    func batches(for source: CatalogSource) -> [Batch] {
        let key = key(of: source), now = clock()
        guard let server = saved.servers[key], !server.waiting.isEmpty else { return [] }
        let places = store.works.compactMap { work -> AccountsClient.SentPlace? in
            guard let id = work.entryID, server.waiting.contains(id), book(of: work)?.key == key,
                  let place = store.work(id: work.id)?.place
            else { return nil }
            return AccountsClient.SentPlace(book: id, place: place, ago: now.timeIntervalSince(server.readAt[id] ?? now) * 1000)
        }
        return stride(from: 0, to: places.count, by: 50).map { start in
            Batch(client: client(for: source), writer: server.writer, places: Array(places[start ..< min(start + 50, places.count)]))
        }
    }

    /// Whether the server has said, since the app started, that it keeps
    /// places.
    func isKnownToKeepPlaces(_ source: CatalogSource) -> Bool { keeps[key(of: source)]?.yes == true }

    // MARK: The switch

    /// Turning it off deletes this login's places from every server.
    func setOn(_ on: Bool) async {
        isOn = on
        lookups.values.forEach { $0.cancel() }
        lookups = [:]
        defaults.set(on, forKey: Self.onKey)
        nextSend?.cancel()
        nextSend = nil
        saved.servers = [:]
        saved.deleting = on ? [] : Set(store.sources.filter(isSignedIn).map(key))
        save()
        await send()
    }

    private func deleteWaiting() async {
        for source in store.sources where saved.deleting.contains(key(of: source)) {
            let key = key(of: source)
            guard let keeps = try? await keepsPlaces(source, key: key) else { continue }
            if keeps {
                guard (try? await client(for: source).deletePlaces()) != nil else { continue }
            }
            saved.deleting.remove(key)
            save()
        }
        isDeleting = store.sources.contains { saved.deleting.contains(key(of: $0)) }
    }

    // MARK: Which books, which servers

    private func book(of work: Work) -> Book? {
        guard isOn, let id = work.entryID, !id.isEmpty, id.utf16.count <= 1000,
              let url = work.serverURL, let source = store.source(matching: url), isSignedIn(source)
        else { return nil }
        return Book(id: id, source: source, key: key(of: source))
    }

    private func client(for source: CatalogSource) -> AccountsClient { AccountsClient(source: source, session: session) }

    private func isSignedIn(_ source: CatalogSource) -> Bool { source.username?.isEmpty == false }

    private func key(of source: CatalogSource) -> String { Forgotten.digest(of: source) }

    /// Asked once each time the app runs. A no is asked again after ten
    /// minutes, in case the server has been updated.
    private func keepsPlaces(_ source: CatalogSource, key: String) async throws -> Bool {
        if isKnownToKeepPlaces(source) { return true }
        if let answer = keeps[key], clock().timeIntervalSince(answer.asked) < 600 { return false }
        let yes = try await client(for: source).keepsPlaces()
        keeps[key] = (yes, clock())
        return yes
    }

    // MARK: On disk

    private func load() -> Saved {
        guard let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return Saved() }
        return saved
    }

    func save() {
        // One that cannot be written is still in memory, and is written
        // with the next change.
        guard let data = try? JSONEncoder().encode(saved), (try? data.write(to: file, options: .atomic)) != nil else { return }
        // A phone set up from this one's backup is another device, and
        // must not take this one's name.
        var file = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? file.setResourceValues(values)
    }
}

extension AccountsClient {
    struct FoundPlace: Decodable {
        let progress: Double
        let locator: String?
        let page: Int?
        /// The device that sent it.
        let writer: String
        /// How long since it was read, in milliseconds.
        let ago: Double

        var place: ReadingPlace { ReadingPlace(progress: progress, locator: locator, page: page) }
    }

    struct SentPlace {
        let book: String
        let place: ReadingPlace
        let ago: Double
    }

    /// Whether this is a Shelf server that keeps reading places, signed in
    /// to. Throws when there is no telling: it is off, or the login failed.
    func keepsPlaces() async throws -> Bool {
        struct Me: Decodable { let places: Bool? }
        do {
            return try await send(request("GET", "club/accounts/me"), as: Me.self).places == true
        } catch let AccountsError.server(status, _) where status != 401 && status != 429 && status < 500 {
            return false
        } catch is DecodingError {
            return false
        }
    }

    func place(in book: String) async throws -> FoundPlace? {
        struct Answer: Decodable { let place: FoundPlace? }
        return try await send(request("POST", "club/accounts/me/places/find", body: ["book": book]), as: Answer.self).place
    }

    /// The server leaves out any that another device has read since.
    func savePlaces(_ places: [SentPlace], writer: String) async throws {
        struct Answer: Decodable { let newer: [String] }
        let list = places.map { sent in
            let place = sent.place.forServer
            var object: [String: Any] = ["book": sent.book, "progress": place.progress, "ago": sent.ago]
            object["locator"] = place.locator
            object["page"] = place.page
            return object
        }
        _ = try await send(request("PUT", "club/accounts/me/places", body: ["writer": writer, "places": list]), as: Answer.self)
    }

    func deletePlaces() async throws {
        struct Answer: Decodable { let ok: Bool }
        _ = try await send(request("DELETE", "club/accounts/me/places"), as: Answer.self)
    }
}
