import SwiftUI

/// What Discover lists: everything, books only, or manga only. Kept in
/// the defaults so a search asks the same fetchers the grid shows.
enum DiscoverType: String, CaseIterable {
    case all, books, manga

    var label: String {
        switch self {
        case .all: "All"
        case .books: "Books"
        case .manga: "Manga"
        }
    }
}

/// How Discover's grid is ordered: by title or by author, as the
/// design's menu offers. A sort saved by an earlier version (Recent,
/// Rating) reads back as Title.
enum DiscoverSort: String, CaseIterable {
    case title, author

    var label: String {
        switch self {
        case .title: "Title"
        case .author: "Author"
        }
    }

    func direction(reversed: Bool) -> String {
        reversed ? "Z–A ↑" : "A–Z ↓"
    }
}

/// What is already on the shelf, gathered once so a grid of covers can
/// ask about each without walking the library every time.
struct ShelfHoldings {
    private let entries: Set<String>
    private let links: Set<URL>
    private let seriesKeys: Set<String>
    private let seriesNames: Set<String>

    init(_ store: LibraryStore) {
        entries = Set(store.works.compactMap(\.entryID).filter { !$0.isEmpty })
        links = Set(store.works.compactMap(\.acquisitionURL))
        seriesKeys = Set(store.works.compactMap(\.seriesKey))
        seriesNames = Set(store.works.compactMap { $0.seriesTitle?.lowercased() })
    }

    /// A book by its entry id, or its link for one added before ids
    /// were kept; a series by its key, or by name for a shelf row
    /// added before the catalog stated a scope for it.
    func holds(_ finding: CatalogFinding) -> Bool {
        if let series = finding.series {
            if let key = finding.lead.seriesKey, seriesKeys.contains(key) { return true }
            return seriesNames.contains(series.lowercased())
        }
        if !finding.lead.id.isEmpty, entries.contains(finding.lead.id) { return true }
        return finding.lead.acquisitionLink.map { links.contains($0.href) } ?? false
    }
}

/// Discover with a server to look in: a chip per source, the search field
/// with its sort-and-filter menu, then every title the chosen source has.
/// While a search is on, its results take the grid's place.
///
/// A catalog's root is usually a menu ("Recently added", "Authors",
/// "All books by title"), not a list of books, so the grid reads the
/// entry that lists all of them, or failing that the newest. Files are
/// grouped into titles the same way Browse does, so a manga shows once
/// and not as two hundred chapters.
///
/// A manga catalog is one file per chapter, fifty to a page, so a few
/// titles can be thirty pages. The first page's `last` link says how
/// many there are, so the rest are read several at a time rather than
/// each waiting for the one before it to say where the next is. The
/// grid still draws once, with every title in place.
///
/// What was read is kept on disk (`DiscoverCache`), so the next launch
/// draws the grid straight away and reads the pages again only if the
/// catalog has changed. ⌘R reads them whatever it says.
struct DiscoverBrowse<HeaderButtons: View, Cards: View, Results: View>: View {
    @Environment(LibraryStore.self) private var store

    let searching: Bool
    /// Whether the server behind a source can go and fetch new titles,
    /// which is what the menu's Reach rows are about. Never in the App
    /// Store app.
    let canFetch: Bool
    @Binding var everywhere: Bool
    /// Discover's search, which holds each catalog's root: the grid
    /// starts from the same one rather than asking for it again.
    let catalogs: CatalogSearch
    @Binding var query: String
    let search: () -> Void
    let clearSearch: () -> Void
    @ViewBuilder let headerButtons: HeaderButtons
    /// What is asked of you before the books: requests to join a server.
    @ViewBuilder let cards: Cards
    @ViewBuilder let results: Results

    /// A source, or one half of a source that has books and manga.
    struct Chip: Hashable {
        let source: CatalogSource.ID
        var manga: Bool?
    }

