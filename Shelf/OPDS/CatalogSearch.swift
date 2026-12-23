import Foundation

/// What a catalog can do when you ask it for something by name.
///
/// A source lands in one because of what its own feed advertises, never
/// because of which server software it is.
enum CatalogAbility: Equatable {
    /// Can search what it holds — standard OPDS, via the OpenSearch
    /// description every well-behaved catalog links from its root.
    case search
    /// Can only be walked.
    case browse

    var label: String {
        switch self {
        case .search: "Search your servers"
        case .browse: "Browse only"
        }
    }
}

/// One result from a catalog that already holds the book.
struct CatalogHit: Identifiable, Hashable {
    let source: CatalogSource
    let entry: OPDSEntry

    var id: String { "\(source.id.uuidString)#\(entry.id)" }
}

/// One *title* a catalog holds, however many files that turns out to be.
///
/// A catalog answers a search with files, and a manga is hundreds of
/// them. Searching for Black Clover and getting four hundred and
/// seventy-eight rows of Black Clover is not a result list — it is one
/// result, reported as if it were the whole library. So chapters of
/// one series collapse into one of these.
///
/// The lead is the lowest-numbered chapter, which is both the cover
/// worth showing and the one that does not change when a new chapter
/// lands.
struct CatalogFinding: Identifiable, Hashable {
    let source: CatalogSource
    let lead: OPDSEntry
    /// The series these files are chapters of, when they are chapters.
    /// Nil for a standalone book, which is its own title.
    let series: String?

    /// A series by the key `group` folds chapters on, not by its name: a
    /// novel and its manga can share a name, and two tiles with one id
    /// leave a hole in a lazy grid.
    var id: String { "\(source.id.uuidString)#\(series == nil ? lead.id : lead.seriesKey ?? lead.id)" }
    var title: String { series ?? lead.title }
    var isSeries: Bool { series != nil }

    /// Groups one catalog's answer into titles, in the order the
    /// catalog ranked them.
    static func group(_ entries: [OPDSEntry], from source: CatalogSource) -> [CatalogFinding] {
        var out: [CatalogFinding] = []
        var at: [String: Int] = [:]
        // A book the catalog lists twice (a page read again, or the kept
        // copy and the fresh one overlapping) is one title. Two with one
        // id left every other cell of Discover's grid empty.
        var books: Set<String> = []

        for entry in entries {
            guard let key = entry.seriesKey, let name = entry.seriesName else {
                if books.insert(entry.id).inserted {
                    out.append(CatalogFinding(source: source, lead: entry, series: nil))
                }
                continue
            }
            guard let index = at[key] else {
                at[key] = out.count
                out.append(CatalogFinding(source: source, lead: entry, series: name))
                continue
            }
            // Keep whichever chapter is earliest, so the row's cover is
            // the series' own rather than whatever the catalog ranked
            // first.
            let held = out[index].lead
            if (entry.seriesIndex ?? .infinity) < (held.seriesIndex ?? .infinity) {
                out[index] = CatalogFinding(source: source, lead: entry, series: name)
            }
        }
        return out
    }
}

/// Searching every catalog this phone knows about.
///
/// Deliberately in the app rather than on the server, which is the one
/// design decision here worth defending.
///
/// Putting this on the server would mean handing the server a copy of
/// every catalog's password — including catalogs it cannot reach at
/// all, like a friend's Kavita on a different tailnet. The phone
/// already holds those credentials, in the Keychain, one per source.
/// Moving secrets to solve a layout problem would be the wrong trade.
@MainActor
@Observable
final class CatalogSearch {
    /// Resolved OpenSearch templates, by source. A present-but-nil
    /// value means "asked, and this catalog has no search" — worth
    /// distinguishing from "not asked yet", or every screen that wants
    /// to know would re-fetch the root feed.
    private var templates: [UUID: String?] = [:]

    /// What each source turned out to be able to do.
    private(set) var abilities: [UUID: CatalogAbility] = [:]

