import Foundation
import Testing
@testable import Shelf

/// Filenames for downloads. They are recorded in the library, so one
/// that changes between launches orphans a file on every re-download.
struct FilenameTests {
    private let epub = OPDSLink(
        rel: "http://opds-spec.org/acquisition",
        type: "application/epub+zip",
        href: URL(string: "https://x.example/1.epub")!
    )

    private func entry(_ id: String, _ title: String) -> OPDSEntry {
        OPDSEntry(id: id, title: title, links: [epub])
    }

    /// A fixed value, not just "the same twice": two calls in one
    /// process agree even with a per-launch hash seed, which is how
    /// the `hashValue` version passed every check it was given.
    @Test func entryNameIsTheSameEveryLaunch() {
        #expect(OPDSClient.filename(for: entry("urn:book:1", "Frankenstein"), link: epub) == "Frankenstein-50421a56.epub")
    }

    @Test func entryNamesDifferByID() {
        let one = OPDSClient.filename(for: entry("urn:a", "Same Title"), link: epub)
        let two = OPDSClient.filename(for: entry("urn:b", "Same Title"), link: epub)
        #expect(one != two)
    }

    @Test func unsafeCharactersBecomeDashes() {
        let name = OPDSClient.filename(for: entry("urn:c", "Re:Zero / Part 1?"), link: epub)
        #expect(name.hasPrefix("Re-Zero - Part 1-"))
        #expect(!name.contains("/"))
    }

    @Test func workNameUsesItsOwnID() {
        let work = entry("urn:d", "Dracula").makeWork()
        let name = OPDSClient.filename(for: work, url: URL(string: "https://x.example/d.epub")!)
        #expect(name == "Dracula-\(work.id.uuidString.prefix(8).lowercased()).epub")
    }
}

/// Discover's check on whether a kept grid is still current.
struct DiscoverMarkTests {
    private let list = URL(string: "https://x.example/opds/all")!

    private func root(updated: String) -> OPDSFeed {
        var feed = OPDSFeed(title: "Root")
        feed.entries = [OPDSEntry(
            id: "all",
            title: "All books",
            summary: "3 books",
            updated: updated,
            links: [OPDSLink(rel: "subsection", type: "application/atom+xml;profile=opds-catalog", href: list)]
        )]
        return feed
    }

    private func page(_ ids: [String]) -> OPDSFeed {
        var feed = OPDSFeed(title: "All books")
        feed.entries = ids.map {
            OPDSEntry(id: $0, title: $0, links: [OPDSLink(rel: "http://opds-spec.org/acquisition", type: "application/epub+zip", href: URL(string: "https://x.example/\($0).epub")!)])
        }
        return feed
    }

    @Test func sameCatalogSameMark() {
        let a = DiscoverCache.Mark(root: root(updated: "2026-12-01"), url: list, first: page(["a", "b"]))
        let b = DiscoverCache.Mark(root: root(updated: "2026-12-01"), url: list, first: page(["a", "b"]))
        #expect(a == b)
    }

    @Test func aNewerFolderMovesTheMark() {
        let before = DiscoverCache.Mark(root: root(updated: "2026-12-01"), url: list, first: page(["a", "b"]))
        let after = DiscoverCache.Mark(root: root(updated: "2026-12-16"), url: list, first: page(["a", "b"]))
        #expect(before != after)
    }

    @Test func aChangedFirstPageMovesTheMark() {
        let before = DiscoverCache.Mark(root: root(updated: "2026-12-01"), url: list, first: page(["a", "b"]))
        let after = DiscoverCache.Mark(root: root(updated: "2026-12-01"), url: list, first: page(["c", "a", "b"]))
        #expect(before != after)
    }
}

/// The line under a folder: a catalog counts files, so a manga's
/// chapters must not read as books.
struct FolderCountTests {
    @Test func readsTheCountAndTheRest() throws {
        let count = try #require(FolderCount("1,629 books, newest first"))
        #expect(count.files == 1629)
        #expect(count.known == "Newest first")
    }

    @Test func oneAndNone() {
        #expect(FolderCount("1 book")?.known == "1 book")
        #expect(FolderCount("0 books")?.known == "Empty")
        // More than one says nothing until someone looks inside.
        #expect(FolderCount("381 books")?.known == nil)
    }

    @Test func otherTextIsNotACount() {
        #expect(FolderCount("Our most popular books.") == nil)
        #expect(FolderCount(nil) == nil)
    }
}