    /// Nil is All sources.
    @State private var picked: Chip?
    @State private var pages: [CatalogSource.ID: Page] = [:]
    @State private var failed: Set<CatalogSource.ID> = []
    /// Sources that answered 401 or 403. Kept apart from `failed`
    /// because a saved grid hides a failure, which is right for a
    /// server that is off for the night and wrong for a password that
    /// changed: that one never comes back on its own.
    @State private var rejected: [CatalogSource.ID: OPDSClient.ClientError] = [:]
    /// Why a source could not be moved to the address its feed gives.
    @State private var moveProblem: [CatalogSource.ID: String] = [:]
    /// Sources whose whole catalog, and the covers the grid opens on,
    /// have loaded. Until then the grid shows a loading line, so titles
    /// do not pop in one page, and one cover, at a time.
    @State private var ready: Set<CatalogSource.ID> = []
    @State private var fetchingMore: Set<CatalogSource.ID> = []
    #if !APP_STORE
    /// Sources with a manga fetcher and no extension installed yet.
    @State private var needsExtensions: [CatalogSource] = []
    #endif
    @State private var tags: Set<String> = []
    /// Sources that did not answer while the grid still shows what they
    /// had before.
    @State private var outdated: Set<CatalogSource.ID> = []
    @State private var isRefreshing = false
    @State private var searchChrome = SearchChrome()
    @FocusState private var isFieldFocused: Bool

    @AppStorage("discover.type") private var type: DiscoverType = .all
    @AppStorage("discover.sort") private var sort: DiscoverSort = .title
    @AppStorage("discover.sortReversed") private var reversed = false
    @AppStorage("discover.guideClosed") private var guideClosed = false
    #if !APP_STORE
    /// The sources whose "needs extensions" card was closed, by id.
    @AppStorage("discover.hiddenNotices") private var hiddenNotices = ""
    #endif

    struct Page {
        let url: URL
        private(set) var entries: [OPDSEntry] = []
        let label: String
        var next: URL?
        /// The first page's `last` link, which with `next` gives every
        /// page's address when the catalog numbers its pages.
        var last: URL?
        /// The catalog's root, for its search: a series opened from the
        /// grid lists its chapters from a search for its name.
        var root: OPDSFeed?
        /// The chapters read, by series, so a tile can hand its series'
        /// chapters to the series page without sifting every entry.
        private(set) var chapters: [String: [OPDSEntry]] = [:]
        /// Every page was read, so `chapters` is all a series has and
        /// its page needn't ask the catalog again.
        var complete = false

        init(url: URL, entries: [OPDSEntry], label: String, next: URL? = nil, last: URL? = nil, root: OPDSFeed? = nil) {
            self.url = url
            self.label = label
            self.next = next
            self.last = last
            self.root = root
            complete = next == nil
            append(entries)
        }

        /// Every entry already read, so a page read twice adds nothing.
        private var seen: Set<String> = []

        mutating func append(_ fresh: [OPDSEntry]) {
            for entry in fresh where seen.insert(entry.id).inserted {
                entries.append(entry)
                if let key = entry.seriesKey { chapters[key, default: []].append(entry) }
            }
        }
    }

    private static var top: String { "top" }

    /// How many pages are asked for at once: enough to hide a slow
    /// round trip, few enough not to crowd out the covers.
    private static var parallelPages: Int { 8 }

    // MARK: What the grid shows

    private func grouped(_ source: CatalogSource) -> [CatalogFinding] {
        CatalogFinding.group(pages[source.id]?.entries ?? [], from: source)
    }

    private var shownSources: [CatalogSource] {
        store.sources.filter { picked == nil || picked?.source == $0.id }
    }

    /// The chosen source (or half of one) and type, before tags.
    private var scoped: [CatalogFinding] {
        shownSources.flatMap(grouped).filter { finding in
            if let manga = picked?.manga, finding.lead.isComic != manga { return false }
            switch type {
            case .all: return true
            case .books: return !finding.lead.isComic
            case .manga: return finding.lead.isComic
            }
        }
    }

    private var findings: [CatalogFinding] {
        let filtered = tags.isEmpty ? scoped : scoped.filter { finding in
            let names = Set(finding.lead.categories.map(\.name))
            return tags.allSatisfy(names.contains)
        }
        let sorted: [CatalogFinding]
        switch sort {
        case .title:
            sorted = filtered.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .author:
            sorted = filtered.sorted { ($0.lead.author ?? "~").localizedStandardCompare($1.lead.author ?? "~") == .orderedAscending }
        }
        // Once each, whatever happened upstream: a lazy grid leaves an
        // empty cell for every tile whose id it has already drawn.
        var drawn: Set<String> = []
        return (reversed ? sorted.reversed() : sorted).filter { drawn.insert($0.id).inserted }
    }

