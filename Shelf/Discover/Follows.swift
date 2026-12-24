import Foundation
import Observation

/// Everything Add sets going, held by the app rather than by Discover.
///
/// It used to live in the Discover screen, and that was the bug. The
/// screen is torn down the moment you switch tabs, while a follow runs
/// for minutes on a novel and for hours on a long manga — so the obvious
/// thing to do after tapping Add, going to look for it in the Library,
/// abandoned the very work that would have put it there.
///
/// The other half of the same bug: a manga follow is not finished until
/// the server has every chapter, and the shelf waited for that. Blue Lock
/// is three hundred chapters in batches of three. Chapters now go on the
/// shelf as the server writes them, and whatever lands after the app
/// stopped watching is picked up by `refreshShelf()`.
@MainActor
@Observable
final class Follows {
    #if !APP_STORE
    /// Add is one action. Underneath it is still two steps — the server
    /// fetches, then this Mac shelves or downloads — but that is an
    /// implementation detail. The stages show as progress, never as
    /// something else to tap.
    enum State {
        case building
        case downloading
        /// On the shelf. `partial` when more is still on its way.
        case inLibrary(partial: Bool)
        /// On the server and nowhere on the shelf: the catalog never
        /// listed anything under that name.
        case onServer(partial: Bool)
        case failed(String)
    }

    private(set) var states: [String: State] = [:]

    subscript(ref: String) -> State? { states[ref] }
    #endif

    @ObservationIgnored private let store: LibraryStore
    @ObservationIgnored private var lastRefresh = Date.distantPast
    @ObservationIgnored private var checking: Task<ChapterCheck, Never>?

    /// Series the server is still writing, by folded title, and when each
    /// last grew. Watched every few seconds until they stop growing.
    @ObservationIgnored private var growing: [String: Growing] = [:]
    @ObservationIgnored private var watcher: Task<Void, Never>?

    private struct Growing {
        let title: String
        let source: CatalogSource
        var lastGrew: Date
    }

    /// Reads a page of a catalog, or its first page. The tests answer it
    /// themselves.
    @ObservationIgnored private let feed: (CatalogSource, URL?) async throws -> OPDSFeed
    @ObservationIgnored private let pace: Duration

    init(
        store: LibraryStore,
        pace: Duration = .seconds(15),
        feed: @escaping (CatalogSource, URL?) async throws -> OPDSFeed = { try await OPDSClient(source: $0).feed(at: $1) }
    ) {
        self.store = store
        self.pace = pace
        self.feed = feed
    }

    #if !APP_STORE
    // MARK: Following

    /// Have the server fetch it, and put it on the shelf.
    ///
    /// A novel is one file and comes down to this Mac as part of the
    /// same tap. A manga is a whole series; pulling four hundred chapters
    /// onto this Mac is not what Add asked for, and chapters stream, so
    /// a row costs metadata and nothing else.
    func follow(ref: String, name: String, isManga: Bool, client: DiscoverClient, source: CatalogSource) {
        states[ref] = .building

        Task {
            do {
                let id = try await client.startFollow(ref: ref)

                if isManga {
                    let partial = try await watchManga(job: id, ref: ref, name: name, client: client, source: source)
                    states[ref] = shelfHolds(series: name)
                        ? .inLibrary(partial: partial)
                        : .onServer(partial: partial)
                } else {
                    let partial = try await waitFor(job: id, client: client).partial
                    states[ref] = .downloading
                    try await pullFromCatalog(named: name, source: source)
                    states[ref] = .inLibrary(partial: partial)
                }
            } catch is CancellationError {
                return
            } catch {
                states[ref] = .failed(error.localizedDescription)
            }
        }
    }

    /// Fetches one exact edition, named by its ref.
    ///
    /// There is nothing to search for and nothing to choose: the ref
    /// names a source and a novel. The title only turns up afterwards,
    /// from the file the server wrote, which is what the catalog has to
    /// be asked for.
    func follow(ref: String, client: DiscoverClient, source: CatalogSource) {
        states[ref] = .building

        Task {
            do {
                let id = try await client.startFollow(ref: ref)
                let job = try await waitFor(job: id, client: client)
                let title = job.files.last
                    .map { ($0 as NSString).lastPathComponent }
                    .map { $0.replacingOccurrences(of: ".epub", with: "") }

                guard let title, !title.isEmpty else {
                    // Already followed and nothing new written, so the
                    // server named no file. The book is on the server;
                    // the catalog is where to get it.
                    throw DiscoverError.server("Your server already has this one. Find it in Discover, or click Get it in its group.")
                }

                states[ref] = .downloading
                try await pullFromCatalog(named: title, source: source)
                states[ref] = .inLibrary(partial: job.partial)
            } catch is CancellationError {
                return
            } catch {
                states[ref] = .failed(error.localizedDescription)
            }
        }
    }

