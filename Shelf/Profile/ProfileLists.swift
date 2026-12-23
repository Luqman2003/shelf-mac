import SwiftUI

// The two lists the Profile's counts open: Completed and the Backlog.
// Each is a grid of covers.

/// The header Completed and Backlog share: back, then the title with
/// its count, and what goes across from them.
private struct ProfileListHeader<Trailing: View>: View {
    let title: String
    let count: Int
    @ViewBuilder var trailing: Trailing

    var body: some View {
        PageHeader { EmptyView() }

        HStack(alignment: .bottom, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                ScreenTitle(title)
                Text(count == 1 ? "1 book" : "\(count) books")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
    }
}

// MARK: - Completed

/// Completed: every title you have finished, newest first, with your
/// stars, or Rate where there are none yet.
struct CompletedView: View {
    @Environment(LibraryStore.self) private var store
    @State private var reviewing: ProfileTitle?

    var body: some View {
        let all = ProfileTitle.all(in: store).filter(\.finished).sorted { $0.lastActivity > $1.lastActivity }
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ProfileListHeader(title: "Completed", count: all.count) { EmptyView() }

                if all.isEmpty {
                    EmptyHint(
                        title: "Nothing finished yet",
                        message: "Books you finish show up here, with what you thought of them."
                    )
                } else {
                    Text("Your books")
                        .textStyle(.subhead)
                        .foregroundStyle(Token.text)
                    CoverGrid {
                        ForEach(all) { title in cell(title) }
                    }
                }
            }
            .pageColumn()
        }
        .shelfScreen()
        .dropdownHost()
        .cover(item: $reviewing) { ReviewEditor(title: $0) }
    }

    private func cell(_ title: ProfileTitle) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            NavigationLink { page(title) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    ProfileCover(title: title)
                        .coverLift()
                        .coverMenu("Options for \(title.name)", actions(for: title))
                    Text(title.name)
                        .font(Token.sans(12, 540))
                        .foregroundStyle(Token.text)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.coverRadius)))
            .help(title.name)
            stars(title)
        }
    }

    /// Your stars, which open your review; or Rate, centred under the
    /// cover.
    @ViewBuilder
    private func stars(_ title: ProfileTitle) -> some View {
        if let rating = title.rating, rating > 0 {
            Button { reviewing = title } label: {
                StarGlyphs(rating: rating, size: 12)
                    .frame(minHeight: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.icon)
            .help("Change your rating and review")
            .accessibilityLabel("Your rating, \(StarGlyphs.spoken(rating))")
            .accessibilityHint("Change your rating and review")
        } else {
            HeaderPill("Rate", fontSize: 12) { reviewing = title }
                // Keeps its full target without pushing the grid
                // apart: the pill itself is 36 tall.
                .padding(.vertical, -4)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Rate \(title.name)")
        }
    }

    private func actions(for title: ProfileTitle) -> [DropdownAction] {
        [DropdownAction(label: (title.rating ?? 0) == 0 ? "Rate and review" : "Change your review", systemImage: "star") {
            reviewing = title
        }]
    }

    @ViewBuilder
    private func page(_ title: ProfileTitle) -> some View {
        if case let .series(key) = title.kind {
            SeriesPage(key: key, name: title.name)
        } else {
            BookPage(work: title.artwork)
        }
    }
}

/// A title's cover on Completed.
private struct ProfileCover: View {
    let title: ProfileTitle

    var body: some View {
        CoverTile(
            title: title.name,
            kindLabel: title.isSeries ? "Series" : title.artwork.kind.label,
            author: title.author,
            artworkURL: title.artwork.displayCoverURL,
            seed: coverSeed(title.name)
        )
    }
}

// MARK: - Backlog

/// The Backlog: titles you mean to read, kept from your sources'
/// catalogs, and the search that adds them.
///
/// A title leaves the Backlog once you have finished it on your shelf.
/// Getting it does not take it off: a book downloaded and not yet read
/// is still waiting.
struct BacklogView: View {
    @Environment(LibraryStore.self) private var store