    /// Every tag among what the chosen source and type hold, with how
    /// many titles carry it, most used first.
    private var tagCounts: [DiscoverFilterButton.Tag] {
        var counts: [String: (group: String?, count: Int)] = [:]
        for finding in scoped {
            for category in finding.lead.categories {
                counts[category.name, default: (category.group, 0)].count += 1
            }
        }
        return counts
            .map { DiscoverFilterButton.Tag(name: $0.key, group: $0.value.group, count: $0.value.count) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var loading: Bool {
        shownSources.contains { !ready.contains($0.id) && !failed.contains($0.id) }
    }

    private var heading: String {
        if let picked, picked.manga == nil, let page = pages[picked.source] { return page.label }
        return type == .manga ? "All manga" : "All books"
    }

    #if !APP_STORE
    private var notice: CatalogSource? {
        let hidden = Set(hiddenNotices.split(separator: ",").map(String.init))
        return needsExtensions.first { !hidden.contains($0.id.uuidString) }
    }
    #endif

    /// The menu is worth a type section only when there is a choice.
    private var mixed: Bool {
        #if !APP_STORE
        if !needsExtensions.isEmpty { return true }
        #endif
        return Set(store.sources.flatMap(grouped).map(\.lead.isComic)).count > 1
    }

    var body: some View {
        ScrollViewReader { page in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ScreenHeader(title: "Discover") { headerButtons }
                    column { cards }
                    searchRow
                    if searching {
                        column { results }
                    } else {
                        column { notices }
                        if !tags.isEmpty { AppliedTags(tags: $tags) }
                        grid
                    }
                }
                .pageColumn()
                .id(Self.top)
            }
            .overlay(alignment: .top) {
                FloatingSearch(chrome: searchChrome) {
                    withAnimation(.snappy) { page.scrollTo(Self.top, anchor: .top) }
                    isFieldFocused = true
                } filter: {
                    filterButton(style: .glass)
                }
            }
        }
        .shelfScreen()
        .dropdownHost()
        .task(id: store.sources.map(\.id)) {
            await withTaskGroup(of: Void.self) { group in
                for source in store.sources where !ready.contains(source.id) {
                    group.addTask { await load(source) }
                }
                #if !APP_STORE
                group.addTask { await findExtensionless() }
                #endif
            }
        }
        .menuCommand(.refresh, isEnabled: !isRefreshing) { Task { await refresh() } }
        .onAppear {
            // Back from Edit source, most likely with a new password:
            // try again rather than wait to be asked.
            let retry = store.sources.filter { rejected[$0.id] != nil }
            if !retry.isEmpty {
                Task { for source in retry { await load(source, fresh: true) } }
            }
        }
        // A tag that is not among what is shown any more filters
        // nothing out but still reads as a filter: drop it.
        .onChange(of: picked) { _, _ in tags = tags.filter { tag in tagCounts.contains { $0.name == tag } } }
        .onChange(of: type) { _, _ in tags = tags.filter { tag in tagCounts.contains { $0.name == tag } } }
    }

    // MARK: Search