    /// Polls a follow until the server is done with it.
    private func waitFor(job id: String, client: DiscoverClient) async throws -> DiscoverClient.FollowJob {
        while true {
            let snapshot = try await client.followJob(id)
            if snapshot.isRunning {
                // Scraping a whole novel takes minutes, so poll lazily;
                // the row already shows progress.
                try await Task.sleep(for: .seconds(2))
                continue
            }
            guard snapshot.state == "done" else {
                throw DiscoverError.server(snapshot.error ?? "The server couldn’t get it. Try again later.")
            }
            return snapshot
        }
    }

    /// Shelves a manga's chapters while the server is still writing
    /// them. Returns whether the server finished short.
    ///
    /// The server writes oldest first, so chapter one exists within
    /// seconds of the tap even on a long series. Waiting for the job to
    /// end before shelving anything is what made Add look like it had
    /// done nothing.
    private func watchManga(
        job id: String, ref: String, name: String,
        client: DiscoverClient, source: CatalogSource
    ) async throws -> Bool {
        var lastPass = Date.distantPast

        while true {
            let snapshot = try await client.followJob(id)
            if !snapshot.isRunning {
                guard snapshot.state == "done" else {
                    throw DiscoverError.server(snapshot.error ?? "The server couldn’t get it. Try again later.")
                }
                break
            }
            // Every few seconds, not every poll: a pass reads the whole
            // series out of the catalog, which on a long one is several
            // pages.
            if Date().timeIntervalSince(lastPass) > 12 {
                lastPass = Date()
                if (try? await shelfPass(series: name, source: source, ref: ref)) != nil, shelfHolds(series: name) {
                    states[ref] = .inLibrary(partial: true)
                }
            }
            try await Task.sleep(for: .seconds(3))
        }

        // Done on the server. The catalog indexes on a watcher, so the
        // last chapters written are reliably not listed yet: wait for at
        // least one, then look again a little later for the stragglers.
        try await shelveSeries(named: name, from: source, ref: ref)
        try await Task.sleep(for: .seconds(20))
        _ = try? await shelfPass(series: name, source: source, ref: ref)

        // `partial` from the job means chapters failed and wait for the
        // next sync, which `refreshShelf()` will bring in.
        return (try? await client.followJob(id).partial) ?? false
    }
    #endif

    // MARK: Shelving

    /// Puts every chapter the catalog lists for this series onto the
    /// shelf, waiting for the catalog to list the first. Returns how many
    /// were added.
    ///
    /// Nothing is downloaded. A chapter row carries the page-stream
    /// template, so it opens straight away off the server and the whole
    /// series costs a few kilobytes of metadata.
    ///
    /// `ref` is the series' edition, when the caller knows it: what
    /// labels a streamed chapter for a reading group, since there is no
    /// file on this Mac to read the stamp from. Chapters shelved later
    /// take it from the ones already here (`LibraryStore.add`).
    @discardableResult
    func shelveSeries(named title: String, from source: CatalogSource, ref: String? = nil) async throws -> Int {
        for attempt in 0 ..< 22 {
            let pass = try await shelfPass(series: title, source: source, ref: ref)
            if pass.listed > 0 {
                // It may well still be downloading — a series the server
                // "already has" can be one it started on a minute ago.
                watch(series: title, from: source)
                return pass.added
            }
            try await Task.sleep(for: .seconds(min(2 + attempt, 10)))
        }
        throw DiscoverError.notIndexed(title)
    }

    /// One read of the catalog: shelves whatever it lists for the series
    /// that is not on the shelf yet. No waiting.
    @discardableResult
    private func shelfPass(series title: String, source: CatalogSource, ref: String? = nil, whileHeld: Bool = false) async throws -> (listed: Int, added: Int) {
        guard let searchURL = try await feed(source, nil).searchURL(for: title) else {
            throw DiscoverError.noSearch
        }

        var entries: [OPDSEntry] = []
        var seen: Set<URL> = []
        var next: URL? = searchURL
        // Every page: a long series runs past the first fifty, and
        // stopping there would shelve the oldest fifty chapters and
        // silently call the series done.
        while let page = next, !seen.contains(page) {
            seen.insert(page)
            let found = try await feed(source, page)
            entries += found.readable
            next = found.nextPageURL
        }

        // Removed while the catalog answered: this would put it back.
        if whileHeld, !shelfHolds(series: title) { return (0, 0) }
        let mine = Self.entries(of: title, in: entries)
        var added = 0
        for entry in mine where !store.contains(entry) {
            guard var work = streamedWork(from: entry) else { continue }
            if work.sourceRef == nil { work.sourceRef = ref }
            store.add(work)
            added += 1
        }
        return (mine.count, added)
    }