    /// Each catalog's root, asked once. Discover's search and its grid
    /// both start from it the moment the tab opens; kept as the request
    /// rather than its answer, so whichever asks second waits for the
    /// first instead of sending its own.
    private var roots: [UUID: Task<OPDSFeed, Error>] = [:]

    /// A catalog's root feed, shared with everyone else who asks. One
    /// that failed is not kept, so the next ask tries again.
    func root(of source: CatalogSource) async throws -> OPDSFeed {
        let asking = roots[source.id] ?? Task { try await OPDSClient(source: source).feed() }
        roots[source.id] = asking
        do {
            return try await asking.value
        } catch {
            if roots[source.id] == asking { roots[source.id] = nil }
            throw error
        }
    }

    /// Lets the next `root(of:)` ask the catalog again: a pull to
    /// refresh wants today's root, not the one from launch.
    func forgetRoot(of source: CatalogSource) {
        roots[source.id] = nil
    }

    /// Works out what a catalog can do, and remembers it.
    ///
    /// Cheap after the first call. Not persisted: a server that gains
    /// search in an update should be picked up without anyone clearing
    /// anything, and the cost of being wrong for one launch is one
    /// extra request.
    @discardableResult
    func resolve(_ source: CatalogSource) async -> CatalogAbility {
        if let known = abilities[source.id] { return known }

        let template = await resolveTemplate(for: source)
        templates[source.id] = template

        let ability: CatalogAbility = template == nil ? .browse : .search

        abilities[source.id] = ability
        return ability
    }

    /// Searches one catalog for what it already holds.
    ///
    /// Navigation entries are kept, not just publications, and that is
    /// the whole difference between this finding manga and appearing to
    /// find nothing. A catalog of single files answers a search with
    /// things you can download. A catalog of *series* — which is what
    /// Suwayomi is, and Kavita, and any comic server — answers with a
    /// series whose only link is `subsection`, pointing at its
    /// chapters. Filtering to publications threw those away and left a
    /// search that silently returned nothing for every manga on the
    /// server.
    ///
    /// It is also the better answer. A series is not a file; tapping it
    /// should open its chapters, which is what the catalog is offering.
    func search(_ query: String, in source: CatalogSource) async throws -> [OPDSEntry] {
        await resolve(source)
        guard
            let stored = templates[source.id],
            let template = stored,
            let url = Self.expand(template, with: query, relativeTo: source.rootURL)
        else { return [] }

        return try await OPDSClient(source: source).feed(at: url).entries
            .filter { $0.isPublication || $0.subsectionLink != nil }
    }

    /// The address `search` would ask, for a catalog already resolved:
    /// nil before then, or for one that cannot search.
    ///
    /// A series found by a search has no address of its own, only the
    /// files that name it. A search for its name is the nearest thing,
    /// and is what the Backlog keeps so the series page can list its
    /// chapters later.
    func searchURL(_ query: String, in source: CatalogSource) -> URL? {
        guard let stored = templates[source.id], let template = stored else { return nil }
        return Self.expand(template, with: query, relativeTo: source.rootURL)
    }

    // MARK: Finding the template

    /// The OpenSearch template for a catalog, or nil if it has none.
    ///
    /// Two shapes, and both are in the wild on the two catalogs this
    /// project actually runs:
    ///
    /// - OPDShelf links the template **directly**, as a `rel="search"`
    ///   whose type is an OPDS catalog. Use its href as the template.
    /// - Suwayomi links only the **description document**
    ///   (`application/opensearchdescription+xml`), which then holds
    ///   the template in a `<Url>` element. That is the form the
    ///   OpenSearch spec actually calls for, so it is the more common
    ///   one, and a reader that only handled the first would quietly
    ///   decide half the catalogs on earth cannot search.
    private func resolveTemplate(for source: CatalogSource) async -> String? {
        let client = OPDSClient(source: source)
        guard let root = try? await root(of: source) else { return nil }

        // The direct form first: no second request when it is there.
        if let direct = root.searchTemplate { return direct }

        guard
            let descriptor = root.links.first(where: {
                $0.rel == "search" && ($0.type?.contains("opensearchdescription") ?? false)
            })
        else { return nil }

        guard
            let data = try? await client.data(at: descriptor.href),
            let template = OpenSearchDescription.parse(data)
        else { return Self.knownTemplates[source.rootURL.host() ?? ""] }

        // Relative to the descriptor, which is where it was written,
        // not to the catalog root — those differ whenever the
        // description lives in a subdirectory.
        if URL(string: template)?.host != nil { return template }
        return URL(string: template, relativeTo: descriptor.href)?.absoluteString ?? template
    }

