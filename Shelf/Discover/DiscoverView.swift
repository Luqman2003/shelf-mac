import SwiftUI

/// Find a novel the server has never pulled, and put it in the pipeline.
///
/// Browse shows what the catalog already has. This is the step before
/// that — the thing that used to mean SSHing in and editing library.txt.
struct DiscoverView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(BookAdder.self) private var adder

    /// Pushes the sources list. It is reachable from Settings too; the
    /// design puts it here, since this is where a source is what you
    /// are looking at.
    @State private var showingSources = false
    private func showSources() { showingSources = true }
    /// Set from elsewhere in the app to open Sources when Discover next
    /// appears.
    @MainActor static var opensSources = false

    #if !APP_STORE
    @State private var source: CatalogSource?
    #endif
    /// Whether a server here can fetch new titles. Never asked in the App
    /// Store app, so it stays nil there.
    @State private var available: Bool?
    @State private var query = ""
    #if !APP_STORE
    /// Set when the box holds a ref rather than a title: a group says
    /// which edition it reads as `plugin:path`, and typing that in
    /// should fetch exactly it rather than search for its words.
    @State private var refEntry: String?
    #endif
    @State private var everywhere = false

    #if !APP_STORE
    /// Which fetchers to ask: the Type chosen in the sort-and-filter
    /// menu, shared with the grid.
    ///
    /// Not only tidier — faster. Asking for a manga skips two hundred
    /// novel scrapers, and asking for a novel skips every Tachiyomi
    /// extension. The two answer at wildly different speeds, so the
    /// one you did not want is usually the one you were waiting for.
    @AppStorage("discover.type") private var type: DiscoverType = .all
    #endif
    /// The Connect a source sheet, from the empty page's card.
    @State private var connecting = false
    /// People asking to join a server you run.
    @State private var hostRequests = HostRequests()

    #if !APP_STORE
    @State private var mangaAvailable = false
    /// Refs that came from the manga shim. The two use different id
    /// shapes anyway, but guessing from the shape of somebody else's
    /// identifier is how you get a follow sent to the wrong service.
    @State private var mangaRefs: Set<String> = []

    @State private var job: DiscoverClient.SearchJob?
    @State private var mangaJob: DiscoverClient.SearchJob?
    /// What the list actually shows.
    ///
    /// The server re-ranks on every poll, so binding the list straight to
    /// `job.results` makes rows jump while sources are still reporting —
    /// and a row that moves under your finger means tapping Add on the
    /// wrong novel, which costs a long download and a bad line in
    /// library.txt. So results are appended in arrival order while the
    /// search runs, and sorted once, when it finishes.
    @State private var displayed: [DiscoverClient.Result] = []
    @State private var searching = false
    @State private var error: String?
    #endif
    /// Held by the app, not by this screen: switching tabs tears this
    /// screen down, and a follow outlives that by minutes or hours.
    @Environment(Follows.self) private var follows
    @Environment(\.openURL) private var openURL

    /// Searching the catalogs themselves, which is a different question
    /// from searching the sources: "what is already on my server" as
    /// against "what could my server go and get".
    ///
    /// Fast — one GET per catalog — so these land while the shim is
    /// still starting up, and they go above the fetchable results
    /// because a book you already have beats a book you could have.
    @State private var catalogs = CatalogSearch()
    @State private var hits: [CatalogFinding] = []
    @State private var searchingCatalogs = false
    @State private var downloads: [String: FollowState] = [:]
    /// Whether a catalog had more than this screen is showing.
    @State private var truncated = false
    /// So an empty result reads as "nothing found" rather than as the
    /// screen you have not used yet.
    @State private var searchedOnce = false

    /// Where a given result has got to. Keyed by `ref`.
    ///
    /// Add is one action. Underneath it is still two steps — the server
    /// scrapes the novel, then this Mac downloads the EPUB — but that
    /// is an implementation detail and an earlier version leaking it to
    /// the user was simply wrong: you tapped Add, it said "Added", and
    /// nothing was in your library. The stages show as progress, never
    /// as something else to tap.
    private enum FollowState {
        case building
        case downloading
        case inLibrary(partial: Bool)
        /// On the server, deliberately not on this Mac. A followed
        /// manga is a whole series of chapters; pulling four hundred
        /// of them down because somebody tapped Add is not what they
        /// asked for. They are on the shelf, ready to open.
        case onServer(partial: Bool)
        case failed(String)
    }

    #if !APP_STORE
    /// The novel fetcher, and the manga one when the server has it.
    ///
    /// Both speak the same routes, so there is one search here and one
    /// list, not two tabs. Which shim a result came from is remembered
    /// only so that following it goes back to the right one.
    private var client: DiscoverClient? {
        // Only once a fetcher answered: asking one that isn't there
        // put "This source has no discover service" over every search
        // of a plain catalog, which is every search for someone with
        // only Gutenberg.
        guard available == true, let source else { return nil }
        return DiscoverClient(source: source, shim: .novels)
    }

    private var mangaClient: DiscoverClient? {
        guard mangaAvailable, let source else { return nil }
        return DiscoverClient(source: source, shim: .manga)
    }

    private func client(for ref: String) -> DiscoverClient? {
        mangaRefs.contains(ref) ? mangaClient : client
    }
    #endif

    /// One result, from either half of the search.
    ///
    /// The halves are still two questions — what the server has, and
    /// what it could go and get — but they were never two kinds of
    /// answer, and showing them as two lists made a reader pick which
    /// list to read before they could look for a title.
    private enum Finding: Identifiable {
        case onServer(CatalogFinding)
        #if !APP_STORE
        case fetchable(DiscoverClient.Result)
        #endif

        var id: String {
            switch self {
            case let .onServer(held): "held-\(held.id)"
            #if !APP_STORE
            case let .fetchable(result): "fetch-\(result.ref)"
            #endif
            }
        }

        var title: String {
            switch self {
            case let .onServer(held): held.title
            #if !APP_STORE
            case let .fetchable(result): result.name
            #endif
            }
        }
    }

    /// What the list shows: everything found, once each.
    ///
    /// Already-there first, because a title you have needs no decision
    /// and a title you do not have is the one to read down to. A
    /// fetchable result whose title the server already holds is
    /// dropped rather than shown twice — two rows for one series, one
    /// of them offering to fetch what is already downstairs, is the
    /// confusing half of the old two-section layout even after the
    /// headings come off.
    private var findings: [Finding] {
        let held = hits.map(Finding.onServer)
        #if APP_STORE
        return held
        #else
        var seen = Set(held.map { $0.title.folded })
        let fetchable = displayed.compactMap { result -> Finding? in
            seen.insert(result.name.folded).inserted ? .fetchable(result) : nil
        }
        return held + fetchable
        #endif
    }

    /// Whether a search has been asked, so its results show instead
    /// of the grid.
    private var isSearching: Bool {
        #if !APP_STORE
        if !displayed.isEmpty || refEntry != nil || job != nil || searching { return true }
        #endif
        return !hits.isEmpty || searchedOnce
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.sources.isEmpty { firstVisit } else { browse }
            }
            .navigationDestination(isPresented: $showingSources) { SourcesView(embedded: true) }
            // A group's "Can't get it yet" sends you here to add a source.
            // Discover is not on screen when that is asked, so the ask
            // waits for it.
            .onAppear {
                if Self.opensSources {
                    Self.opensSources = false
                    showingSources = true
                }
            }
        }
        .takesDroppedBooks()
        .shelfSheet(isPresented: $connecting) { ConnectSourceSheet() }
        #if !APP_STORE
        .task { await pickSource() }
        #endif
        // One root feed per catalog. It is what says whether a catalog
        // can be searched at all, and the grid below starts from the
        // same one: `catalogs` asks for it once for both.
        //
        // Keyed on the list of sources, not run once: a tab view keeps
        // this screen alive, so a plain `.task` would never run again
        // after someone adds a catalog under Sources — and a catalog
        // added five minutes ago would sit there unsearched with no
        // sign of why.
        .task(id: store.sources.map(\.id)) {
            for source in store.sources {
                await catalogs.resolve(source)
            }
        }
        // Who wants in on a server you run, and whether a server you
        // asked has answered: on the way in and every so
        // often while Discover is open.
        .task(id: store.sources.map(\.id)) {
            var tick = 0
            while !Task.isCancelled {
                if tick % 6 == 0 { await hostRequests.refresh(store.sources) }
                if store.accessRequests.contains(where: { $0.status == .waiting }) {
                    _ = await AccessClient.checkWaiting(in: store)
                }
                tick += 1
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    @ViewBuilder
    private var headerButtons: some View {
        HeaderPill("Add books", systemImage: "tray.and.arrow.up") { adder.isChoosing = true }
            .help("Add books (⌘O)")
        HeaderPill("Servers", systemImage: "icon-server-thin", action: showSources)
    }

    private var browse: some View {
        // The search box is here whether or not a fetching shim is.
        // Without one you cannot have the app go and get a novel it has
        // never seen, but you can still search every catalog you have
        // added — which is most of what anybody opens this screen to do.
        DiscoverBrowse(
            searching: isSearching,
            canFetch: available == true,
            everywhere: $everywhere,
            catalogs: catalogs,
            query: $query,
            search: search,
            clearSearch: clearSearch
        ) {
            headerButtons
        } cards: {
            JoinStatusCard()
            ForEach(hostRequests.asking) { entry in
                HostRequestCard(source: entry.source, waiting: entry.waiting) {
                    await hostRequests.refresh(store.sources)
                }
            }
        } results: {
            results
        }
    }

    /// Nothing to discover yet.
    private var firstVisit: some View {
        ShelfPage(title: "Discover", root: true, spacing: 24, width: Token.Width.page) {
            headerButtons
        } content: {
            Group {
                if let request = store.accessRequests.first(where: { $0.status == .waiting }) {
                    FirstSourceWaiting(request: request) {
                        connecting = true
                    } upload: {
                        uploadWay
                    }
                } else {
                    bringBooksIn
                }
            }
            .frame(maxWidth: Token.Width.column, alignment: .leading)
        }
    }

    /// The design's two ways in.
    @ViewBuilder
    private var bringBooksIn: some View {
        Text("Add your books. You can do both.")
            .textStyle(.callout)
            .foregroundStyle(Token.textMuted)
            .fixedSize(horizontal: false, vertical: true)
        VStack(spacing: 12) {
            wayIn(
                icon: "icon-server",
                title: "Connect a server",
                message: "Use Shelf Server, Calibre-Web, Kavita or any OPDS feed. Its books show up here.",
                recommended: true
            ) { connecting = true }
            uploadWay
            ServerGuideCard(title: "No server yet?")
        }
    }

    /// The Add from your Mac card, also offered while a first source is
    /// on its way.
    private var uploadWay: some View {
        wayIn(
            icon: "tray.and.arrow.up",
            title: "Add from your Mac",
            message: "Choose EPUB or CBZ files, or drop them here.",
            recommended: false
        ) { adder.isChoosing = true }
    }

    private func wayIn(
        icon: String,
        title: String,
        message: String,
        recommended: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            WayIn(icon: icon, title: title, message: message, isRecommended: recommended)
        }
        .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.Radius.md)))
    }

    // MARK: Search

    private func clearSearch() {
        query = ""
        hits = []
        searchedOnce = false
        #if !APP_STORE
        job = nil
        displayed = []
        refEntry = nil
        error = nil
        #endif
    }

    /// One sentence naming what a search will reach.
    ///
    /// Built from what the catalogs themselves advertise, not from a
    /// list of server names this app happens to know. A catalog is
    /// searchable because its own feed says so.
    private var scope: String {
        let searchable = store.sources.filter { catalogs.abilities[$0.id] == .search }
        var parts: [String] = []

        if !searchable.isEmpty {
            parts.append(
                onlyGutenberg
                    ? "Project Gutenberg’s free classics"
                    : searchable.count == 1
                    ? searchable[0].name
                    : "\(searchable.count) of your servers"
            )
        }
        #if !APP_STORE
        if available == true {
            // Named separately, because which fetchers a server has is
            // the difference between "nothing matched" and "this
            // server cannot go and get that kind of thing at all" —
            // and a person staring at an empty manga search deserves
            // to know which one they are looking at.
            parts.append(
                mangaAvailable
                    ? "the novel and manga sources your server can fetch from"
                    : "the novel sources your server can fetch from"
            )
        }
        #endif

        guard !parts.isEmpty else {
            return "Your servers can’t be searched. Open one below to browse it."
        }

        let browseOnly = store.sources.count - searchable.count
        let tail = browseOnly > 0
            ? " You can browse the other \(browseOnly == 1 ? "one" : "\(browseOnly)") below."
            : ""
        // Someone who has only the source Shelf starts with should know
        // it is a starting point, not everything Shelf can read.
        let more = onlyGutenberg ? " Add a server to search more." : ""
        return "Searches " + parts.joined(separator: ", and ") + "." + tail + more
    }

    /// Nothing but the Gutenberg source every new install starts with.
    private var onlyGutenberg: Bool {
        !store.sources.isEmpty && store.sources.allSatisfy { Gutenberg.serves($0.rootURL) }
    }

    #if !APP_STORE
    private func progress(_ job: DiscoverClient.SearchJob) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // The shim falls back to every source when its shortlist
            // file is missing, and used to do it in silence: you asked
            // for six, got two hundred and twenty-one, and the only
            // clue was a search that took three minutes. It reports
            // which scope it actually used, so say when that is not
            // the one that was asked for.
            if !everywhere, job.scope == "all" {
                Notice(text: "No shortlist on the server, so this searched every source.", systemImage: "exclamationmark.triangle")
            }
            HStack {
                Text("Searched \(job.searched) of \(job.total) sources")
                Spacer()
                if job.failed > 0 {
                    // Roughly a quarter of sources fail on any given
                    // query — Cloudflare, dead sites, changed markup.
                    // Saying so is better than looking broken.
                    Text("\(job.failed) didn't answer")
                }
            }
            .textStyle(.footnote)
            .foregroundStyle(Token.textMuted)
            ProgressTrack(fraction: job.progress, height: 3)
        }
    }
    #endif

    // MARK: Results

    private var results: some View {
        VStack(alignment: .leading, spacing: 16) {
            // What this box reaches, said before it is pressed. The two
            // halves behave so differently — seconds against minutes,
            // download against scrape — that leaving it implicit is how
            // the screen ends up feeling arbitrary.
            Text(scope)
                .textStyle(.footnote)
                .foregroundStyle(Token.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            #if !APP_STORE
            if everywhere, available == true {
                Text("Every source is about 220 sites and takes a few minutes. The shortlist is six and takes seconds.")
                    .textStyle(.footnote)
                    .foregroundStyle(Token.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let job, job.isRunning || searching {
                progress(job)
            }
            if let error {
                Notice(text: error)
            }
            if let refEntry {
                refRow(refEntry)
            } else {
                found
            }
            #else
            found
            #endif
        }
    }

    /// Whether any part of the search has yet to answer.
    private var looking: Bool {
        #if !APP_STORE
        if searching { return true }
        #endif
        return searchingCatalogs
    }

    private var found: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !findings.isEmpty {
                PageSection(title: findings.count == 1 ? "1 found" : "\(findings.count) found") {
                    ForEach(findings) { finding in
                        findingRow(finding)
                    }
                }
                // Said rather than left implied. A search that quietly
                // stops at twenty-five titles looks like a server that
                // has twenty-five.
                if truncated {
                    Text("There’s more than this. Browse a server to see everything it has.")
                        .textStyle(.footnote)
                        .foregroundStyle(Token.textMuted)
                }
            } else if looking {
                LoadingLine(text: "Searching…")
            } else {
                #if !APP_STORE
                if let job, !job.isRunning {
                    EmptyHint(
                        title: "Nothing found",
                        message: everywhere
                            ? "None of your servers or sources has “\(job.query)”."
                            : "Nothing for “\(job.query)” on your servers or the shortlist. Try every source."
                    )
                } else {
                    nothingInCatalogs
                }
                #else
                nothingInCatalogs
                #endif
            }
        }
    }

    @ViewBuilder
    private var nothingInCatalogs: some View {
        if onlyGutenberg {
            // The moment someone looks for a book Gutenberg cannot have
            // is when a server of their own matters.
            EmptyHint(
                title: "Nothing found",
                message: "Project Gutenberg doesn’t have “\(query.trimmed)”. It only has older books that are free to share. For anything else, set up your own server.",
                actionTitle: "How to set up a server",
                action: { openURL(AppInfo.setupURL) }
            )
        } else {
            EmptyHint(
                title: "Nothing found",
                message: "None of your servers has “\(query.trimmed)”."
            )
        }
    }

    /// One result, whichever half of the search it came from.
    ///
    /// Deliberately one shape and one list. There used to be two
    /// sections — "On your server" and "Your server can fetch these" —
    /// and that was a true description of a flow that no longer
    /// exists. Adding is one action now: the server fetches the series
    /// and it lands on the shelf. What is left for a reader to know is
    /// only whether a title is already there, and that belongs on the
    /// row, not in a heading above a group of them.
    @ViewBuilder
    private func findingRow(_ finding: Finding) -> some View {
        switch finding {
        case let .onServer(held):
            if let link = held.lead.subsectionLink, !held.lead.isPublication {
                NavigationLink {
                    FeedView(source: held.source, url: link.href, title: held.title)
                } label: {
                    heldRow(held)
                }
                .buttonStyle(.row)
            } else if held.isSeries {
                heldRow(held)
            } else {
                NavigationLink {
                    BookPage(entry: held.lead, from: held.source)
                } label: {
                    heldRow(held)
                }
                .buttonStyle(.row)
            }
        #if !APP_STORE
        case let .fetchable(result):
            row(result)
        #endif
        }
    }

    /// A search result as a row: the cover small, the title and where it
    /// is from, and what can be done with it at the end.
    private func resultRow<Trailing: View>(
        title: String,
        detail: String,
        cover: URL?,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 14) {
            // Through the client, so the catalog's own credentials go
            // with the request: a cover behind Basic auth 401s without
            // them, which is most covers on most private catalogs. A
            // manga's cover from the fetcher is on YOUR server too.
            CatalogImage(url: cover) {
                CoverTile(title: title, kindLabel: "Book", seed: coverSeed(title))
            }
            .frame(width: 36, height: 54)
            .clipShape(RoundedRectangle(cornerRadius: Token.Radius.xs + 2))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .textStyle(.headline)
                    .foregroundStyle(Token.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(detail)
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) { Hairline() }
    }

    /// A title the catalog already holds.
    private func heldRow(_ held: CatalogFinding) -> some View {
        resultRow(title: held.title, detail: held.source.name, cover: held.lead.artworkURL) {
            heldAction(held)
        }
    }

    /// Whether this is on the shelf, as opposed to on the server.
    ///
    /// The distinction the row used to miss. A series the catalog holds
    /// was labelled "Added" whatever the shelf had, so a title fetched
    /// on some earlier day — or fetched by the nightly sync, which
    /// nobody tapped Add for — read as done while the library had no
    /// row for it, and the only way in was Settings.
    ///
    /// By key where there is one, because a series name is a title and
    /// two sources' copies of one title are two series. By name as a
    /// fallback, for a shelf row added before the catalog stated a
    /// scope for it.
    private func shelved(_ held: CatalogFinding) -> Bool {
        guard let series = held.series else { return store.contains(held.lead) }
        if let key = held.lead.seriesKey, store.works.contains(where: { $0.seriesKey == key }) {
            return true
        }
        return store.works.contains {
            $0.seriesTitle?.localizedCaseInsensitiveCompare(series) == .orderedSame
        }
    }

    /// Puts a series the catalog already holds onto the shelf.
    ///
    /// Nothing is fetched and nothing is downloaded — the chapters are
    /// already on the server and they stream, so this is the metadata
    /// and nothing else.
    private func shelve(_ held: CatalogFinding) {
        downloads[held.id] = .downloading
        Task {
            do {
                try await follows.shelveSeries(named: held.title, from: held.source)
                downloads[held.id] = .inLibrary(partial: false)
            } catch is CancellationError {
                return
            } catch {
                downloads[held.id] = .failed(error.localizedDescription)
            }
        }
    }

    /// What is left to do with something the server already has.
    ///
    /// Two different actions wearing one label. For a single book it is
    /// a download — a copy on this Mac. For a series it is a shelf
    /// row per chapter, read off the server; the chapters are already
    /// there, so there is nothing to wait for but the catalog.
    @ViewBuilder
    private func heldAction(_ held: CatalogFinding) -> some View {
        switch downloads[held.id] {
        case .downloading:
            stage(held.isSeries ? "Adding" : "Saving")
        case .inLibrary:
            done("In library")
        case let .failed(message):
            retry(message) { held.isSeries ? shelve(held) : download(held) }
        default:
            if held.isSeries ? shelved(held) : store.contains(held.lead) {
                done("In library")
            } else {
                Button("Add") { held.isSeries ? shelve(held) : download(held) }
                    .buttonStyle(.shelf(.secondary, fullWidth: false, height: 32))
            }
        }
    }

    #if !APP_STORE
    private func row(_ result: DiscoverClient.Result) -> some View {
        resultRow(title: result.name, detail: result.source, cover: result.cover) {
            action(for: result)
        }
    }

    @ViewBuilder
    private func action(for result: DiscoverClient.Result) -> some View {
        switch follows[result.ref] {
        // Naming the stage matters: the first is minutes of scraping on
        // the server, the second is seconds of download to this Mac.
        case .building:
            stage("Fetching")
        case .downloading:
            stage("Saving")
        case let .inLibrary(partial):
            done("On shelf", note: partial ? "More on the next sync" : nil)
        case let .onServer(partial):
            done("On shelf", note: partial ? "More on the next sync" : nil)
        case let .failed(message):
            retry(message) { add(result) }
        case nil:
            Button("Add") { add(result) }
                .buttonStyle(.shelf(.secondary, fullWidth: false, height: 32))
        }
    }
    #endif

    private func stage(_ label: String) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            ProgressView().tint(Token.accent)
            Text(label)
                .textStyle(.footnote)
                .foregroundStyle(Token.textMuted)
        }
    }

    private func done(_ label: String, note: String? = nil) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Label(label, systemImage: "checkmark")
                .font(Token.sans(13, 480))
                .foregroundStyle(Token.textMuted)
            if let note {
                Text(note)
                    .textStyle(.footnote)
                    .foregroundStyle(Token.textMuted)
            }
        }
    }

    private func retry(_ message: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            HeaderPill("Retry", danger: true, action: action)
            Text(message)
                .textStyle(.footnote)
                .foregroundStyle(Token.textMuted)
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
        }
        .frame(maxWidth: 150, alignment: .trailing)
    }

    // MARK: Work

    #if !APP_STORE
    private func pickSource() async {
        guard available == nil else { return }
        for candidate in store.sources {
            if await DiscoverClient(source: candidate, shim: .novels).isAvailable() {
                source = candidate
                available = true
                // Asked separately, because a server can have one
                // fetcher and not the other: they are two add-ons and
                // either may be missing. Caddy answers 502 for the
                // one that is not installed, which is a fact worth
                // having rather than an error worth showing.
                mangaAvailable = await DiscoverClient(source: candidate, shim: .manga).isAvailable()
                return
            }
        }
        for candidate in store.sources where await DiscoverClient(source: candidate, shim: .manga).isAvailable() {
            // Manga but no novels. Unusual, and still a working server.
            source = candidate
            available = true
            mangaAvailable = true
            return
        }
        source = store.sources.first
        available = false
    }

    /// A ref is `plugin:path` — one token, a colon, no spaces. A title
    /// with a colon in it ("Vol. 1: Beginnings") has a space after the
    /// colon, so the two do not collide.
    private static let refPattern = /^[A-Za-z0-9_.-]+:\S+$/
    #endif

    private func search() {
        // Deliberately not `guard let client`: with no fetching shim
        // the catalogs can still be searched, and that is the whole
        // point of splitting the two.
        guard !query.trimmed.isEmpty, !looking else { return }
        let text = query.trimmed

        #if !APP_STORE
        // A ref names one exact edition for the shim to go and build.
        // It means nothing to a catalog, so this branch stays whole.
        if client != nil, text.wholeMatch(of: Self.refPattern) != nil {
            error = nil
            job = nil
            displayed = []
            mangaRefs = []
            mangaJob = nil
            hits = []
            refEntry = text
            addByRef(text)
            return
        }
        refEntry = nil
        error = nil
        job = nil
        mangaJob = nil
        displayed = []
        mangaRefs = []
        #endif
        hits = []
        downloads = [:]
        truncated = false
        searchedOnce = true

        searchCatalogs(for: text)

        #if !APP_STORE
        // The manga shim runs beside the novel one, into the same
        // list. One search box, one set of results: what the server
        // can go and get, whatever kind of thing it is.
        if type != .books { searchManga(for: text) }

        // Only the shim's half needs a source behind it. The catalogs
        // answer for themselves.
        guard type != .manga, let client else { return }
        searching = true

        Task {
            defer { searching = false }
            do {
                let id = try await client.startSearch(text, everywhere: everywhere)
                while true {
                    let snapshot = try await client.searchJob(id)
                    job = snapshot
                    guard snapshot.isRunning else {
                        // Done: take the server's ranking in full —
                        // but only of its own results. This list is
                        // two shims now, and assigning the novel
                        // half's answer over the whole thing threw
                        // away everything the manga half had found,
                        // silently, whenever the novels finished last.
                        let mine = snapshot.results
                        let known = Set(mine.map(\.ref))
                        let theirs = displayed.filter {
                            mangaRefs.contains($0.ref) && !known.contains($0.ref)
                        }
                        displayed = mine + theirs
                        if let message = snapshot.error { error = message }
                        return
                    }
                    // Running: only ever append, so nothing already on
                    // screen changes position.
                    let known = Set(displayed.map(\.ref))
                    displayed.append(contentsOf: snapshot.results.filter { !known.contains($0.ref) })
                    // Fast enough that results visibly fill in, slow
                    // enough not to hammer a box also serving Jellyfin.
                    try await Task.sleep(for: .milliseconds(700))
                }
            } catch is CancellationError {
                return
            } catch {
                self.error = error.localizedDescription
            }
        }
        #endif
    }

    #if !APP_STORE
    /// The same search, asked of the manga fetcher.
    ///
    /// Deliberately a separate task rather than a second branch inside
    /// `search()`: the two shims answer at wildly different speeds —
    /// seconds for a handful of manga sources, minutes for two hundred
    /// novel plugins — and neither should be waiting on the other.
    private func searchManga(for text: String) {
        guard let mangaClient else { return }
        Task {
            do {
                let id = try await mangaClient.startSearch(text, everywhere: everywhere)
                while true {
                    let snapshot = try await mangaClient.searchJob(id)
                    mangaJob = snapshot
                    let known = Set(displayed.map(\.ref))
                    let fresh = snapshot.results.filter { !known.contains($0.ref) }
                    displayed.append(contentsOf: fresh)
                    for result in snapshot.results { mangaRefs.insert(result.ref) }
                    guard snapshot.isRunning else { return }
                    try await Task.sleep(for: .milliseconds(700))
                }
            } catch is CancellationError {
                return
            } catch {
                // Not raised to the person: the novel half of the
                // search is still running and still useful, and a
                // manga fetcher that is down should cost them manga
                // results rather than the whole screen.
                mangaJob = nil
            }
        }
    }
    #endif

    /// Asks every catalog that can be searched what it already holds.
    ///
    /// All at once, and appended as each answers. Appending rather than
    /// re-sorting is the same rule the shim's results follow, and for
    /// the same reason: a row that moves under a finger is a download
    /// of the wrong book.
    private func searchCatalogs(for text: String) {
        searchingCatalogs = true
        Task {
            defer { searchingCatalogs = false }

            // Resolved here as well as on appear, and deliberately so.
            // A catalog added moments ago must not be left out of the
            // first search anyone runs with it — that is the search
            // that forms the impression of whether it works at all.
            // `resolve` is cached, so this costs nothing the second
            // time.
            for source in store.sources {
                await catalogs.resolve(source)
            }

            // Anything that can search its own shelves. A server that
            // can also search its extensions does both: what it has and
            // what it could get are different answers to the question.
            let searchable = store.sources.filter { catalogs.abilities[$0.id] != .browse }

            guard !searchable.isEmpty else { return }

            await withTaskGroup(of: (CatalogSource, [OPDSEntry]).self) { group in
                for source in searchable {
                    group.addTask {
                        // A catalog that is down or slow should cost
                        // this search nothing but its own results.
                        let found = (try? await catalogs.search(text, in: source)) ?? []
                        return (source, found)
                    }
                }
                for await (source, entries) in group {
                    // Grouped before anything is shown. A catalog
                    // answers with files, and a long-running series is
                    // hundreds of them — searching for Black Clover and
                    // getting four hundred rows of Black Clover is one
                    // result reported as if it were the whole library.
                    let found = CatalogFinding.group(entries, from: source)
                    if found.count > Self.perCatalogLimit { truncated = true }
                    hits.append(contentsOf: found.prefix(Self.perCatalogLimit))
                }
            }
        }
    }

    private static let perCatalogLimit = 25

    /// Pulls a book your server already has onto this Mac.
    private func download(_ held: CatalogFinding) {
        downloads[held.id] = .downloading
        Task {
            do {
                let filename = try await OPDSClient(source: held.source).download(held.lead)
                var work = held.lead.makeWork()
                work.downloadedFilename = filename
                work.sourceRef = await SourceRef.of(work, at: Paths.books.appendingPathComponent(filename))
                store.add(work)
                downloads[held.id] = .inLibrary(partial: false)
            } catch is CancellationError {
                return
            } catch {
                downloads[held.id] = .failed(error.localizedDescription)
            }
        }
    }

    #if !APP_STORE
    /// One action: have the server fetch it, then put it on the shelf.
    /// The user asked for a book; both halves are the job.
    private func add(_ result: DiscoverClient.Result) {
        guard let client = client(for: result.ref), let source else { return }
        follows.follow(
            ref: result.ref, name: result.name,
            isManga: mangaRefs.contains(result.ref),
            client: client, source: source
        )
    }

    /// A ref has nothing to choose between, so it gets a line saying
    /// what is happening rather than a list of one.
    @ViewBuilder
    private func refRow(_ ref: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Exact copy")
            Text(ref)
                .font(Token.sans(14, 400))
                .foregroundStyle(Token.text)
                .fixedSize(horizontal: false, vertical: true)
            Group {
                switch follows[ref] {
                case .building:
                    Label("Getting it…", systemImage: "arrow.down.circle")
                case .downloading:
                    Label("Downloading to this Mac…", systemImage: "laptopcomputer.and.arrow.down")
                case let .inLibrary(partial):
                    Label(partial ? "In your library, more chapters to come" : "In your library", systemImage: "checkmark")
                case let .onServer(partial):
                    Label(partial ? "In your library, more chapters to come" : "In your library", systemImage: "checkmark")
                case let .failed(message):
                    Text(message).foregroundStyle(Token.danger)
                case nil:
                    EmptyView()
                }
            }
            .textStyle(.subhead)
            .foregroundStyle(Token.textMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }

    private func addByRef(_ ref: String) {
        guard let client = client(for: ref), let source else { return }
        follows.follow(ref: ref, client: client, source: source)
    }
    #endif
}

/// One way to get books, as a card.
private struct WayIn: View {
    let icon: String
    let title: String
    let message: String
    let isRecommended: Bool

    @Environment(\.isControlHovered) private var isHovered

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Token.Radius.md)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                RoundGlyph(systemImage: icon, style: isRecommended ? .filled : .wash, size: 48)
                Spacer()
                if isRecommended {
                    Text("Recommended")
                        .font(Token.sans(12, 480))
                        .foregroundStyle(Token.onAccentWash)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(Token.accentWash, in: Capsule())
                }
            }
            Text(title)
                .textStyle(.section)
                .foregroundStyle(Token.text)
            Text(message)
                .textStyle(.subhead)
                .foregroundStyle(Token.textMuted)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isHovered ? Token.hover : .clear, in: shape)
        .overlay { shape.strokeBorder(Token.border, lineWidth: Token.hairline) }
        .contentShape(shape)
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