    /// The catalog was asked for a title, so it answers with anything
    /// matching it — "Blue Lock" also finds "Blue Lock: Episode Nagi".
    /// Keep what it files under exactly this series. Only an entry that
    /// names no series at all is matched loosely, on its title.
    static func entries(of title: String, in entries: [OPDSEntry]) -> [OPDSEntry] {
        let wanted = title.folded
        return entries.filter { entry in
            if let series = entry.seriesName { return series.folded == wanted }
            let name = entry.title.folded
            return name.contains(wanted) || wanted.contains(name)
        }
    }

    private func shelfHolds(series title: String) -> Bool {
        let wanted = title.folded
        return store.works.contains { $0.seriesTitle?.folded == wanted }
    }

    /// A shelf row for a chapter that is read off the server.
    private func streamedWork(from entry: OPDSEntry) -> Work? {
        var work = entry.makeWork()
        work.kind = .comic
        if let stream = entry.streamLink, let count = stream.pageCount {
            work.streamTemplate = stream.href.absoluteString
            work.streamPageCount = count
        }
        // No stream and no file is a row with nothing behind it.
        return work.streamTemplate != nil || entry.isPublication ? work : nil
    }

    #if !APP_STORE
    /// Download the book the server has just built.
    ///
    /// Deliberately the same path Browse uses — catalog search, then
    /// `OPDSClient.download` — rather than a second way for a book to
    /// enter the library.
    private func pullFromCatalog(named title: String, source: CatalogSource) async throws {
        let opds = OPDSClient(source: source)

        guard let searchURL = try await opds.feed().searchURL(for: title) else {
            throw DiscoverError.noSearch
        }

        let wanted = title.lowercased()

        // OPDShelf indexes its folder on a watcher, not on write, so a
        // freshly built EPUB is reliably absent for a while. Measured at
        // well over the 24 seconds an earlier version allowed, which is
        // what turned a working add into "the catalog has not listed it".
        // There is no rescan endpoint to poke, so this waits properly:
        // about three minutes, backing off so a slow index costs a few
        // requests rather than a hundred.
        for attempt in 0 ..< 22 {
            let hits = try await opds.feed(at: searchURL).publications
            if let entry = hits.first(where: { $0.title.lowercased() == wanted }) ?? hits.first {
                if store.contains(entry) { return }
                let filename = try await opds.download(entry)
                var work = entry.makeWork()
                work.downloadedFilename = filename
                // Read on arrival, not on first open: a club asks what
                // is on the shelf, and a book that has never been
                // opened is still on it.
                work.sourceRef = await SourceRef.of(work, at: Paths.books.appendingPathComponent(filename))
                store.add(work)
                return
            }
            try await Task.sleep(for: .seconds(min(2 + attempt, 10)))
        }
        throw DiscoverError.notIndexed(title)
    }
    #endif

    // MARK: Keeping the shelf current

    /// Brings every streamed series on the shelf up to date with its
    /// catalog.
    ///
    /// A follow keeps writing chapters long after anyone is watching, and
    /// the nightly sync adds new ones with nobody watching at all. Without
    /// this, a series stayed at however many chapters existed the moment
    /// it was shelved — 36 of Haikyuu's 105, with no way to get the rest
    /// except re-adding it by hand.
    ///
    /// Run at launch and on coming back to the foreground, at most every
    /// few minutes. One catalog search per series.
    func refreshShelf() async {
        guard Date().timeIntervalSince(lastRefresh) > 300 else { return }
        await checkShelf()
    }

    /// The same, asked for by hand: at once, and it says what came of it.
    @discardableResult
    func checkShelf() async -> ChapterCheck {
        if let checking { return await checking.value }
        lastRefresh = Date()
        let check = Task { await self.check(store.works) }
        checking = check
        defer { checking = nil }
        return await check.value
    }

    /// New chapters of one series on the shelf.
    @discardableResult
    func check(series key: String) async -> ChapterCheck {
        await check(store.works.filter { $0.seriesKey == key })
    }