    /// Search templates for public catalogs whose description document
    /// is broken. Project Gutenberg's feed links
    /// `/catalog/osd-books.xml`, which answers 404 (checked 16 December
    /// 2026), while the search it would describe works. Without this,
    /// the biggest free catalog there is says it cannot search.
    /// Only used after the advertised description fails, so a fixed
    /// one wins.
    static let knownTemplates: [String: String] = [
        "www.gutenberg.org": "https://www.gutenberg.org/ebooks/search.opds/?query={searchTerms}",
        "m.gutenberg.org": "https://www.gutenberg.org/ebooks/search.opds/?query={searchTerms}",
    ]

    /// Fills a template in with a query.
    ///
    /// The braces in `{searchTerms}` are not legal in a URL, so a
    /// template that has been through `URL` comes back with them
    /// percent-encoded. Both spellings are replaced, which is the same
    /// trap `OPDSFeed.searchURL(for:)` documents — it cost a release of
    /// silently searching every catalog for the literal text
    /// "{searchTerms}".
    static func expand(_ template: String, with query: String, relativeTo base: URL) -> URL? {
        let escaped = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? query

        var filled = template
        for token in ["{searchTerms}", "%7BsearchTerms%7D"] {
            filled = filled.replacingOccurrences(of: token, with: escaped, options: [.caseInsensitive])
        }
        // Optional OpenSearch parameters nobody here has a value for.
        // Left in, a server is entitled to reject the request.
        filled = filled.replacingOccurrences(
            of: #"[?&][a-zA-Z:]+=(\{|%7B)[^}]*(\}|%7D)"#,
            with: "",
            options: [.regularExpression]
        )

        return URL(string: filled, relativeTo: base)?.absoluteURL
    }
}

/// The two lines of an OpenSearch description document that matter.
enum OpenSearchDescription {
    /// The best `<Url template="…">` in the document.
    ///
    /// A description may offer several, one per result format —
    /// typically an Atom one and an HTML one. The Atom/OPDS one is the
    /// only one of any use here; a catalog that offers nothing else is
    /// offering a web page, and is treated as having no search rather
    /// than returning a template whose results cannot be parsed.
    static func parse(_ data: Data) -> String? {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = reader
        guard parser.parse() else { return nil }
        return reader.best
    }

    private final class Reader: NSObject, XMLParserDelegate {
        /// A template whose results are a feed. What we are after.
        private var feedTemplate: String?
        /// Anything else that at least takes a query, kept only in case
        /// the document names no type at all — some do not.
        private var untyped: String?

        var best: String? { feedTemplate ?? untyped }

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName: String?,
            attributes: [String: String]
        ) {
            guard elementName.caseInsensitiveCompare("Url") == .orderedSame else { return }
            guard
                let template = attributes["template"],
                template.contains("earchTerms"),
                !template.lowercased().contains(".html")
            else { return }

            let type = attributes["type"] ?? ""
            if type.contains("opds-catalog") || type.contains("atom+xml") {
                // First one wins: a document listing several feed
                // formats lists the one it prefers first.
                if feedTemplate == nil { feedTemplate = template }
            } else if type.isEmpty, untyped == nil {
                untyped = template
            }
        }
    }
}
