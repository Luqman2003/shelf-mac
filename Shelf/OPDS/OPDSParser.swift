import Foundation

/// Turns an OPDS 1.2 Atom document into an `OPDSFeed`.
///
/// Streaming `XMLParser`, so a 5000-entry feed never lands in memory twice.
/// Namespace processing is on: `elementName` arrives as the local name and
/// the namespace is matched separately, so a feed that prefixes Atom
/// (`<atom:entry>`) parses the same as one that does not.
final class OPDSParser: NSObject {
    enum ParseError: Error, LocalizedError {
        case notXML
        case notAFeed

        var errorDescription: String? {
            switch self {
            case .notXML, .notAFeed: "There are no books at this address. Check it and try again."
            }
        }
    }

    private static let atomNS = "http://www.w3.org/2005/Atom"
    /// Calibre's metadata namespace, which half the OPDS world emits
    /// for series because the format itself has no element for one.
    private static let calibreNS = "http://calibre.kovidgoyal.net/2009/metadata"

    private static let dcNamespaces: Set<String> = [
        "http://purl.org/dc/terms/",
        "http://purl.org/dc/elements/1.1/",
    ]

    /// Relative hrefs in the feed resolve against this.
    private let baseURL: URL

    private var feedTitle = ""
    private var feedLinks: [OPDSLink] = []
    private var entries: [OPDSEntry] = []
    private var total: Int?

    private var inEntry = false
    private var inAuthor = false
    private var current = OPDSEntry(id: "", title: "")
    private var text = ""
    private var sawFeedElement = false

    init(baseURL: URL) {
        self.baseURL = baseURL
    }

    func parse(_ data: Data) throws -> OPDSFeed {
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = self

        guard parser.parse() else { throw ParseError.notXML }
        guard sawFeedElement else { throw ParseError.notAFeed }

        return OPDSFeed(title: feedTitle, links: feedLinks, entries: entries, total: total)
    }
}

extension OPDSParser: XMLParserDelegate {
    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName: String?,
        attributes: [String: String]
    ) {
        text = ""

        switch elementName {
        case "feed" where namespaceURI == Self.atomNS || namespaceURI == nil:
            sawFeedElement = true

        case "entry":
            inEntry = true
            current = OPDSEntry(id: "", title: "")

        case "author":
            inAuthor = true

        case "category" where inEntry:
            guard let term = attributes["term"] ?? attributes["label"], !term.isEmpty else { return }
            let category = OPDSCategory(term: term, label: attributes["label"], scheme: attributes["scheme"])
            if !current.categories.contains(where: { $0.name == category.name }) {
                current.categories.append(category)
            }

        case "link":
            guard let href = attributes["href"],
                  let url = URL(string: href, relativeTo: baseURL)?.absoluteURL
            else { return }

            // `pse:count` arrives as the local name with namespace
            // processing on, but not every server declares the prefix
            // properly, so take it either way rather than losing the
            // page count to a missing xmlns.
            let count = attributes["count"] ?? attributes["pse:count"]

            let link = OPDSLink(
                rel: attributes["rel"],
                type: attributes["type"],
                href: url,
                title: attributes["title"],
                pageCount: count.flatMap(Int.init)
            )
            if inEntry { current.links.append(link) } else { feedLinks.append(link) }

        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName: String?
    ) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { text = "" }

        switch elementName {
        case "entry":
            // An entry with neither a title nor an id is noise.
            if !current.title.isEmpty || !current.id.isEmpty {
                entries.append(current)
            }
            inEntry = false

        case "author":
            inAuthor = false

        case "name" where inAuthor:
            if inEntry {
                if current.author == nil { current.author = value }
            }

        case "title":
            // `<link title="…">` is an attribute, handled above, so any
            // title element here belongs to the feed or the entry.
            guard !value.isEmpty else { return }
            if inEntry {
                if current.title.isEmpty { current.title = value }
            } else if feedTitle.isEmpty {
                feedTitle = value
            }

        case "totalResults" where !inEntry:
            total = Int(value)

        case "id" where inEntry:
            if current.id.isEmpty { current.id = value }

        case "summary", "content":
            // Feeds use either; some use both, with content the longer.
            if inEntry, !value.isEmpty {
                let stripped = Self.strippingHTML(value)
                if current.summary == nil || stripped.count > (current.summary?.count ?? 0) {
                    current.summary = stripped
                }
            }

        case "language" where Self.dcNamespaces.contains(namespaceURI ?? ""):
            if inEntry, current.language == nil { current.language = value }

        case "series" where namespaceURI == Self.calibreNS:
            if inEntry, current.seriesName == nil, !value.isEmpty {
                current.seriesName = value
            }

        case "series_index" where namespaceURI == Self.calibreNS:
            if inEntry, current.seriesIndex == nil { current.seriesIndex = Double(value) }

        case "updated" where inEntry:
            if current.updated == nil { current.updated = value }

        // When it came out. Atom's own element, or Dublin Core's, which
        // Calibre-Web and Kavita use.
        case "published" where inEntry:
            if current.issued == nil, !value.isEmpty { current.issued = value }

        case "issued" where inEntry && Self.dcNamespaces.contains(namespaceURI ?? ""),
             "date" where inEntry && Self.dcNamespaces.contains(namespaceURI ?? ""):
            if current.issued == nil, !value.isEmpty { current.issued = value }

        default:
            break
        }
    }

    /// Summaries routinely arrive as escaped HTML. Reduce to plain text.
    private static func strippingHTML(_ input: String) -> String {
        var out = input.replacingOccurrences(
            of: "<[^>]+>",
            with: " ",
            options: .regularExpression
        )
        for (entity, char) in [
            ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&nbsp;", " "),
        ] {
            out = out.replacingOccurrences(of: entity, with: char)
        }
        return out
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