    @State private var query = ""
    @FocusState private var typing: Bool
    @State private var catalogs = CatalogSearch()
    @State private var results: [CatalogFinding] = []
    /// The words last searched for, once the search has answered.
    @State private var searched: String?
    @State private var searching = false
    @State private var unsearchable = false
    /// Which sources answered just now, for the dot beside each title.
    @State private var online: [UUID: Bool] = [:]

    private var isSearching: Bool { typing || !query.isEmpty || searched != nil || searching }

    var body: some View {
        let items = store.backlogUnread
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ProfileListHeader(title: "Backlog", count: items.count) {
                    SearchField(
                        prompt: "Search for a book", text: $query, focus: $typing,
                        filtersAreOn: searched != nil, clear: stopSearching, submit: search
                    )
                }

                if isSearching {
                    searchResults
                } else if items.isEmpty {
                    EmptyHint(
                        title: "Your Backlog is empty",
                        message: store.sources.isEmpty
                            ? "Add a server, then save books here to read later."
                            : "Find books you want to read later and save them here.",
                        actionTitle: store.sources.isEmpty ? "Add a server" : nil,
                        action: store.sources.isEmpty ? { NotificationCenter.default.post(name: .showSources, object: nil) } : nil
                    )
                } else {
                    CoverGrid {
                        ForEach(items) { item in cell(item) }
                    }
                }
            }
            .pageColumn()
        }
        .shelfScreen()
        .dropdownHost()
        .task(id: Set(items.map(\.sourceURL))) { await probe(items) }
    }

    // MARK: Searching

    private func stopSearching() {
        query = ""
        results = []
        searched = nil
        typing = false
    }

    @ViewBuilder
    private var searchResults: some View {
        if searching {
            LoadingLine(text: "Searching…")
        } else if let searched {
            if store.sources.isEmpty {
                Notice(text: "Add a server to search for books.", actionTitle: "Add a server") {
                    NotificationCenter.default.post(name: .showSources, object: nil)
                }
            } else if unsearchable {
                Notice(text: "Your servers can’t be searched. You can still browse their books in Discover.")
            } else if results.isEmpty {
                EmptyHint(title: "Nothing found", message: "None of your servers has “\(searched)”.")
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(results) { finding in result(finding) }
                }
            }
        }
    }

    /// Asks every source that can be searched, all at once, adding
    /// each one's titles as it answers, as Discover does.
    private func search() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !searching else { return }
        searching = true
        results = []
        unsearchable = false
        Task {
            defer {
                searching = false
                searched = text
            }
            for source in store.sources {
                await catalogs.resolve(source)
            }
            let searchable = store.sources.filter { catalogs.abilities[$0.id] != .browse }
            unsearchable = searchable.isEmpty && !store.sources.isEmpty
            await withTaskGroup(of: (CatalogSource, [OPDSEntry]?).self) { group in
                for source in searchable {
                    group.addTask {
                        // A source that is down costs the search only
                        // its own results.
                        (source, try? await catalogs.search(text, in: source))
                    }
                }
                for await (source, entries) in group {
                    online[source.id] = entries != nil
                    results.append(contentsOf: CatalogFinding.group(entries ?? [], from: source).prefix(25))
                }
            }
        }
    }

    private func result(_ finding: CatalogFinding) -> some View {
        let item = BacklogItem(
            finding,
            feed: finding.isSeries ? catalogs.searchURL(finding.title, in: finding.source) : nil
        )
        let kept = store.backlogItem(for: finding)
        let read = store.hasFinished(finding.lead, series: finding.series)
        let byline = [item.entry.author, item.entry.year].compactMap { $0 }.joined(separator: " · ")
        return HStack(spacing: 14) {
            link(item) {
                HStack(spacing: 14) {
                    cover(item)
                        .frame(width: 36, height: 54)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title)
                            .textStyle(.headline)
                            .foregroundStyle(Token.text)
                            .lineLimit(2)
                        if !byline.isEmpty {
                            Text(byline)
                                .textStyle(.subhead)
                                .foregroundStyle(Token.textMuted)
                                .lineLimit(1)
                        }
                        SourceLine(name: finding.source.name, online: true, size: 12)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            if read {
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 22))
                    .foregroundStyle(Token.online)
                    .frame(width: 32, height: 32)
                    .accessibilityLabel("Already read")
            } else if let kept {
                RoundButton(systemImage: "checkmark", label: "In your Backlog, remove", style: .filled, size: 32) {
                    store.removeFromBacklog(kept.id)
                }
            } else {
                RoundButton(systemImage: "plus", label: "Add to backlog", size: 32) {
                    store.addToBacklog(item)
                }
            }
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Hairline() }
    }

    // MARK: The Backlog

    private func cell(_ item: BacklogItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            link(item) {
                VStack(alignment: .leading, spacing: 6) {
                    cover(item)
                        .coverLift()
                        .coverMenu("Options for \(item.title)", actions(for: item))
                    Text(item.title)
                        .font(Token.sans(12, 540))
                        .foregroundStyle(Token.text)
                        .lineLimit(1)
                }
            }
            sourceLine(item, size: 11)
        }
    }

    private func sourceLine(_ item: BacklogItem, size: CGFloat) -> some View {
        let source = item.source(in: store.sources)
        return SourceLine(
            name: source?.name ?? item.sourceName,
            online: source.flatMap { online[$0.id] } ?? false,
            size: size
        )
    }

    private func cover(_ item: BacklogItem) -> some View {
        CoverTile(
            title: item.title,
            kindLabel: item.isSeries ? "Series" : item.entry.isComic ? "Manga" : "Book",
            author: item.entry.author,
            artworkURL: item.entry.artworkURL,
            seed: coverSeed(item.title)
        )
    }

    private func actions(for item: BacklogItem) -> [DropdownAction] {
        [DropdownAction(label: "Remove from Backlog", systemImage: "minus.circle", destructive: true) {
            store.removeFromBacklog(item.id)
        }]
    }

    /// Opens the title: the shelf's copy if there is one, else the
    /// catalog's page for it. A title whose source is gone from this
    /// Mac has nowhere to open, so it is only shown; so is a series
    /// kept before the Backlog saved where to list its chapters from.
    @ViewBuilder
    private func link<Label: View>(_ item: BacklogItem, @ViewBuilder label: () -> Label) -> some View {
        let content = label()
        let copies = store.copies(of: item.entry, series: item.series)
        let source = item.source(in: store.sources)
        if let first = copies.first {
            NavigationLink {
                if item.isSeries, let key = first.seriesKey {
                    SeriesPage(key: key, name: item.title)
                } else {
                    BookPage(work: first)
                }
            } label: { content }
            .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.coverRadius)))
        } else if let source, let sub = item.entry.subsectionLink, !item.entry.isPublication {
            NavigationLink {
                FeedView(source: source, url: sub.href, title: item.title)
            } label: { content }
            .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.coverRadius)))
        } else if let source, item.isSeries {
            if let key = item.entry.seriesKey, let feed = item.feed {
                NavigationLink {
                    SeriesPage(key: key, name: item.title, source: source, feed: feed)
                } label: { content }
                .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.coverRadius)))
            } else {
                content
            }
        } else if let source {
            NavigationLink {
                BookPage(entry: item.entry, from: source)
            } label: { content }
            .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.coverRadius)))
        } else {
            content
        }
    }

    /// Whether each source behind the Backlog answers, for its dot.
    private func probe(_ items: [BacklogItem]) async {
        var seen: Set<UUID> = []
        for item in items {
            guard let source = item.source(in: store.sources), seen.insert(source.id).inserted else { continue }
            online[source.id] = (try? await OPDSClient(source: source).feed()) != nil
        }
    }
}

/// Where a title is from: a dot that is green when the source answers,
/// and its name.
private struct SourceLine: View {
    let name: String
    let online: Bool
    var size: CGFloat = 11

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(online ? Token.online : Token.textMuted)
                .frame(width: 7, height: 7)
            Text(name)
                .font(Token.sans(size, 340))
                .foregroundStyle(Token.text)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(online ? "From \(name)" : "From \(name), not answering")
    }
}
