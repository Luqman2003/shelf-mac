import SwiftUI

/// The Shelf tab, as the Final page draws it: the title, a search field
/// with the sort-and-filter button beside it, what you are reading now,
/// then your collections as tabs over a grid of covers.
///
/// The header is drawn in the page rather than by a navigation bar, like
/// every other screen of the redesign, so the title scrolls away with
/// the shelf and the search field is the design's outlined one.
///
/// Looking for something changes the screen's job: once there is a query
/// or a tag filter, "Reading now" folds to a stack one row high, and a
/// query shows the books that match instead of the shelf.
struct LibraryView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ClubStore.self) private var clubs
    @Environment(ProfileBackup.self) private var backup: ProfileBackup?
    @Environment(BookAdder.self) private var adder
    @Environment(Follows.self) private var follows

    // Remembered, because a layout you have to set again every launch
    // is a layout nobody sets. Most are set in Settings › Appearance.
    @AppStorage("discover.guideClosed") private var guideClosed = false
    @AppStorage("library.layout") private var layout: Layout = .grid
    @AppStorage(CoverSize.key) private var coverSize = CoverSize.medium
    @AppStorage("library.sort") private var sort: Sort = .recent
    /// The other way round: oldest first, Z to A, least read first.
    @AppStorage("library.sortReversed") private var sortReversed = false
    @AppStorage("library.groupBadges") private var groupBadges = true
    @AppStorage("library.titles") private var showTitles = true
    @AppStorage("library.progressBar") private var progressBar = false
    /// Settings › Collections: "last", "all", or a collection's id.
    @AppStorage("library.openOn") private var openOn = "last"
    /// The tab showing when the app last closed; empty is All.
    @AppStorage("library.lastCollection") private var lastCollection = ""
    @AppStorage("social") private var social = true

    @State private var check: ChapterCheck?
    @State private var searchText = ""
    /// Tags the shelf is narrowed to. A book with any of them shows.
    @State private var tags: Set<String> = []
    @State private var reading: Work?
    @State private var selected: Work?
    /// Settings › Appearance: the view Reading now opens in.
    @AppStorage(ReadingNowStyle.key) private var readingNowStart: ReadingNowStyle = .stack
    /// The view its header's icons switched to, until Library is left.
    @State private var readingNowStyle: ReadingNowStyle?
    @State private var series: SeriesSelection?
    /// What the "…" menu asked to remove, waiting on a yes.
    @State private var removing: Removal?
    /// A series about to lose every chapter's place. Asked first,
    /// because one tap would otherwise undo months of reading.
    @State private var unreading: (key: String, name: String, chapters: [Work])?
    /// The collection tab showing; nil is All.
    @State private var collectionID: ShelfCollection.ID?
    /// The opening tab is chosen once, when the shelf first appears.
    @State private var placed = false
    @State private var addingTo: ShelfItem?
    @State private var renaming: ShelfCollection?
    @State private var coverFor: Work.ID?

    @State private var searchChrome: SearchChrome = SearchChrome()
    @FocusState private var searching: Bool
    /// The cover the keyboard is on.
    @FocusState private var focusedItem: ShelfItem.ID?
    private static let top = "top"

    /// A book or a whole series, named for the confirmation.
    struct Removal {
        let name: String
        let work: Work?
        let seriesKey: String?
        var isSeries: Bool { seriesKey != nil }
    }

    /// A series, wrapped so it can drive `navigationDestination`.
    ///
    /// Carries the key as well as the name because the name is what
    /// the screen is called and the key is what it selects by — two
    /// sources' copies of one title are two of these.
    struct SeriesSelection: Identifiable, Hashable {
        let key: String
        let name: String
        var id: String { key }
    }

    /// What the shelf shows: a series where chapters collapse into
    /// one, a book where they do not.
    enum ShelfItem: Identifiable {
        case book(Work)
        case series(key: String, name: String, chapters: [Work])

        static func id(ofBook book: Work.ID) -> String { "book-\(book)" }

        var id: String {
            switch self {
            case let .book(work): Self.id(ofBook: work.id)
            case let .series(key, _, _): "series-\(key)"
            }
        }

        /// The book whose progress stands for this tile.
        var lead: Work {
            switch self {
            case let .book(work): work
            case let .series(_, _, chapters): chapters[0]
            }
        }

        /// Whose cover is painted on this tile.
        ///
        /// Not the lead. The lead is the newest chapter, so a tile
        /// taking its cover would change artwork every week a chapter
        /// arrives — and a comic's cover is the first page of its own
        /// file, which for a scanlation is as likely to be a credits
        /// banner as the series art. The first chapter is the one that
        /// does not move.
        var artwork: Work {
            switch self {
            case let .book(work): work
            case let .series(_, _, chapters): chapters.min(by: Self.earlier) ?? chapters[0]
            }
        }

        /// Chapter order where it is known, and the order the shelf
        /// already had where it is not.
        private static func earlier(_ a: Work, _ b: Work) -> Bool {
            switch (a.seriesOrder, b.seriesOrder) {
            case let (x?, y?): x < y
            case (_?, nil): true
            case (nil, _?): false
            default: a.addedAt < b.addedAt
            }
        }

        /// What a tile is called: the series, not whichever chapter
        /// lent its cover.
        var title: String {
            switch self {
            case let .book(work): work.title
            case let .series(_, name, _): name
            }
        }

        /// The line under the title in a row: the author, or how many
        /// chapters there are of a series.
        var byline: String? {
            switch self {
            case let .book(work): work.author
            case let .series(_, _, chapters): chapters.count == 1 ? "1 chapter" : "\(chapters.count) chapters"
            }
        }

        /// Every book behind the tile.
        var works: [Work] {
            switch self {
            case let .book(work): [work]
            case let .series(_, _, chapters): chapters
            }
        }
    }

    enum Layout: String { case grid, list }

    enum Sort: String, CaseIterable {
        case recent, title, author, progress

        var label: String {
            switch self {
            case .recent: "Recent"
            case .title: "Title"
            case .author: "Author"
            case .progress: "Progress"
            }
        }

        /// Which way it runs, at the end of the chosen row.
        func direction(reversed: Bool) -> String {
            switch self {
            case .recent: reversed ? "Oldest ↑" : "Newest ↓"
            case .title, .author: reversed ? "Z–A ↑" : "A–Z ↓"
            case .progress: reversed ? "Least ↑" : "Most ↓"
            }
        }
    }

    // MARK: What is on the shelf

    /// The books you have open, newest first. The deck at the top.
    ///
    /// One card per series, not per chapter. Someone a few chapters
    /// into a weekly manga has several on the go at once, and a deck
    /// of six One Piece cards is the same problem the shelf had, moved
    /// up the screen.
    private var deck: [Work] {
        var seen: Set<String> = []
        return store.recent
            .filter { $0.progress > 0 && $0.progress < 1 }
            .filter { work in
                guard let series = work.seriesKey else { return true }
                return seen.insert(series).inserted
            }
    }

    private var query: String { searchText.trimmingCharacters(in: .whitespaces) }

    /// Someone is looking for something rather than browsing.
    private var looking: Bool { !query.isEmpty || !tags.isEmpty }

    /// Every tag on the shelf with how many books carry it, most first.
    /// A series counts once, however many of its chapters are tagged.
    private var tagCounts: [(tag: String, count: Int)] {
        var counts: [String: Int] = [:]
        for item in folded(store.recent) {
            let tags: Set<String>
            switch item {
            case let .book(work): tags = Set(work.tags ?? [])
            case let .series(_, _, chapters): tags = Set(chapters.flatMap { $0.tags ?? [] })
            }
            for tag in tags { counts[tag, default: 0] += 1 }
        }
        return counts
            .map { (tag: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.tag.localizedCompare($1.tag) == .orderedAscending }
    }

    private var visible: [Work] {
        let matched = store.recent.filter { work in
            let found = query.isEmpty
                || work.title.localizedCaseInsensitiveContains(query)
                || (work.author ?? "").localizedCaseInsensitiveContains(query)
                || (work.seriesTitle ?? "").localizedCaseInsensitiveContains(query)
            let tagged = tags.isEmpty || !tags.isDisjoint(with: work.tags ?? [])
            return found && tagged
        }

        let sorted: [Work]
        switch sort {
        case .recent: sorted = matched
        case .title: sorted = matched.sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
        case .author:
            sorted = matched.sorted {
                ($0.author ?? "").localizedCompare($1.author ?? "") == .orderedAscending
            }
        case .progress: sorted = matched.sorted { $0.progress > $1.progress }
        }
        return sortReversed ? sorted.reversed() : sorted
    }

    /// Works with chapters of the same series folded together.
    ///
    /// A series takes the place of its first chapter, so whatever
    /// order the sort produced is the order the shelf keeps. One Piece
    /// is one tile whether you hold one chapter of it or a thousand,
    /// which is the whole point: a weekly series would otherwise push
    /// everything else off the screen within a month.
    private func folded(_ works: [Work]) -> [ShelfItem] {
        // Gathered in plain arrays, and made into items at the end:
        // adding to a series already inside a `ShelfItem` copies every
        // chapter it holds, and this runs several times a redraw.
        var rows: [(key: String?, name: String, works: [Work])] = []
        var positions: [String: Int] = [:]

        for work in works {
            guard let key = work.seriesKey, let name = work.seriesTitle else {
                rows.append((nil, "", [work]))
                continue
            }
            if let index = positions[key] {
                rows[index].works.append(work)
            } else {
                positions[key] = rows.count
                rows.append((key, name, [work]))
            }
        }
        return rows.map { row in
            guard let key = row.key else { return .book(row.works[0]) }
            return .series(key: key, name: row.name, chapters: row.works)
        }
    }

    /// What the shelf shows under the tabs: the visible books, narrowed
    /// to the collection showing.
    private var shelfItems: [ShelfItem] {
        let items = folded(visible)
        guard let collection = currentCollection else { return items }
        let members = Set(collection.items)
        return items.filter { members.contains($0.id) }
    }

    private var currentCollection: ShelfCollection? {
        collectionID.flatMap { id in store.collections.first { $0.id == id } }
    }

    var body: some View {
        // Once a redraw: each reading of it sorts the whole library.
        let deck = deck
        NavigationStack {
            // Not `.scrollPosition`: its state would live on this view, so
            // each scroll to the top would redraw the whole shelf first,
            // a visible freeze between the tap and the scroll.
            ScrollViewReader { page in
                ScrollView {
                    VStack(alignment: .leading, spacing: 32) {
                        header
                        ChapterCheckNotice(check: $check) { Task { await checkByHand() } }
                        if store.works.isEmpty, !looking,
                           ServerGuideCard.shows(sources: store.sources, waiting: !store.accessRequests.isEmpty, closed: guideClosed)
                        {
                            ServerGuideCard()
                                .frame(maxWidth: Token.Width.column)
                        }
                        if !deck.isEmpty {
                            if looking { CompactReadingNow(context: context(for: deck)) } else { readingNow(deck) }
                        }
                        if looking { results } else { shelf.padding(.top, deck.isEmpty ? 0 : 12) }
                    }
                    .pageColumn()
                    .id(Self.top)
                }
                .onChange(of: adder.added, initial: true) { _, book in
                    if let book { show(added: book, in: page) }
                }
                .onChange(of: adder.toShow, initial: true) { _, book in
                    if let book { showPage(of: book) }
                }
                .overlay(alignment: .top) {
                    FloatingSearch(chrome: searchChrome) {
                        withAnimation(.snappy) { page.scrollTo(Self.top, anchor: .top) }
                        searching = true
                    } filter: {
                        SortFilterButton(sort: $sort, reversed: $sortReversed, tags: $tags, tagCounts: { tagCounts }, style: .glass)
                    }
                }
            }
            .shelfScreen()
            .dropdownHost()
            .onAppear(perform: placeOnce)
            .menuCommand(.refresh, isEnabled: canCheck && check != .looking) { Task { await checkByHand() } }
            .onChange(of: collectionID) { _, id in lastCollection = id?.uuidString ?? "" }
            .shelfDialog(item: $removing) { target in
                DialogText(
                    title: "Delete \(target.name)?",
                    message: (target.isSeries
                        ? "Every chapter you have is deleted from this Mac. "
                        : "The downloaded copy is deleted from this Mac. ")
                        + (backup?.removedElsewhere(works(in: target)) ?? "") + "You can add it again later."
                )
                DialogButtons(confirm: "Delete", destructive: true) { remove(target) }
            }
            .shelfDialog(item: $unreading) { target in
                DialogText(
                    title: "Mark \(target.name) as unread?",
                    message: target.chapters.count == 1
                        ? "Its chapter goes back to the start."
                        : "All \(target.chapters.count) chapters go back to the start."
                )
                DialogButtons(confirm: "Mark unread", destructive: true) { setFinished(target.chapters, false) }
            }
            .navigationDestination(item: $selected) { work in
                BookPage(work: work)
                    // A page of its own when one book follows another, as from
                    // Finder: it keeps the chapters it has loaded.
                    .id(work.id)
            }
            .navigationDestination(item: $series) { picked in
                SeriesPage(key: picked.key, name: picked.name)
            }
            .shelfSheet(item: $addingTo) { item in
                AddToCollectionSheet(item: item.id, title: item.title)
            }
            .renamesCollection($renaming)
            .changesCover(of: $coverFor)
        }
        .takesDroppedBooks()
        .cover(item: $reading) { ReaderScreen(work: $0) }
        #if DEBUG
        .task { reading = await LaunchOptions.openBook(in: store, clubs: clubs) }
        #endif
        // The header's icons are for this visit: the next one opens in
        // the view Settings › Appearance picks.
        .onDisappear { readingNowStyle = nil }
        .tint(Token.accent)
    }

    /// The tab Settings › Collections asked for: the one last open, All,
    /// or a particular collection. A collection that has since gone
    /// leaves the shelf on All.
    private func placeOnce() {
        guard !placed else { return }
        placed = true
        let wanted: String
        switch openOn {
        case "all": wanted = ""
        case "last": wanted = lastCollection
        default: wanted = openOn
        }
        collectionID = store.collections.first { $0.id.uuidString == wanted }?.id
    }

    /// A book opened from Finder: its own page, from wherever Library was.
    private func showPage(of book: Work.ID) {
        adder.hasShown()
        guard let work = store.work(id: book) else { return }
        series = nil
        // After that page has gone, if one was open.
        Task {
            await Task.yield()
            selected = work
        }
    }

    /// Clears away whatever hides the book just added, and puts the
    /// keyboard on its cover.
    private func show(added book: Work.ID, in page: ScrollViewProxy) {
        adder.added = nil
        selected = nil
        series = nil
        collectionID = nil
        searchText = ""
        tags = []
        let item = ShelfItem.id(ofBook: book)
        Task {
            // After the grid has drawn it.
            await Task.yield()
            withAnimation(.snappy) { page.scrollTo(item, anchor: .center) }
            focusedItem = item
        }
    }

    // MARK: Search and sorting

    private var header: some View {
        ScreenHeader(title: "Library") {
            SearchField(
                prompt: "Search titles and authors",
                text: $searchText,
                focus: $searching,
                filtersAreOn: !tags.isEmpty,
                clear: { withAnimation(.snappy) { tags.removeAll() } }
            )
            .hidesIntoFloatingSearch(searchChrome)

            SortFilterButton(sort: $sort, reversed: $sortReversed, tags: $tags, tagCounts: { tagCounts })
            RoundButton(systemImage: "tray.and.arrow.up", label: "Add books", size: Token.touchTarget, shortcut: "⌘O") {
                adder.isChoosing = true
            }
        }
    }

    /// Whether any series here can grow: its chapters come from a server.
    private var canCheck: Bool { store.works.contains { $0.isStreamed && $0.seriesTitle != nil } }

    private func checkByHand() async {
        guard check != .looking else { return }
        withAnimation(.snappy) { check = .looking }
        let found = await follows.checkShelf()
        withAnimation(.snappy) { check = found }
    }

    // MARK: Reading now

    private func context(for deck: [Work]) -> ReadingNowContext {
        ReadingNowContext(
            deck: deck,
            groups: { groupBadges ? groupsReading($0) : [] },
            open: { reading = $0 }
        )
    }

    /// What you are reading, as a stack or a grid: the one Settings ›
    /// Appearance picks, until an icon in its header says otherwise.
    private func readingNow(_ deck: [Work]) -> some View {
        ReadingNowSection(context: context(for: deck), style: Binding(
            get: { readingNowStyle ?? readingNowStart },
            set: { readingNowStyle = $0 }
        ))
    }

    // MARK: The shelf

    private var shelf: some View {
        let shelfItems = shelfItems
        return VStack(alignment: .leading, spacing: 20) {
            if store.collections.isEmpty {
                SectionLabel("All books · \(shelfItems.count)")
                    .padding(.bottom, -10)
            } else {
                collectionTabs
            }

            if store.works.isEmpty {
                noBooks
            } else if shelfItems.isEmpty {
                EmptyHint(title: emptyTitle, message: emptyMessage)
            } else {
                books(shelfItems)
            }
        }
    }

    private var noBooks: some View {
        VStack(spacing: 12) {
            EmptyHint(
                title: "No books yet",
                message: store.sources.isEmpty
                    ? "Add books from your Mac, or connect a server in Discover."
                    : "Find a book in Discover, or add your own from your Mac."
            )
            .padding(.bottom, -20)
            HStack(spacing: 12) {
                Button("Add books") { adder.isChoosing = true }
                    .buttonStyle(.shelf(.primary, fullWidth: false))
                Button("Discover") { NotificationCenter.default.post(name: .showDiscover, object: nil) }
                    .buttonStyle(.shelf(.secondary, fullWidth: false))
            }
        }
        .frame(maxWidth: Token.Width.flow)
        .frame(maxWidth: .infinity)
    }

    private var emptyTitle: String {
        if let collection = currentCollection { return "Nothing in \(collection.name) yet" }
        return "Nothing here yet"
    }

    private var emptyMessage: String {
        "To add a book, click ··· under its cover."
    }

    /// Covers or rows, as Settings › Appearance has it.
    @ViewBuilder
    private func books(_ items: [ShelfItem]) -> some View {
        if layout == .grid {
            grid(items)
        } else {
            VStack(spacing: 0) {
                ForEach(items) { item in
                    row(item)
                }
            }
        }
    }

    /// The design's collection tabs: All, then each collection with its
    /// count, the one showing underlined in ink.
    private var collectionTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 24) {
                tab(name: "All", count: folded(store.recent).count, on: collectionID == nil) { collectionID = nil }
                ForEach(store.collections) { collection in
                    tab(name: collection.name, count: collection.items.count, on: collectionID == collection.id) {
                        collectionID = collection.id
                    }
                    .rightClickMenu(actions(for: collection))
                    .accessibilityMenu(actions(for: collection))
                }
            }
        }
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func actions(for collection: ShelfCollection) -> [DropdownAction] {
        [
            DropdownAction(label: "Rename", systemImage: "pencil") { renaming = collection },
            DropdownAction(label: "Delete collection", systemImage: "trash", destructive: true) {
                if collectionID == collection.id { collectionID = nil }
                store.removeCollection(collection.id)
            },
        ]
    }

    private func tab(name: String, count: Int, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(name)
                    .font(Token.sans(14, on ? 540 : 400))
                    .foregroundStyle(on ? Token.text : Token.textMuted)
                Text("\(count)")
                    .font(Token.sans(14, 400))
                    .foregroundStyle(Token.textMuted)
            }
            .padding(.top, 8)
            .padding(.bottom, 10)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(on ? Token.text : .clear)
                    .frame(height: 1.5)
            }
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(HoverFillButtonStyle(overhang: 8))
        .accessibilityLabel("\(name), \(count) \(count == 1 ? "book" : "books")")
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }

    private func grid(_ items: [ShelfItem]) -> some View {
        CoverGrid(size: coverSize) {
            ForEach(items) { item in
                tile(item)
            }
        }
    }

    /// One cover in the grid, and under it the title, a word or a bar
    /// for progress, the groups reading it and the "…" menu.
    private func tile(_ item: ShelfItem) -> some View {
        let cover = item.artwork
        let actions = actions(for: item)
        return VStack(alignment: .leading, spacing: 8) {
            Button { open(item) } label: {
                CoverTile(
                    title: item.title,
                    kindLabel: cover.kind.label,
                    author: cover.author,
                    artworkURL: cover.displayCoverURL,
                    seed: coverSeed(item.title),
                    badged: isBadged(item.lead)
                )
                .overlay(alignment: .bottomLeading) { marks(item.lead, size: 20) }
            }
            .buttonStyle(.cover)
            .focused($focusedItem, equals: item.id)
            .accessibilityLabel(accessibilityName(item))
            .accessibilityMenu(actions)

            if showTitles {
                Text(item.title)
                    .textStyle(.caption)
                    .foregroundStyle(Token.text)
                    .lineLimit(1)
                    .help(item.title)
                    .accessibilityHidden(true)
            }

            HStack(spacing: progressBar ? 6 : 8) {
                progress(item)
                    .accessibilityHidden(true)
                moreMenu(item, actions)
            }
            .frame(height: 16)
            .padding(.top, showTitles ? -4 : 0)
        }
        .contentShape(Rectangle())
        .rightClickMenu(actions, style: .cover)
    }

    /// How far in, in words, with a bar before them when Settings ›
    /// Appearance asks for one: full and "Done" once finished.
    @ViewBuilder
    private func progress(_ item: ShelfItem) -> some View {
        if progressBar {
            ProgressTrack(fraction: fraction(item), height: 4)
                .accessibilityHidden(true)
        }
        Text(progressLabel(item))
            .font(Token.sans(12, 400))
            .foregroundStyle(Token.textMuted)
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
        if !progressBar { Spacer(minLength: 0) }
    }

    /// Whether the groups' marks sit on this cover, so a drawn cover's
    /// title moves up clear of them.
    private func isBadged(_ work: Work) -> Bool {
        groupBadges && !groupsReading(work).isEmpty
    }

    /// The groups reading this edition, marked on its cover: 24 points
    /// on a Reading now card, 20 under a shelf cover.
    @ViewBuilder
    private func marks(_ work: Work, size: CGFloat) -> some View {
        let groups = groupsReading(work)
        if groupBadges, !groups.isEmpty {
            GroupMarks(groups: groups, size: size)
                .padding(6)
        }
    }

    /// A book in a list, when Settings › Appearance asks for one. A
    /// cover this small has no room for the groups' marks, so they sit
    /// beside the progress instead.
    private func row(_ item: ShelfItem) -> some View {
        let cover = item.artwork
        let actions = actions(for: item)
        return HStack(spacing: 14) {
            Button { open(item) } label: {
                HStack(spacing: 14) {
                    CoverTile(
                        title: item.title,
                        kindLabel: cover.kind.label,
                        author: cover.author,
                        artworkURL: cover.displayCoverURL,
                        seed: coverSeed(item.title)
                    )
                    .frame(width: 36, height: 54)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .textStyle(.headline)
                            .foregroundStyle(Token.text)
                            .lineLimit(1)
                        if let byline = item.byline {
                            Text(byline)
                                .textStyle(.subhead)
                                .foregroundStyle(Token.textMuted)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    let groups = groupsReading(item.lead)
                    if groupBadges, !groups.isEmpty {
                        GroupMarks(groups: groups, size: 20, rim: Token.background)
                    }
                    Text(progressLabel(item))
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .monospacedDigit()
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .focused($focusedItem, equals: item.id)
            .accessibilityLabel(accessibilityName(item))
            .accessibilityMenu(actions)

            moreMenu(item, actions)
        }
        .overlay(alignment: .bottom) { Hairline() }
        .rightClickMenu(actions, style: .cover)
    }

    /// What a search or the tags found, across the whole shelf. The
    /// design drops the collection tabs here and shows the answers as
    /// the shelf shows books, under the tags in play.
    private var results: some View {
        let items = folded(visible)
        return VStack(alignment: .leading, spacing: 20) {
            if !tags.isEmpty { AppliedTags(tags: $tags) }
            if items.isEmpty {
                if query.isEmpty {
                    EmptyHint(
                        title: "No books with \(tags.count == 1 ? "that tag" : "those tags")",
                        message: "Tag books from their page, or take a tag off."
                    )
                } else {
                    EmptyHint(
                        title: "No books match",
                        message: "Nothing in your library has “\(query)” in its title or author."
                    )
                }
            } else {
                books(items)
            }
        }
    }

    // MARK: The "…" menu

    /// Finished or not, collections, the cover, and Delete, each with
    /// its icon at the row's end, as the design draws the card. On a
    /// series, finished and unread mean every chapter; the card is too
    /// narrow to say "series" as well, and unread asks first.
    private func actions(for item: ShelfItem) -> [DropdownAction] {
        var actions: [DropdownAction] = []
        let removal: Removal
        switch item {
        case let .series(key, name, chapters):
            if chapters.allSatisfy({ $0.progress >= 1 }) {
                actions.append(DropdownAction(label: "Mark as unread", systemImage: "arrow.counterclockwise") {
                    unreading = (key, name, chapters)
                })
            } else {
                actions.append(DropdownAction(label: "Mark as finished", systemImage: "checkmark") {
                    setFinished(chapters, true)
                })
            }
            removal = Removal(name: name, work: nil, seriesKey: key)
        case let .book(work):
            if work.progress >= 1 {
                actions.append(DropdownAction(label: "Mark as unread", systemImage: "arrow.counterclockwise") {
                    setFinished([work], false)
                })
            } else {
                actions.append(DropdownAction(label: "Mark as finished", systemImage: "checkmark") {
                    setFinished([work], true)
                })
            }
            removal = Removal(name: work.title, work: work, seriesKey: nil)
        }
        actions.append(DropdownAction(label: "Add to collection", systemImage: "plus") { addingTo = item })
        actions.append(DropdownAction(label: "Change cover", systemImage: "photo") { coverFor = item.artwork.id })
        if item.artwork.customCover != nil {
            actions.append(DropdownAction(label: "Use the original cover", systemImage: "arrow.uturn.backward") {
                store.setCover(nil, for: item.artwork.id)
            })
        }
        actions.append(DropdownAction(label: "Delete", systemImage: "trash", destructive: true) { removing = removal })
        return actions
    }

    /// Hidden from VoiceOver, which has the same actions on the cover.
    private func moreMenu(_ item: ShelfItem, _ actions: [DropdownAction]) -> some View {
        DropdownMenuButton(title: "Options for \(item.title)", actions: actions, style: .cover)
            .accessibilityHidden(true)
    }

    // MARK: Doing things

    private func open(_ item: ShelfItem) {
        switch item {
        case let .book(work): selected = work
        case let .series(key, name, _): series = SeriesSelection(key: key, name: name)
        }
    }

    /// Every chapter at once, and each group reading one of them hears.
    private func setFinished(_ works: [Work], _ finished: Bool) {
        store.setFinished(finished, for: works.map(\.id))
        // A series' chapters share one ref: tell each group once.
        for ref in Set(works.compactMap(\.sourceRef)) {
            clubs.shareProgress(sourceRef: ref)
        }
    }

    private func works(in target: Removal) -> [Work] {
        target.work.map { [$0] } ?? store.works.filter { $0.seriesKey == target.seriesKey }
    }

    private func remove(_ target: Removal) {
        if let key = target.seriesKey {
            store.removeSeries(key: key)
        } else if let work = target.work {
            store.remove(work)
        }
    }

    // MARK: Words for progress

    /// A series speaks for all its chapters, not the newest one: the
    /// newest is usually unread, and "New" on a series you are halfway
    /// through is wrong. Partway, it counts chapters finished.
    private func progressLabel(_ item: ShelfItem) -> String {
        guard case let .series(_, _, chapters) = item, chapters.count > 1 else { return progressLabel(item.lead) }
        let finished = chapters.filter { $0.progress >= 1 }.count
        if finished == chapters.count { return "Done" }
        if finished == 0, !chapters.contains(where: { $0.progress > 0 }) { return "New" }
        // Never 0% once started, which would read as not begun.
        return "\(max(Int(fraction(item) * 100), 1))%"
    }

    /// How far in, 0 to 1. For a series, how much of the chapters you
    /// hold is read, counting the one you are partway through.
    private func fraction(_ item: ShelfItem) -> Double {
        let works = item.works
        return works.reduce(0) { $0 + min(max($1.progress, 0), 1) } / Double(works.count)
    }

    /// "New", "Done", or how far in, as a percentage, reading alone or
    /// with groups.
    private func progressLabel(_ work: Work) -> String {
        if work.progress <= 0 { return "New" }
        if work.progress >= 1 { return "Done" }
        return percent(work)
    }

    private func percent(_ work: Work) -> String {
        "\(Int(work.progress * 100))%"
    }

    /// The title, its author, how far in you are, and who reads it with you.
    private func accessibilityName(_ item: ShelfItem) -> String {
        let groups = groupsReading(item.lead).map(\.clubName)
        let readWith = groups.isEmpty ? nil : "with \(groups.formatted())"
        return [item.title, item.byline, progressLabel(item), readWith].compactMap(\.self).joined(separator: ", ")
    }

    // MARK: Groups

    /// The groups reading this exact edition. Matched on the source ref
    /// rather than the title, because title is not identity: two
    /// sources can carry the same novel in different translations, and
    /// a group's conversation only lines up with the one it named.
    private func groupsReading(_ work: Work) -> [Membership] {
        guard social, let ref = work.sourceRef else { return [] }
        return clubs.memberships(forSourceRef: ref)
    }
}

/// The round button beside the shelf's search: sort, and narrow to tags.
/// A dot on it says a tag filter is on.
private struct SortFilterButton: View {
    enum Style { case wash, glass }

    @Binding var sort: LibraryView.Sort
    @Binding var reversed: Bool
    @Binding var tags: Set<String>
    /// Asked for when the card opens: counting goes through every book.
    let tagCounts: () -> [(tag: String, count: Int)]
    var style: Style = .wash

    @Environment(DropdownCenter.self) private var center: DropdownCenter?
    @State private var id = UUID()

    var body: some View {
        Button {
            guard let center else { return }
            if center.request?.id == id {
                center.close()
            } else {
                openMain()
            }
        } label: {
            glyph
                .overlay(alignment: .topTrailing) {
                    if !tags.isEmpty {
                        Circle()
                            .fill(Token.danger)
                            .frame(width: 7, height: 7)
                            .padding(.top, 9)
                            .padding(.trailing, 9)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.drawn(in: Circle()))
        .anchorPreference(key: DropdownAnchors.self, value: .bounds) { [id: $0] }
        .help("Sort and filter")
        .accessibilityLabel("Sort and filter")
        .accessibilityValue(tags.isEmpty ? "By \(sort.label)" : "By \(sort.label), \(tags.count) tags")
    }

    @ViewBuilder
    private var glyph: some View {
        switch style {
        case .wash: RoundGlyph(systemImage: "line.3.horizontal.decrease", size: 44)
        case .glass: RoundGlyph(systemImage: "line.3.horizontal.decrease", style: .glass, size: Token.touchTarget)
        }
    }

    /// SORT BY and the sorts, then the tags. Choosing the sort already
    /// chosen turns it round.
    private func openMain() {
        let sorts = LibraryView.Sort.allCases
        var labels = ["SORT BY"] + sorts.map(\.label)
        let chosen = sorts.firstIndex(of: sort).map { $0 + 1 }
        var details: [Int: String] = [:]
        if let chosen { details[chosen] = sort.direction(reversed: reversed) }
        var dividers: Set<Int> = []
        var destructive: Set<Int> = []
        var keepsOpen: Set<Int> = []
        let tagsRow = labels.count
        if !tagCounts().isEmpty {
            dividers.insert(tagsRow)
            labels.append("Tags")
            details[tagsRow] = (tags.isEmpty ? "All" : "\(tags.count)") + " ›"
            keepsOpen.insert(tagsRow)
            if !tags.isEmpty {
                destructive.insert(labels.count)
                labels.append("Clear tags")
            }
        }
        center?.open(DropdownCenter.Request(
            id: id,
            labels: labels,
            selected: chosen,
            destructive: destructive,
            details: details,
            headers: [0],
            dividers: dividers,
            keepsOpen: keepsOpen
        ) { index in
            if index >= 1, index <= sorts.count {
                let picked = sorts[index - 1]
                if picked == sort {
                    reversed.toggle()
                } else {
                    sort = picked
                    reversed = false
                }
            } else if index == tagsRow {
                openTags(tags)
            } else {
                tags.removeAll()
            }
        })
    }

    /// "‹ Tags", which goes back, then every tag on the shelf with how
    /// many books carry it, washed when the shelf is narrowed to it.
    /// The card stays open to choose several.
    private func openTags(_ current: Set<String>) {
        let tagCounts = tagCounts()
        let labels = ["‹ Tags"] + tagCounts.map(\.tag)
        var details: [Int: String] = [:]
        for (index, entry) in tagCounts.enumerated() { details[index + 1] = "\(entry.count)" }
        let chosen = Set(tagCounts.indices.filter { current.contains(tagCounts[$0].tag) }.map { $0 + 1 })
        center?.open(DropdownCenter.Request(
            id: id,
            labels: labels,
            selected: nil,
            details: details,
            highlighted: chosen.union([0]),
            dividers: [1],
            keepsOpen: Set(labels.indices)
        ) { index in
            guard index > 0 else {
                openMain()
                return
            }
            var next = current
            let tag = tagCounts[index - 1].tag
            if next.contains(tag) { next.remove(tag) } else { next.insert(tag) }
            tags = next
            openTags(next)
        })
    }
}