    /// Chips and search in one row, or in two where the chips would leave
    /// no room to type.
    private var searchRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                if !searching { chips }
                Spacer(minLength: 16)
                searchField
                    .frame(minWidth: 180, idealWidth: 180, maxWidth: 320)
                    .layoutPriority(1)
                filterButton()
            }
            VStack(alignment: .leading, spacing: 16) {
                if !searching {
                    ScrollView(.horizontal, showsIndicators: false) { chips }
                        .scrollClipDisabled()
                }
                HStack(spacing: 8) {
                    searchField
                    filterButton()
                }
            }
        }
        .hidesIntoFloatingSearch(searchChrome)
    }

    private var searchField: some View {
        SearchField(
            prompt: "Search titles and authors",
            text: $query,
            focus: $isFieldFocused,
            filtersAreOn: !tags.isEmpty,
            clear: {
                clearSearch()
                withAnimation(.snappy) { tags = [] }
            },
            // Deliberately not search-as-you-type: each search spawns one
            // process per source on the server.
            submit: search
        )
    }

    private func filterButton(style: RoundButton.Style = .wash) -> some View {
        DiscoverFilterButton(
            showsType: mixed || type != .all,
            type: $type,
            sort: $sort,
            reversed: $reversed,
            tags: $tags,
            available: tagCounts,
            canFetch: canFetch,
            everywhere: $everywhere,
            style: style
        )
    }

    private var chips: some View {
        HStack(spacing: 8) {
            Pill(title: "All servers", selected: picked == nil) { picked = nil }
            // A source with both books and manga is two pills, one for
            // each, as it was before.
            ForEach(store.sources) { source in
                let kinds = Set(grouped(source).map(\.lead.isComic))
                if kinds.count > 1 {
                    chip("\(source.name) · Books", Chip(source: source.id, manga: false))
                    chip("\(source.name) · Manga", Chip(source: source.id, manga: true))
                } else {
                    chip(source.name, Chip(source: source.id))
                }
            }
        }
    }

    private func chip(_ title: String, _ chip: Chip) -> some View {
        Pill(title: title, selected: picked == chip) { picked = chip }
    }

    // MARK: Notices

    /// Words and cards keep to a readable width; only covers fill the page.
    private func column(@ViewBuilder content: () -> some View) -> some View {
        Group(content: content)
            .frame(maxWidth: Token.Width.column, alignment: .leading)
    }

    @ViewBuilder
    private var notices: some View {
        if ServerGuideCard.shows(sources: store.sources, waiting: !store.accessRequests.isEmpty, closed: guideClosed) {
            ServerGuideCard { withAnimation(.snappy) { guideClosed = true } }
        }
        if let offlineLine {
            Notice(text: offlineLine, actionTitle: "Try again") { Task { await refresh() } }
        }
        ForEach(rejectedShown) { signInNotice($0) }
        #if !APP_STORE
        if let notice { extensionNotice(notice) }
        #endif
    }

    /// Which of the servers shown did not answer. One that refused the
    /// sign-in has a card of its own.
    private var offlineLine: String? {
        let names = shownSources
            .filter { outdated.contains($0.id) && rejected[$0.id] == nil }
            .map(\.name)
        guard !names.isEmpty else { return nil }
        return "Can’t reach \(names.formatted(.list(type: .or))). These books are from your last visit."
    }

    /// Rejected sources the grid is showing: all of them, or the one
    /// whose chip is picked.
    private var rejectedShown: [CatalogSource] {
        shownSources.filter { rejected[$0.id] != nil }
    }

    @ViewBuilder
    private func signInNotice(_ source: CatalogSource) -> some View {
        if case let .unauthorizedElsewhere(url) = rejected[source.id], let address = url.origin {
            noticeCard(
                icon: "arrow.triangle.branch",
                title: "\(source.name) uses another address",
                message: moveProblem[source.id] ?? moveMessage(source, to: url, address)
            ) {
                Button("Use \(address)") { Task { await move(source, to: url) } }
            }
        } else {
            noticeCard(
                icon: "key",
                title: "Sign in to \(source.name) again",
                message: ready.contains(source.id)
                    ? "Your password may have changed. These books are from your last visit."
                    : "Your password may have changed."
            ) {
                NavigationLink("Sign in again") {
                    EditSourcePage(source: source, online: nil)
                }
            }
        }
    }

    private func moveMessage(_ source: CatalogSource, to url: URL, _ address: String) -> String {
        let question = "Its books are at \(address). If that’s your server too, use that address and Shelf will sign in there."
        guard source.rootURL.scheme == "https", url.scheme != "https" else { return question }
        return question + " That address isn’t encrypted, so your password could be read on the way."
    }

    private func noticeCard(
        icon: String,
        title: String,
        message: String,
        close: (() -> Void)? = nil,
        @ViewBuilder action: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Token.onAccent)
                    .frame(width: 32, height: 32)
                    .background(Token.accentFill, in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(Token.sans(15, 540))
                        .tracking(-0.14)
                        .foregroundStyle(Token.text)
                    Text(message)
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let close { CloseButton(action: close) }
            }
            action()
                .buttonStyle(.shelf(.primary, fullWidth: false, height: 36))
        }
        .padding(14)
        .background(Token.accentFill.opacity(0.06), in: RoundedRectangle(cornerRadius: Token.Radius.md))
    }

    /// The server under the address its own feed gives, once it has
    /// answered there: a server set up wrong can name one that nobody
    /// else can reach.
    private func move(_ source: CatalogSource, to address: URL) async {
        let moved = source.moved(to: address)
        do {
            _ = try await OPDSClient(source: moved).feed()
        } catch {
            moveProblem[source.id] = "Shelf couldn’t open \(address.origin ?? "that address"). \(error.localizedDescription)"
            return
        }
        moveProblem[source.id] = nil
        catalogs.forgetRoot(of: source)
        store.updateSource(moved, password: nil)
        await load(moved, fresh: true)
    }

    #if !APP_STORE
    private func extensionNotice(_ source: CatalogSource) -> some View {
        noticeCard(
            icon: "puzzlepiece.extension",
            title: "\(source.name) needs extensions",
            message: "Add one, then search here for series to add to your server.",
            close: {
                let hidden = hiddenNotices.split(separator: ",").map(String.init) + [source.id.uuidString]
                withAnimation(.snappy) { hiddenNotices = hidden.joined(separator: ",") }
            }
        ) {
            NavigationLink("Set up extensions") { ExtensionsView(source: source) }
        }
    }
    #endif

    // MARK: The grid

    @ViewBuilder
    private var grid: some View {
        let shown = findings
        let holdings = ShelfHoldings(store)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                SectionLabel(loading ? heading : "\(heading) · \(shown.count)")
                if isRefreshing {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel("Refreshing")
                }
                Spacer(minLength: 8)
                Button {
                    reversed.toggle()
                } label: {
                    Text("\(sort.label) \(reversed ? "↑" : "↓")")
                        .textStyle(.subhead)
                        .foregroundStyle(Token.text)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.icon)
                .accessibilityLabel("Sorted by \(sort.label), \(sort.direction(reversed: reversed))")
                .accessibilityHint("Reverses the order")
            }

            if loading {
                LoadingLine(text: "Loading books…")
            } else if shown.isEmpty {
                let unreachable = shownSources.allSatisfy { failed.contains($0.id) }
                // The sign-in card above already says why, and how to fix it.
                let refused = unreachable && shownSources.allSatisfy { rejected[$0.id] != nil }
                if !refused {
                    EmptyHint(
                        title: unreachable ? "Can’t reach \(shownSources.count == 1 ? shownSources[0].name : "your servers")" : "Nothing here",
                        message: unreachable
                            ? "Check your connection and that the server is on, then try again."
                            : tags.isEmpty ? "This server has no books yet." : "No books have all of those tags.",
                        actionTitle: unreachable ? "Try again" : nil,
                        action: { Task { await refresh() } }
                    )
                }
            } else {
                CoverGrid {
                    ForEach(shown) { finding in
                        tile(finding, isHeld: holdings.holds(finding))
                            // Near the end: the next page of whichever
                            // source this title came from.
                            .onAppear {
                                if finding.id == shown.last?.id {
                                    Task { await more(finding.source) }
                                }
                            }
                    }
                }
            }
        }
    }

    private func tile(_ finding: CatalogFinding, isHeld: Bool) -> some View {
        CatalogTile(finding: finding, isHeld: isHeld) {
            if finding.isSeries, let key = finding.lead.seriesKey, let page = pages[finding.source.id] {
                // The grid has read every chapter, so the series page
                // needs nothing more. If a page failed, it searches for
                // the series' name: its own pages, not the whole catalog
                // again.
                SeriesPage(
                    key: key,
                    name: finding.title,
                    source: finding.source,
                    feed: page.root?.searchURL(for: finding.title)
                        ?? catalogs.searchURL(finding.title, in: finding.source)
                        ?? page.url,
                    known: page.chapters[key] ?? [],
                    whole: page.complete
                )
            } else {
                BookPage(entry: finding.lead, from: finding.source)
            }
        }
    }

    // MARK: Loading

    /// The kept copy first, drawn at once, then the catalog: one root
    /// (shared with search) and one first page decide whether the rest
    /// needs reading again. `fresh` is a refresh, which reads
    /// it all whatever the mark says.
    ///
    /// Whatever is read replaces the grid in one go, covers included,
    /// so titles never arrive a page at a time. Leaving the tab cancels
    /// this partway and drops what it had read; the next visit starts
    /// over from the kept copy.
    private func load(_ source: CatalogSource, fresh: Bool = false) async {
        failed.remove(source.id)
        let kept = fresh || pages[source.id] != nil ? nil : await DiscoverCache.read(source)
        // Both asked before the kept grid draws, so a server that has
        // gone away holds up neither the grid nor the check. The first
        // page is asked beside the root rather than after it: the root
        // is still where the list is found, but it rarely moves.
        async let asked = catalogs.root(of: source)
        async let guessed = peek(kept?.url, of: source)
        if let found = kept {
            var page = Page(url: found.url, entries: found.entries, label: found.label, last: found.last)
            // Not known to be whole until the mark says nothing moved:
            // a series opened before then asks the catalog once.
            page.complete = false
            // Only covers already on this Mac: a server that is down
            // would hold the kept grid behind thirty cover timeouts.
            // The tiles fetch the rest themselves.
            await prefetchCovers(page, of: source, cachedOnly: true)
            pages[source.id] = page
            ready.insert(source.id)
        }
        do {
            let client = OPDSClient(source: source)
            let root = try await asked
            rejected[source.id] = nil
            outdated.remove(source.id)
            guard let (url, label) = Self.list(in: root, of: source) else {
                pages[source.id] = Page(url: source.rootURL, entries: [], label: "All books", root: root)
                ready.insert(source.id)
                return
            }
            let first: OPDSFeed
            if url == source.rootURL {
                first = root
            } else if url.absoluteString == kept?.url.absoluteString, let feed = await guessed {
                first = feed
            } else {
                first = try await client.feed(at: url)
            }
            try Task.checkCancellation()

            let mark = DiscoverCache.Mark(root: root, url: url, first: first)
            if let kept, kept.mark == mark {
                pages[source.id]?.root = root
                pages[source.id]?.complete = true
                return
            }
            let start = Page(url: url, entries: first.readable, label: label, next: first.nextPageURL, last: first.lastPageURL, root: root)
            let page = try await readRest(start, of: source)
            await prefetchCovers(page, of: source)
            try Task.checkCancellation()
            pages[source.id] = page
            ready.insert(source.id)
            // A page that failed would be kept missing until the
            // catalog next changes; better to read it all again.
            if page.complete {
                await DiscoverCache.write(
                    .init(root: source.rootURL.absoluteString, url: url, label: label, last: page.last, entries: page.entries, mark: mark),
                    for: source
                )
            }
        } catch {
            // A grid already on screen stays; one that never drew says
            // the catalog could not be reached.
            if !Task.isCancelled {
                if ready.contains(source.id) { outdated.insert(source.id) } else { failed.insert(source.id) }
            }
            if let refusal = error as? OPDSClient.ClientError, refusal.isRefusal { rejected[source.id] = refusal }
        }
    }

    /// Every source again. The grid on screen stays until each catalog's
    /// new read is in.
    private func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        await withTaskGroup(of: Void.self) { group in
            for source in store.sources {
                catalogs.forgetRoot(of: source)
                group.addTask { await load(source, fresh: true) }
            }
        }
    }

    private func peek(_ url: URL?, of source: CatalogSource) async -> OPDSFeed? {
        guard let url, url != source.rootURL else { return nil }
        return try? await OPDSClient(source: source).feed(at: url)
    }

    /// Which of the root's feeds the grid lists, and what to call it.
    /// The root itself when it lists books; nil when it is a menu with
    /// nothing to follow.
    private static func list(in root: OPDSFeed, of source: CatalogSource) -> (URL, String)? {
        if !root.readable.isEmpty { return (source.rootURL, "All books") }
        let nav = root.navigation
        func find(_ words: [String]) -> OPDSEntry? {
            nav.first { entry in words.contains { entry.title.localizedCaseInsensitiveContains($0) } }
        }
        // The whole catalog first. A recent feed is one busy
        // manga's latest chapters, which groups to one title.
        // Then what is popular, which is how a vast catalog like
        // Gutenberg's is worth opening on: its newest are obscure.
        guard let entry = find(["all books", "all", "by title", "title"]) ?? find(["popular"]) ?? find(["recent", "newest", "latest", "new"]) ?? nav.first,
              let url = entry.subsectionLink?.href
        else { return nil }
        return (url, entry.title.lowercased().hasPrefix("all") ? "All books" : entry.title)
    }

    #if !APP_STORE
    /// Which servers can fetch manga but have no extension to fetch it
    /// with yet: the card that says so, until it is closed.
    private func findExtensionless() async {
        var found: [CatalogSource] = []
        for source in store.sources {
            let client = DiscoverClient(source: source, shim: .manga)
            guard await client.isAvailable(), let all = try? await client.extensions() else { continue }
            if !all.contains(where: \.isInstalled) { found.append(source) }
        }
        needsExtensions = found
    }
    #endif

    /// Fetches the covers the grid opens on, a few at a time, so they
    /// arrive with the grid rather than after it. A cover that fails
    /// is left to the tile, which shows its placeholder.
    private func prefetchCovers(_ page: Page, of source: CatalogSource, cachedOnly: Bool = false) async {
        let urls = CatalogFinding.group(page.entries, from: source)
            .prefix(30)
            .compactMap(\.lead.artworkURL)
        await withTaskGroup(of: Void.self) { group in
            for (index, url) in urls.enumerated() {
                if index >= 6 { await group.next() }
                group.addTask { _ = await CatalogImage<EmptyView>.fetch(url, authorization: source.authorization(for: url), cachedOnly: cachedOnly) }
            }
        }
    }

    /// Reads every page after `start`. Numbered pages are asked for
    /// several at a time and added in page order once all are in. A page
    /// that fails is asked for once more on its own; one that fails
    /// again is left out, and the read is not `complete`.
    private func readRest(_ start: Page, of source: CatalogSource) async throws -> Page {
        let client = OPDSClient(source: source)
        var page = start
        var seen = Set(page.entries.map(\.id))

        // Gutenberg's lists run to thousands of pages of whole books,
        // nothing to group. One page, and the end of the grid asks for
        // the next as it is reached.
        if Gutenberg.serves(source.rootURL) { return page }

        // A catalog of chapters groups down to a handful of titles:
        // sixteen hundred files on the home server are ten series.
        // Read every page so the grid shows every title, not whichever
        // manga fills the first pages.
        if let urls = Self.pageURLs(next: page.next, last: page.last) {
            var read: [Int: [OPDSEntry]] = [:]
            await withTaskGroup(of: (Int, [OPDSEntry]?).self) { group in
                for (index, url) in urls.enumerated() {
                    if index >= Self.parallelPages, let (done, entries) = await group.next() {
                        read[done] = entries
                    }
                    group.addTask { (index, try? await client.feed(at: url).readable) }
                }
                for await (done, entries) in group { read[done] = entries }
            }
            try Task.checkCancellation()
            for index in urls.indices where read[index] == nil {
                read[index] = try? await client.feed(at: urls[index]).readable
            }
            try Task.checkCancellation()
            for index in urls.indices {
                page.append((read[index] ?? []).filter { seen.insert($0.id).inserted })
            }
            page.next = nil
            // A catalog past the cap leaves a series short, so its page
            // goes and asks.
            page.complete = urls.last?.absoluteString == page.last?.absoluteString
                && urls.indices.allSatisfy { read[$0] != nil }
            return page
        }

        // A catalog that doesn't number its pages is walked one `next`
        // link at a time. Capped, so a vast catalog does not page
        // forever; one that stops short leaves `next` for the end of
        // the grid to carry on from.
        for _ in 0..<60 {
            guard let next = page.next, let feed = try? await client.feed(at: next) else { break }
            try Task.checkCancellation()
            let fresh = feed.readable.filter { seen.insert($0.id).inserted }
            page.append(fresh)
            // A page with nothing new is the end, whatever its links say.
            page.next = fresh.isEmpty ? nil : feed.nextPageURL
        }
        page.complete = page.next == nil
        return page
    }

    /// Every page after the first, from the first page's `next` and
    /// `last` links, when they differ only in a numbered `page` (as
    /// OPDShelf's `?page=2` … `?page=33` do). Nil for any other shape,
    /// which is then walked one `next` link at a time.
    static func pageURLs(next: URL?, last: URL?) -> [URL]? {
        guard let next, let last,
              var parts = URLComponents(url: next, resolvingAgainstBaseURL: false),
              let lastParts = URLComponents(url: last, resolvingAgainstBaseURL: false),
              let from = pageNumber(in: parts), let to = pageNumber(in: lastParts), from <= to,
              withoutPage(parts) == withoutPage(lastParts)
        else { return nil }
        let items = parts.queryItems ?? []
        return (from...min(to, from + 59)).compactMap { number in
            parts.queryItems = items.map { $0.name == "page" ? URLQueryItem(name: "page", value: String(number)) : $0 }
            return parts.url
        }
    }

    private static func pageNumber(in parts: URLComponents) -> Int? {
        guard let items = parts.queryItems, items.filter({ $0.name == "page" }).count == 1 else { return nil }
        return items.first { $0.name == "page" }?.value.flatMap { Int($0) }
    }

    private static func withoutPage(_ parts: URLComponents) -> URLComponents {
        var copy = parts
        copy.queryItems = parts.queryItems?.filter { $0.name != "page" }
        return copy
    }

    private func more(_ source: CatalogSource) async {
        guard let page = pages[source.id], let next = page.next, !fetchingMore.contains(source.id) else { return }
        fetchingMore.insert(source.id)
        defer { fetchingMore.remove(source.id) }
        guard let feed = try? await OPDSClient(source: source).feed(at: next) else { return }
        let seen = Set(page.entries.map(\.id))
        let fresh = feed.readable.filter { !seen.contains($0.id) }
        pages[source.id]?.append(fresh)
        // A page with nothing new is the end, whatever its links say.
        pages[source.id]?.next = fresh.isEmpty ? nil : feed.nextPageURL
        if pages[source.id]?.next == nil { pages[source.id]?.complete = true }
    }
}