    private func check(_ works: [Work]) async -> ChapterCheck {
        var series: [CatalogSource: Set<String>] = [:]
        for work in works where work.isStreamed {
            guard let title = work.seriesTitle, let source = source(serving: work.streamTemplate ?? "") else { continue }
            series[source, default: []].insert(title)
        }

        var added = 0
        var problem: String?
        for (source, titles) in series {
            for title in titles.sorted() {
                do {
                    let pass = try await shelfPass(series: title, source: source, whileHeld: true)
                    added += pass.added
                    // Grew while nobody was looking: a follow or the
                    // nightly sync is probably still writing it.
                    if pass.added > 0 { watch(series: title, from: source) }
                } catch {
                    problem = ChapterCheck.problem(with: source, error)
                    // A server that is off is off for all of its series,
                    // and each would wait half a minute to find out.
                    if error is URLError { break }
                }
            }
        }
        return problem.map(ChapterCheck.failed) ?? .found(added)
    }

    // MARK: Watching a series grow

    /// Keeps shelving a series' new chapters every few seconds for as
    /// long as the server keeps writing them.
    ///
    /// Without this, Add shelved whatever existed at that moment and the
    /// rest only appeared on the next launch: a series the catalog
    /// already held was treated as finished, when "already held" often
    /// means "three hundred chapters, forty of them written so far".
    ///
    /// There is no "still syncing" signal to ask the server for, so it
    /// is inferred: a series that has not grown for five minutes is
    /// taken to be done. That is longer than a slow batch of three
    /// chapters takes, and short enough not to poll all evening.
    func watch(series title: String, from source: CatalogSource) {
        let key = title.folded
        if growing[key] == nil {
            growing[key] = Growing(title: title, source: source, lastGrew: Date())
        }
        guard watcher == nil else { return }

        watcher = Task { [weak self] in
            while let self, !self.growing.isEmpty, !Task.isCancelled {
                try? await Task.sleep(for: self.pace)
                for (key, series) in self.growing {
                    // Removed since: looking again would put it back.
                    guard self.shelfHolds(series: series.title) else {
                        self.growing[key] = nil
                        continue
                    }
                    let pass = try? await self.shelfPass(series: series.title, source: series.source, whileHeld: true)
                    if let pass, pass.added > 0 {
                        self.growing[key]?.lastGrew = Date()
                    } else if Date().timeIntervalSince(series.lastGrew) > 300 { // 5 minutes
                        self.growing[key] = nil
                    }
                }
            }
            self?.watcher = nil
        }
    }

    /// The catalog a streamed chapter is read from, by origin.
    private func source(serving template: String) -> CatalogSource? {
        guard let url = URL(string: template) else { return nil }
        return store.sources.first {
            $0.rootURL.host == url.host && $0.rootURL.port == url.port && $0.rootURL.scheme == url.scheme
        }
    }
}

/// Looking for new chapters by hand, and what came of it.
enum ChapterCheck: Equatable {
    case looking
    case found(Int)
    case failed(String)

    var text: String {
        switch self {
        case .looking: "Checking for new chapters…"
        case .found(0): "No new chapters."
        case .found(1): "1 new chapter."
        case let .found(count): "\(count.formatted()) new chapters."
        case let .failed(problem): problem
        }
    }

    static func problem(with source: CatalogSource, _ error: Error) -> String {
        let reason = error is URLError ? "Make sure it’s on, then try again." : error.localizedDescription
        return "Couldn’t check \(source.name). \(reason)"
    }
}

extension String {
    /// For deciding two names are the same series: a catalog's "Blue
    /// Lock" and a source's "BLUE LOCK " are.
    var folded: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

#if APP_STORE
enum DiscoverError: Error, LocalizedError {
    case noSearch
    case notIndexed(String)

    var errorDescription: String? {
        switch self {
        case .noSearch:
            "This server can’t be searched, so its series can’t be added here. Browse it under Servers instead."
        case let .notIndexed(title):
            "Couldn’t find “\(title)” on the server. Try again in a minute."
        }
    }
}
#else
enum DiscoverError: Error, LocalizedError {
    case unavailable
    case noSearch
    case notIndexed(String)
    case server(String)

    var errorDescription: String? {
        switch self {
        case .unavailable:
            "This server can’t find new books. You can still read the ones it has."
        case .noSearch:
            "This server can’t be searched, so Shelf can’t find the book once it’s ready."
        case let .notIndexed(title):
            "“\(title)” is on the server but not listed yet. Look in Discover in a minute."
        case let .server(message):
            message
        }
    }
}
#endif
