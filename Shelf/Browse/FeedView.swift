import SwiftUI

/// One OPDS feed, as a page: its folders, then its books and series.
/// A folder pushes another of these; a book opens its book page; a
/// series opens the series page, which lists its chapters.
///
/// A feed that turns out to be exactly one series (a manga's own feed
/// on the server) is shown as that series' page rather than a list with
/// one row in it.
struct FeedView: View {
    @Environment(LibraryStore.self) private var store

    let source: CatalogSource
    let url: URL
    let title: String

    @State private var feed: OPDSFeed?
    @State private var error: String?
    @State private var loading = true
    @State private var searchText = ""
    @State private var searchTask: Task<Void, Never>?
    @State private var chosen: OPDSEntry?
    @State private var catalogs = CatalogSearch()

    @State private var page = 1
    @State private var loadingMore = false
    @State private var exhausted = false

    /// Where the next page of this feed is, if there is one.
    ///
    /// Two ways, because catalogs disagree. A well-behaved OPDS feed
    /// links `rel="next"` and this just follows it. Suwayomi's browse
    /// feed does not: it takes a `pageNumber` and advertises nothing,
    /// so the only honest way to find out whether there is more is to
    /// ask for the next one and see. Without this the app showed the
    /// first page of a source and quietly implied that was the lot —
    /// eleven titles for a publisher's own app is the truth, but for a
    /// general catalog it is the first twenty of thousands.
    private var nextPage: URL? {
        if let advertised = feed?.nextPageURL { return advertised }
        guard
            url.pathComponents.contains("explore"),
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        var items = (parts.queryItems ?? []).filter { $0.name != "pageNumber" }
        items.append(URLQueryItem(name: "pageNumber", value: String(page + 1)))
        parts.queryItems = items
        return parts.url
    }

    private var client: OPDSClient { OPDSClient(source: source) }

    /// Everything openable on this screen.
    private var rows: [OPDSEntry] { feed?.readable ?? [] }

    /// The feed's rows collapsed into titles.
    ///
    /// A catalog answers with files, and a manga is hundreds of them.
    /// "All books by title" reporting four hundred and thirty-two
    /// books, nearly all of them chapters of a handful of series, is
    /// the catalog's own count being passed on as if it were a count of
    /// books. Same grouping as Discover, for the same reason.
    private var findings: [CatalogFinding] {
        CatalogFinding.group(rows, from: source)
    }

    /// The one series this feed is, when it is nothing else.
    private var soleSeries: CatalogFinding? {
        guard let feed, feed.navigation.isEmpty, searchText.isEmpty,
              findings.count == 1, findings[0].isSeries
        else { return nil }
        return findings[0]
    }

    var body: some View {
        if let series = soleSeries, let key = series.lead.seriesKey {
            SeriesPage(key: key, name: series.title, source: source, feed: url)
        } else {
            page(for: feed)
        }
    }