/// The round button at the end of Discover's search row, and the menu it
/// opens: what to list, in what order, which tags, and (with a server
/// that can fetch) how far a search reaches. A pink dot on it while a
/// filter is on.
struct DiscoverFilterButton: View {
    struct Tag: Hashable {
        let name: String
        let group: String?
        let count: Int
    }

    let showsType: Bool
    @Binding var type: DiscoverType
    @Binding var sort: DiscoverSort
    @Binding var reversed: Bool
    @Binding var tags: Set<String>
    let available: [Tag]
    let canFetch: Bool
    @Binding var everywhere: Bool
    var style: RoundButton.Style = .wash

    @Environment(DropdownCenter.self) private var center: DropdownCenter?
    @State private var id = UUID()

    private enum Level: Equatable {
        case main, tags
    }

    var body: some View {
        Button {
            guard let center else { return }
            if center.request?.id == id {
                center.close()
            } else {
                open(.main)
            }
        } label: {
            RoundGlyph(systemImage: "line.3.horizontal.decrease", style: style, size: Token.touchTarget)
                .overlay(alignment: .topTrailing) {
                    if !tags.isEmpty || type != .all {
                        Circle()
                            .fill(Token.danger)
                            .frame(width: 7, height: 7)
                            .padding(9)
                    }
                }
        }
        .buttonStyle(.drawn(in: Circle()))
        .help("Sort and filter")
        .anchorPreference(key: DropdownAnchors.self, value: .bounds) { [id: $0] }
        .accessibilityLabel("Sort and filter")
        .accessibilityValue(tags.isEmpty ? sort.label : "\(sort.label), \(tags.count) tags")
    }

