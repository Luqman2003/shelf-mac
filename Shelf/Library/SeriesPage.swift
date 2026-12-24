import SwiftUI

/// A series, drawn the way the design draws any book: its cover and
/// where it is from, what to do with it, its tags and blurb, then its
/// chapters, numbered.
///
/// Opened from the shelf it lists the chapters you have. Opened from a
/// catalog it lists every chapter the catalog has, the ones already on
/// your shelf showing how far you are, and Add to shelf takes the rest
/// in one go.
///
/// The shelf's chapters are read from the store by key rather than
/// handed in, so a chapter that arrives while this is open appears
/// without anything being passed back down.
struct SeriesPage: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ClubStore.self) private var clubs
    @Environment(ProfileBackup.self) private var backup: ProfileBackup?
    @Environment(Follows.self) private var follows
    @Environment(\.dismiss) private var dismiss

    /// Which series, as the shelf keys it: the folder the chapters sit
    /// in on the catalog, then the name. Selecting by name alone would
    /// pull in a second source's copy of the same title.
    let key: String
    let name: String
    /// The catalog feed the chapters are listed from, when opened from
    /// one. A catalog has no address for "the chapters of Black Clover":
    /// it has a feed of files, and the series is a column in them.
    private let catalog: CatalogSource?
    private let feedURL: URL?
    private var known: [OPDSEntry] = []

    init(key: String, name: String) {
        self.key = key
        self.name = name
        catalog = nil
        feedURL = nil
    }

    /// `known` is what the opener has already read of the series,
    /// shown while the feed answers. `whole` says it is every chapter
    /// the catalog has, as Discover's grid read it, so the page asks
    /// for nothing.
    init(key: String, name: String, source: CatalogSource, feed url: URL, known: [OPDSEntry] = [], whole: Bool = false) {
        self.key = key
        self.name = name
        catalog = source
        feedURL = url
        self.known = known
        _listed = State(initialValue: Self.ordered(known))
        _loaded = State(initialValue: whole && !known.isEmpty)
    }

    /// Newest first unless flipped. Following a series weekly, the
    /// chapter you want is almost always the one that just arrived.
    @AppStorage("series.oldestFirst") private var oldestFirst = false

    /// The catalog's chapters of this series, first to last.
    @State private var listed: [OPDSEntry] = []
    @State private var loading = false
    @State private var loaded = false
    @State private var loadError: String?
    @State private var adding: Adding = .idle
    @State private var check: ChapterCheck?
    @State private var reading: Work?
    @State private var chosen: OPDSEntry?
    @State private var addingTo = false
    @State private var suggesting = false
    @State private var confirmingRemoval = false

    enum Adding: Equatable {
        case idle
        case working(done: Int, total: Int)
        case failed(String)
    }

    /// One line of the chapter list: a chapter the catalog has, one on
    /// the shelf, or both.
    struct Row: Identifiable {
        let id: String
        let number: Double?
        let title: String
        let work: Work?
        let entry: OPDSEntry?
    }

    // MARK: What is known

    /// The chapters on the shelf, first to last.
    private var held: [Work] {
        store.works
            .filter { $0.seriesKey == key }
            .sorted { a, b in
                switch (a.seriesOrder, b.seriesOrder) {
                case let (x?, y?): x < y
                // Unnumbered chapters go last, in the order they came.
                case (nil, _?): false
                case (_?, nil): true
                default: a.addedAt < b.addedAt
                }
            }
    }

    /// Every chapter, first to last: the catalog's, each matched to its
    /// copy on the shelf, then any the shelf has that the catalog no
    /// longer lists.
    private var rows: [Row] {
        let shelf = held
        var byEntry: [String: Work] = [:]
        for work in shelf { if let id = work.entryID { byEntry[id] = byEntry[id] ?? work } }
        var matched = Set<UUID>()
        var out: [Row] = listed.map { entry in
            let work = byEntry[entry.id]
            if let work { matched.insert(work.id) }
            let number = entry.seriesIndex ?? work?.seriesOrder ?? SeriesNaming.order(fromTitle: entry.title)
            return Row(id: entry.id, number: number, title: entry.title, work: work, entry: entry)
        }
        for work in shelf where !matched.contains(work.id) {
            out.append(Row(id: work.id.uuidString, number: work.seriesOrder, title: work.title, work: work, entry: nil))
        }
        // Stable: unnumbered rows keep the order they arrived in.
        return out.enumerated().sorted { a, b in
            switch (a.element.number, b.element.number) {
            case let (x?, y?) where x != y: x < y
            case (nil, _?): false
            case (_?, nil): true
            default: a.offset < b.offset
            }
        }.map(\.element)
    }

    /// The catalog's chapters that are not on the shelf yet.
    private var missing: [OPDSEntry] {
        listed.filter { !store.contains($0) }
    }

    private var isAdding: Bool {
        if case .working = adding { return true }
        return false
    }

    /// Where Continue goes: the chapter you are in, else the first one
    /// you have not finished, counting from the start.
    private var next: Work? {
        let ordered = held
        return ordered.first { $0.progress > 0 && $0.progress < 1 }
            ?? ordered.first { $0.progress < 1 }
            ?? ordered.first
    }

    /// The first chapter stands for the series: its cover, its blurb.
    private var first: Work? { held.first }
    private var lead: OPDSEntry? { listed.first }

    private var author: String? { first?.author ?? lead?.author }
    private var blurb: String? { first?.summary ?? lead?.summary }
    private var tags: [String] { first?.tags ?? lead?.categories.map(\.name) ?? [] }
    private var isComic: Bool { first.map { $0.kind == .comic } ?? lead?.isComic ?? true }

    /// "OPDShelf · Manga": the catalog it comes from, and what it is.
    private var origin: String {
        var place = catalog?.name
        if place == nil, let work = first,
           let url = work.acquisitionURL ?? work.coverURL ?? work.streamTemplate.flatMap(URL.init(string:)) {
            place = store.source(matching: url)?.name
        }
        return (place ?? "This Mac") + " · " + (isComic ? "Manga" : "Books")
    }

    /// "4.5 · Friday Readers": a group's average for it, if any group
    /// has rated it.
    private var rating: String? {
        let refs = Set(held.compactMap(\.sourceRef))
        let folded = name.folded
        for membership in clubs.memberships {
            let book = clubs.books[membership.id]?.first { book in
                if refs.contains(book.sourceRef) { return true }
                return book.title.folded == folded
            }
            if let average = book?.averageRating {
                return "\(average.formatted(.number.precision(.fractionLength(0 ... 1)))) · \(membership.clubName)"
            }
        }
        return nil
    }

    /// "3/120 read · 120 chapters".
    private var statusLine: String {
        let total = max(listed.count, held.count)
        if total == 0 { return loading ? "Finding its chapters…" : "No chapters" }
        let finished = held.filter { $0.progress >= 1 }.count
        var parts: [String] = []
        if finished > 0 {
            parts.append("\(finished)/\(total) read")
        } else if held.contains(where: { $0.progress > 0 }) {
            parts.append("Reading")
        }
        parts.append(total == 1 ? "1 chapter" : "\(total.formatted()) chapters")
        return parts.joined(separator: " · ")
    }

    // MARK: Page

    var body: some View {
        TitlePage(heading: heading) {
            headerButtons
        } actions: { fillsColumn in
            actions(fillsColumn: fillsColumn)
        } details: {
            if !tags.isEmpty { tagRow }
            if let blurb, !blurb.isEmpty { Blurb(text: blurb) }
            chapterList
        }
        .task {
            await load()
            if catalog == nil { await follows.check(series: key) }
        }
        .menuCommand(.refresh, isEnabled: canCheck && check != .looking) { Task { await checkByHand() } }
        .navigationDestination(item: $chosen) { entry in
            if let catalog { BookPage(entry: entry, from: catalog) }
        }
        .shelfSheet(isPresented: $addingTo) {
            AddToCollectionSheet(
                item: "series-\(key)",
                title: name,
                eyebrow: "Add to",
                note: held.isEmpty ? "\(name) also goes in your library." : nil
            )
        }
        .shelfDialog(isPresented: $suggesting) {
            if let first { SuggestDialog(work: first) }
        }
        .confirmDialog(
            held.count == 1 ? "Remove 1 chapter of \(name)?" : "Remove \(held.count) chapters of \(name)?",
            message: "Downloaded files are deleted too. \(backup?.removedElsewhere(held) ?? "")You can add the series again later.",
            confirm: "Remove",
            isPresented: $confirmingRemoval
        ) {
            store.removeSeries(key: key)
            if catalog == nil { dismiss() }
        }
        .cover(item: $reading) { ReaderScreen(work: $0) }
    }

    @ViewBuilder
    private var headerButtons: some View {
        if let first, first.sourceRef != nil, !clubs.memberships.isEmpty {
            RoundButton(systemImage: "person.2", label: "Suggest to a group") { suggesting = true }
        }
        if !held.isEmpty {
            DropdownMenuButton(title: "More", actions: menu) {
                RoundGlyph(systemImage: "ellipsis")
            }
        }
    }

    private var menu: [DropdownAction] {
        let ids = held.map(\.id)
        var items: [DropdownAction] = []
        if canCheck {
            items.append(DropdownAction(label: "Check for new chapters", systemImage: "arrow.clockwise") { Task { await checkByHand() } })
        }
        if held.contains(where: { $0.progress < 1 }) {
            items.append(DropdownAction(label: "Mark all as read", systemImage: "checkmark") { store.setFinished(true, for: ids) })
        }
        if held.contains(where: { $0.progress > 0 }) {
            items.append(DropdownAction(label: "Mark all as unread", systemImage: "arrow.counterclockwise") { store.setFinished(false, for: ids) })
        }
        items.append(DropdownAction(label: "Remove from library", systemImage: "trash", destructive: true) { confirmingRemoval = true })
        return items
    }

    private var heading: TitleHeading {
        TitleHeading(
            title: name,
            eyebrow: "From \(origin)",
            author: author,
            kind: isComic ? "Manga" : "Series",
            artworkURL: first?.displayCoverURL ?? lead?.artworkURL,
            rating: rating,
            status: statusLine
        )
    }

    // MARK: What to do

    @ViewBuilder
    private func actions(fillsColumn: Bool) -> some View {
        if let next {
            Button(held.contains { $0.progress > 0 } ? "Continue" : "Start reading", systemImage: "play.fill") { reading = next }
                .buttonStyle(.shelf(.primary, fullWidth: fillsColumn))
                .returnShortcut()
                .disabled(!next.isReadable)
        } else {
            Button {
                Task { await addAll() }
            } label: {
                if case let .working(done, total) = adding {
                    HStack(spacing: 8) {
                        ProgressView().tint(Token.onAccent)
                        Text("Adding \(done) of \(total)…")
                    }
                } else {
                    Text("Add to library")
                }
            }
            .buttonStyle(.shelf(.primary, fullWidth: fillsColumn))
            .disabled(isAdding || missing.isEmpty)
        }
        Button("Add to", systemImage: "folder") {
            if held.isEmpty, !isAdding { Task { await addAll() } }
            addingTo = true
        }
        .buttonStyle(.shelf(.secondary, fullWidth: fillsColumn))
        .disabled(held.isEmpty && missing.isEmpty)
        note(isCentered: fillsColumn)
    }

    /// After the buttons: that it is in your library and in which
    /// collections, and a way to take the chapters the library lacks.
    @ViewBuilder
    private func note(isCentered: Bool) -> some View {
        if case let .failed(message) = adding {
            TitleNote(text: message, isProblem: true, isCentered: isCentered)
        } else if !held.isEmpty {
            TitleNote(text: shelfNote, isCentered: isCentered)
            if case let .working(done, total) = adding {
                LoadingLine(text: "Adding \(done) of \(total)…")
            } else if catalog != nil, !missing.isEmpty, !loading {
                HeaderPill(missing.count == 1 ? "Add the other chapter" : "Add the other \(missing.count.formatted()) chapters") {
                    Task { await addAll() }
                }
            }
        } else if listed.contains(where: \.isStreamable) {
            TitleNote(
                text: "Its chapters show up in your library. You’ll need a connection to read them.",
                isCentered: isCentered
            )
        }
    }

    /// "✓ On your shelf · in Manga".
    private var shelfNote: String {
        let names = store.collections.filter { $0.items.contains("series-\(key)") }.map(\.name)
        return "✓ In your library" + (names.isEmpty ? "" : " · in " + names.joined(separator: ", "))
    }

    // MARK: Tags and chapters

    private var tagRow: some View {
        FlowLayout(spacing: 8) {
            ForEach(tags, id: \.self) { Pill(title: $0) }
        }
    }

    private var chapterList: some View {
        let all = rows
        let ordered = oldestFirst ? all : all.reversed()
        let digits = all.map { label(for: $0, at: 0).count }.max() ?? 1
        let numberWidth = max(20, CGFloat(digits) * 8)
        return VStack(alignment: .leading, spacing: 6) {
            ChapterListHeader(count: all.count, oldestFirst: $oldestFirst)
            ChapterCheckNotice(check: $check) { Task { await checkByHand() } }

            if all.isEmpty, let loadError {
                Notice(text: loadError, actionTitle: "Try again") { Task { await load(again: true) } }
            } else if all.isEmpty, loading {
                LoadingLine(text: "Finding its chapters…")
            }

            LazyVStack(spacing: 0) {
                ForEach(Array(ordered.enumerated()), id: \.element.id) { offset, row in
                    let position = oldestFirst ? offset : all.count - 1 - offset
                    ChapterLine(
                        number: label(for: row, at: position),
                        numberWidth: numberWidth,
                        title: row.title,
                        state: state(of: row),
                        isRead: (row.work?.progress ?? 0) >= 1
                    ) {
                        if let work = row.work { reading = work } else { chosen = row.entry }
                    }
                }
            }

            if loading, !all.isEmpty {
                LoadingLine(text: "Finding more chapters…")
                    .padding(.top, 8)
            }
        }
    }

    /// The chapter's own number where it has one ("12.5"), else its
    /// place in the list.
    private func label(for row: Row, at position: Int) -> String {
        if let number = row.number {
            return number.formatted(.number.precision(.fractionLength(0 ... 1)).grouping(.never))
        }
        return "\(position + 1)"
    }

    /// How far you are in a chapter on the shelf. From a catalog, a
    /// chapter you have but not started says so too.
    private func state(of row: Row) -> String? {
        guard let work = row.work else { return nil }
        if work.progress >= 1 { return "Read" }
        if work.progress > 0 { return "\(Int(work.progress * 100))%" }
        return catalog == nil ? nil : "In library"
    }

    // MARK: Loading and adding

    /// Whether there is a server to ask: not for files from this Mac.
    private var canCheck: Bool { catalog != nil || held.contains(where: \.isStreamed) }

    /// From a catalog this reads its list again; from the shelf it asks
    /// the server the chapters come from.
    private func checkByHand() async {
        guard check != .looking, !loading else { return }
        check = .looking
        guard catalog != nil else {
            check = await follows.check(series: key)
            return
        }
        let before = listed.count
        await load(again: true)
        check = loadError.map(ChapterCheck.failed) ?? .found(max(0, listed.count - before))
    }

    /// Every chapter of the series the catalog has, across every page
    /// of its feed.
    ///
    /// A catalog serves fifty rows at a time and the series is a
    /// predicate over them, so showing page one's matches is how a
    /// four-hundred-chapter series comes out as eleven. Pages are walked
    /// one at a time, because each `next` is in the page before it; a
    /// page already seen, or one that brings nothing new, ends it, which
    /// is the only stop a catalog that repeats its last page gives.
    private func load(again: Bool = false) async {
        guard let catalog, let feedURL, !loading, !loaded || again else { return }
        loading = true
        loadError = nil
        defer { loading = false }

        let client = OPDSClient(source: catalog)
        // Read again, the list keeps its rows while the pages come in.
        let known = again ? listed : known
        var found: [OPDSEntry] = []
        var ids = Set<String>()
        var seen = Set<URL>()
        var target: URL? = feedURL
        var page = 1

        for _ in 0 ..< 200 {
            guard let url = target, !seen.contains(url), !Task.isCancelled else { break }
            seen.insert(url)
            do {
                let feed = try await client.feed(at: url)
                let fresh = Set(feed.entries.map(\.id)).subtracting(ids)
                if fresh.isEmpty, page > 1 { break }
                ids.formUnion(fresh)
                found += feed.readable.filter { fresh.contains($0.id) && $0.seriesKey == key }
                let foundIDs = Set(found.map(\.id))
                listed = Self.ordered(found + known.filter { !foundIDs.contains($0.id) })
                target = feed.nextPageURL ?? Self.explorePage(after: page, of: feedURL)
                page += 1
            } catch {
                if again || known.isEmpty, found.isEmpty { loadError = ChapterCheck.problem(with: catalog, error) }
                break
            }
        }
        if loadError == nil, !Task.isCancelled { loaded = true }
    }

    private static func ordered(_ entries: [OPDSEntry]) -> [OPDSEntry] {
        entries.sorted { ($0.seriesIndex ?? .infinity) < ($1.seriesIndex ?? .infinity) }
    }

    /// A Suwayomi browse feed takes a `pageNumber` and advertises no
    /// `next`, so the only way to learn whether there is more is to
    /// ask for the next page and see.
    private static func explorePage(after page: Int, of url: URL) -> URL? {
        guard url.pathComponents.contains("explore"),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        var items = (parts.queryItems ?? []).filter { $0.name != "pageNumber" }
        items.append(URLQueryItem(name: "pageNumber", value: String(page + 1)))
        parts.queryItems = items
        return parts.url
    }

    /// Puts every chapter the shelf lacks on it.
    ///
    /// A few at a time rather than all at once: a long series is
    /// hundreds of requests, and firing them together is how a server
    /// starts refusing them.
    private func addAll() async {
        guard let catalog, !isAdding else { return }
        let entries = missing
        guard !entries.isEmpty else { return }
        adding = .working(done: 0, total: entries.count)

        let client = OPDSClient(source: catalog)
        var added = 0
        var done = 0
        await withTaskGroup(of: Work?.self) { group in
            var nextIndex = 0
            func submit() {
                guard nextIndex < entries.count else { return }
                let entry = entries[nextIndex]
                nextIndex += 1
                group.addTask { await Self.work(from: entry, client: client) }
            }
            for _ in 0 ..< min(6, entries.count) { submit() }

            while let result = await group.next() {
                done += 1
                adding = .working(done: done, total: entries.count)
                if let work = result, !store.works.contains(where: { $0.entryID == work.entryID }) {
                    store.add(work)
                    added += 1
                }
                submit()
            }
        }
        adding = added == 0 ? .failed("Couldn’t add the chapters. Check that the server is on and try again.") : .idle
        // Streamed chapters bring no file to read a stamp from, and a
        // group can't tell this is its series until they have one.
        if added > 0 {
            AccessibilityNotification.Announcement("Added to your library").post()
            // The server may still be writing it.
            if entries.contains(where: \.isStreamable) { follows.watch(series: name, from: catalog) }
            await store.backfillSourceRefs()
        }
    }

    /// One shelf entry from one chapter of the catalog: pages that
    /// stream are on the shelf at once; a file is downloaded first, as
    /// a single book is, or it would sit on the shelf unopenable.
    private static func work(from entry: OPDSEntry, client: OPDSClient) async -> Work? {
        var resolved = entry
        // A row that is only a link has to be opened to find out what
        // it offers.
        if !entry.isStreamable, !entry.isPublication,
           let link = entry.subsectionLink, link.isEntryDocument,
           let fetched = try? await client.feed(at: link.href).entries.first {
            resolved = fetched
        }

        var work = resolved.makeWork()
        if let stream = resolved.streamLink, let count = stream.pageCount {
            work.kind = .comic
            work.streamTemplate = stream.href.absoluteString
            work.streamPageCount = count
            return work
        }
        guard resolved.isPublication, let filename = try? await client.download(resolved) else { return nil }
        work.downloadedFilename = filename
        work.sourceRef = await SourceRef.of(work, at: Paths.books.appendingPathComponent(filename))
        return work
    }
}
