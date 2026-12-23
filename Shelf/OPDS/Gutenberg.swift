import CryptoKit
import Foundation

/// Project Gutenberg, the catalog a new install starts with.
///
/// Without it, someone who downloads Shelf with no server of their own
/// opens an app with nothing in it. Gutenberg's sixty thousand public
/// domain books need no account and no server, so they are there from
/// the first launch, as an ordinary source that can be removed.
///
/// Its OPDS feed is shaped for browsing, not for a grid: every list
/// entry is a link to a small feed about one book (two editions, a
/// cover, its subjects), never the book itself, and every entry carries
/// the same generic icon instead of a cover. `books(in:)` rewrites those
/// entries into publications so they work everywhere a book does.
enum Gutenberg {
    static let root = URL(string: "https://www.gutenberg.org/ebooks.opds/")!
    static let name = "Project Gutenberg"

    static func serves(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }
        return host == "gutenberg.org" || host.hasSuffix(".gutenberg.org")
    }

    // MARK: Starting new installs with it

    private static let offered = "gutenberg.offered"

    /// Adds Gutenberg once, for a reader with nothing yet: no sources
    /// and no books. Anyone who already set Shelf up is left alone, and
    /// someone who removes it does not get it back.
    @MainActor
    static func addForNewReader(to store: LibraryStore) {
        guard !UserDefaults.standard.bool(forKey: offered) else { return }
        UserDefaults.standard.set(true, forKey: offered)
        guard store.sources.isEmpty, store.works.isEmpty else { return }
        store.addSource(CatalogSource(name: name, rootURL: root), password: nil, byReader: false)
    }

    /// Whether somebody has yet to add anything of their own. The source
    /// every install starts with does not count: checking for an empty
    /// list instead kept onboarding from ever showing.
    static func isUntouched(sources: [CatalogSource], works: [Work]) -> Bool {
        works.isEmpty && sources.allSatisfy { serves($0.rootURL) }
    }

    // MARK: Lists into books

    /// The icon Gutenberg puts on a book's list entry, by its SHA-256.
    /// Audiobooks and subject or author links carry different icons, and
    /// an audiobook has no EPUB, so only an entry with this one is
    /// treated as a book. If Gutenberg ever changes the icon, entries
    /// fall back to plain folders, which still open.
    static let bookIcon = "28a2320ea506207e54c8c16b684f660896250d7096925a0dc12af0e736a08c91"

    static func books(in feed: OPDSFeed) -> OPDSFeed {
        var feed = feed
        feed.entries = feed.entries
            // A search that finds nothing answers with one entry, "No
            // records found.", linking back to the start: not a result.
            .filter { $0.subsectionLink?.href.path() != "/ebooks.opds/" }
            .compactMap { entry in
                if let book = book(from: entry) { return book }
                // One ebook that is not a book is an audiobook, which
                // Shelf cannot play. Subject and author links stay.
                if let link = entry.subsectionLink, number(in: link.href) != nil { return nil }
                return entry
            }
        return feed
    }

    /// A list entry as the book it points at: the EPUB 3 edition with
    /// images, and the cover Gutenberg keeps for every book. Nil for
    /// anything that is not a book's entry.
    static func book(from entry: OPDSEntry) -> OPDSEntry? {
        guard
            let link = entry.subsectionLink,
            let number = number(in: link.href),
            let icon = entry.thumbnailLink?.href.absoluteString,
            iconHash(icon) == bookIcon
        else { return nil }

        let site = "https://www.gutenberg.org"
        let cover = URL(string: "\(site)/cache/epub/\(number)/pg\(number).cover.medium.jpg")!
        var book = entry
        // The list puts the authors in the entry's text, or the download
        // count when there are none.
        let byline = entry.summary?.trimmingCharacters(in: .whitespacesAndNewlines)
        book.author = byline.flatMap { $0.wholeMatch(of: #/[\d,]+ downloads?/#) == nil && !$0.isEmpty ? $0 : nil }
        book.summary = nil
        book.links = [
            OPDSLink(
                rel: "http://opds-spec.org/acquisition/open-access",
                type: "application/epub+zip",
                href: URL(string: "\(site)/ebooks/\(number).epub3.images")!
            ),
            OPDSLink(rel: "http://opds-spec.org/image", type: "image/jpeg", href: cover),
            OPDSLink(rel: "http://opds-spec.org/image/thumbnail", type: "image/jpeg", href: cover),
        ]
        return book
    }

    /// The book number in `/ebooks/1342.opds`.
    static func number(in url: URL) -> Int? {
        guard serves(url) || url.host() == nil,
              let match = url.path().wholeMatch(of: #/\/ebooks\/(\d+)\.opds/#)
        else { return nil }
        return Int(match.1)
    }

    private static func iconHash(_ dataURI: String) -> String? {
        guard let comma = dataURI.firstIndex(of: ","), dataURI.hasPrefix("data:") else { return nil }
        let base64 = dataURI[dataURI.index(after: comma)...]
        return SHA256.hash(data: Data(base64.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