    private func open(_ level: Level) {
        guard let center else { return }
        var labels: [String] = []
        var actions: [Int: () -> Void] = [:]
        var request = DropdownCenter.Request(id: id, labels: [], selected: nil) { _ in }

        func header(_ text: String) {
            request.headers.insert(labels.count)
            labels.append(text)
        }
        func row(_ text: String, on: Bool = false, detail: String? = nil, keepsOpen: Bool = false, divider: Bool = false, run: @escaping () -> Void) {
            let index = labels.count
            if on { request.highlighted.insert(index) }
            if let detail { request.details[index] = detail }
            if keepsOpen { request.keepsOpen.insert(index) }
            if divider { request.dividers.insert(index) }
            actions[index] = run
            labels.append(text)
        }
        func tagRows(_ list: [Tag]) {
            for tag in list {
                row(tag.name, on: tags.contains(tag.name), detail: "\(tag.count)", keepsOpen: true) {
                    if tags.contains(tag.name) { tags.remove(tag.name) } else { tags.insert(tag.name) }
                    open(level)
                }
            }
        }

        switch level {
        case .main:
            if showsType {
                header("TYPE")
                for option in DiscoverType.allCases {
                    row(option.label, on: type == option) { type = option }
                }
            }
            request.dividers.insert(labels.count)
            header("SORT BY")
            if !showsType { request.dividers.remove(labels.count - 1) }
            for option in DiscoverSort.allCases {
                row(option.label, on: sort == option, detail: sort == option ? option.direction(reversed: reversed) : nil) {
                    if sort == option { reversed.toggle() } else { sort = option; reversed = false }
                }
            }
            if !available.isEmpty {
                row("Tags", detail: (tags.isEmpty ? "All" : "\(tags.count)") + " ›", keepsOpen: true, divider: true) {
                    open(.tags)
                }
            }
            #if !APP_STORE
            if canFetch {
                request.dividers.insert(labels.count)
                header("SEARCH REACH")
                row("Shortlist", on: !everywhere) { everywhere = false }
                row("Every source", on: everywhere) { everywhere = true }
            }
            #endif

        case .tags:
            row("‹ Tags", on: true, keepsOpen: true) { open(.main) }
            request.dividers.insert(labels.count)
            tagRows(available)
        }

        let run = actions
        center.open(DropdownCenter.Request(
            id: id,
            labels: labels,
            selected: nil,
            destructive: request.destructive,
            details: request.details,
            highlighted: request.highlighted,
            headers: request.headers,
            dividers: request.dividers,
            keepsOpen: request.keepsOpen
        ) { index in run[index]?() })
    }
}