    private func page(for feed: OPDSFeed?) -> some View {
        ShelfPage(title: title, spacing: 28, width: Token.Width.page) {
            SearchField(prompt: "Search \(source.name)", text: $searchText)

            if let error {
                Notice(text: error, actionTitle: "Try again") { Task { await load(url) } }
                    .frame(maxWidth: Token.Width.column)
            }

            if let feed {
                if !feed.navigation.isEmpty {
                    PageSection(title: "Folders") {
                        // Lazy, because a row can look inside its folder
                        // to count it, and a catalog's authors can be
                        // hundreds of folders.
                        LazyVStack(spacing: 0) {
                            ForEach(feed.navigation) { entry in
                                folderRow(entry)
                            }
                        }
                    }
                    .frame(maxWidth: Token.Width.column)
                }

                if !findings.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("\(searchText.isEmpty ? "Books" : "Found") · \(findings.count.formatted())")
                        let holdings = ShelfHoldings(store)
                        CoverGrid {
                            ForEach(findings) { finding in
                                tile(finding, isHeld: holdings.holds(finding))
                            }
                        }
                    }
                }

                if nextPage != nil, !exhausted, !feed.entries.isEmpty {
                    if loadingMore {
                        LoadingLine(text: "Loading more…")
                    } else {
                        TextLink("Show more") { Task { await loadMore() } }
                    }
                }

                if feed.navigation.isEmpty, rows.isEmpty, error == nil, !loading {
                    EmptyHint(
                        title: searchText.isEmpty ? "Nothing here" : "Nothing found",
                        message: searchText.isEmpty
                            ? "This folder is empty."
                            : "Nothing in \(source.name) matches “\(searchText)”."
                    )
                }
            } else if loading {
                LoadingLine(text: "Loading books…")
            }
        }
        .navigationDestination(item: $chosen) { entry in
            BookPage(entry: entry, from: source)
        }
        .onChange(of: searchText) { _, query in
            searchTask?.cancel()
            searchTask = Task {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                await runSearch(query)
            }
        }
        .task { if self.feed == nil { await load(url) } }
    }

    // MARK: Folders and books

    /// A folder of the catalog: "By author", "Recently added".
    @ViewBuilder
    private func folderRow(_ entry: OPDSEntry) -> some View {
        if let link = entry.subsectionLink {
            // `type=entry` is one publication served on its own, not a
            // feed. Following it as a feed is how a chapter ends up as
            // a list with one row in it — or, when the chapter is
            // streamed and so has no acquisition link, an empty screen.
            if link.isEntryDocument {
                Button {
                    Task { await openEntry(at: link.href) }
                } label: {
                    FolderLabel(entry: entry, client: client)
                }
                .buttonStyle(.row)
            } else {
                NavigationLink {
                    FeedView(source: source, url: link.href, title: entry.title)
                } label: {
                    FolderLabel(entry: entry, client: client)
                }
                .buttonStyle(.row)
            }
        }
    }

    /// One title. A series opens its page of chapters; a book opens its
    /// book page.
    private func tile(_ finding: CatalogFinding, isHeld: Bool) -> some View {
        CatalogTile(finding: finding, isHeld: isHeld) {
            if finding.isSeries, let key = finding.lead.seriesKey {
                SeriesPage(key: key, name: finding.title, source: source, feed: url)
            } else {
                BookPage(entry: finding.lead, from: source)
            }
        }
    }

    // MARK: Loading

    /// Fetches an entry document and opens it, rather than browsing to
    /// it. One click, because there is only ever one thing in there.
    private func openEntry(at url: URL) async {
        guard let entry = try? await client.feed(at: url).entries.first else {
            error = "Couldn’t open this. Try again."
            return
        }
        chosen = entry
    }

    private func load(_ target: URL) async {
        loading = true
        error = nil
        page = 1
        exhausted = false
        do {
            feed = try await client.feed(at: target)
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
        guard error == nil else { return }
        await completeGrouping()
    }

    /// Reads on while reading on is still collapsing the feed.
    ///
    /// A catalog serves fifty rows at a time, and grouping only sees
    /// the rows it has. On this server page one of "All books by title"
    /// is one novel and forty-nine chapters of Dandadan — two rows and
    /// a Show more button, which is right and reads as broken.
    ///
    /// So the condition is the collapse itself: keep paging while the
    /// rows gathered are several times the titles they amount to. A
    /// catalog of distinct books fails that on page one and is left
    /// alone, which is what keeps this from walking somebody's fifty
    /// thousand titles on open.
    private func completeGrouping() async {
        for _ in 0 ..< 40 {
            let gathered = rows.count
            let titles = findings.count
            guard nextPage != nil, !exhausted, titles > 0, gathered >= titles * 4 else { return }
            await loadMore()
        }
    }

    /// Appends the next page rather than replacing what is on screen.
    ///
    /// A page that brings nothing new is how this knows it has reached
    /// the end, because the feed will not say. Suwayomi answers a page
    /// past the last one with the same page again rather than an empty
    /// one, so "no new ids" is the only reliable stop — counting
    /// entries would loop forever.
    private func loadMore() async {
        guard let target = nextPage, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }

        do {
            let more = try await client.feed(at: target)
            let known = Set(feed?.entries.map(\.id) ?? [])
            let fresh = more.entries.filter { !known.contains($0.id) }

            if fresh.isEmpty {
                exhausted = true
            } else {
                feed?.entries.append(contentsOf: fresh)
                // The links too, or `next` stays the one page one gave
                // and every further click of Show more re-reads page two
                // and calls the feed exhausted.
                feed?.links = more.links
                page += 1
            }
        } catch {
            self.error = error.localizedDescription
            exhausted = true
        }
    }

    private func runSearch(_ query: String) async {
        guard !query.isEmpty else {
            await load(url)
            return
        }
        // A sub-feed's own template first, since it may search just this
        // folder. Otherwise the catalog's, which CatalogSearch finds in
        // either form, a direct link or a description document (what
        // Suwayomi and Gutenberg publish), the same way Discover does.
        var template = feed?.searchURL(for: query)
        if template == nil {
            await catalogs.resolve(source)
            template = catalogs.searchURL(query, in: source)
        }
        guard let searchURL = template else {
            error = "You can’t search \(source.name), but you can browse it."
            return
        }
        await load(searchURL)
    }
}

/// A folder's row: its name, and what is in it.
private struct FolderLabel: View {
    let entry: OPDSEntry
    let client: OPDSClient

    @State private var found: String?

    private var count: FolderCount? { FolderCount(entry.summary) }

    /// The catalog's line, or a count that does not call chapters
    /// books. A space while that is being worked out, so the rows
    /// below do not move when it arrives.
    private var detail: String? {
        guard let count else { return entry.summary }
        return count.known ?? found ?? " "
    }

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .textStyle(.body)
                    .foregroundStyle(Token.text)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Token.textMuted)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) { Hairline() }
        .task {
            guard found == nil, let count, count.known == nil,
                  let link = entry.subsectionLink, !link.isEntryDocument
            else { return }
            found = await count.look(inside: link.href, client: client)
        }
    }
}

/// A placeholder colour that survives relaunching.
///
/// `hashValue` does not: Swift seeds its hasher per process, so a row
/// with no cover came back a different colour every launch.
func coverSeed(_ text: String) -> Int {
    text.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFF }
}
