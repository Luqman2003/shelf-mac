import Foundation
import Testing
@testable import Shelf

/// Parsing and links: what the app reads out of a catalog.
struct OPDSParsingTests {
    private let base = URL(string: "https://books.example.com/opds/")!

    private func parse(_ xml: String) throws -> OPDSFeed {
        try OPDSParser(baseURL: base).parse(Data(xml.utf8))
    }

    @Test func readsEntriesAuthorsAndLinks() throws {
        let feed = try parse("""
        <feed xmlns="http://www.w3.org/2005/Atom" xmlns:opensearch="http://a9.com/-/spec/opensearch/1.1/">
          <title>Catalog</title>
          <opensearch:totalResults>42</opensearch:totalResults>
          <link rel="next" href="page2.xml" type="application/atom+xml;profile=opds-catalog"/>
          <entry>
            <id>urn:book:1</id>
            <title>Frankenstein</title>
            <author><name>Mary Shelley</name></author>
            <link rel="http://opds-spec.org/acquisition" href="/books/1.epub" type="application/epub+zip"/>
            <link rel="http://opds-spec.org/image/thumbnail" href="/covers/1.jpg" type="image/jpeg"/>
          </entry>
          <entry>
            <id>urn:folder:recent</id>
            <title>Recently added</title>
            <link rel="subsection" href="recent.xml" type="application/atom+xml;profile=opds-catalog"/>
          </entry>
        </feed>
        """)

        #expect(feed.title == "Catalog")
        #expect(feed.total == 42)
        #expect(feed.nextPageURL?.absoluteString == "https://books.example.com/opds/page2.xml")
        #expect(feed.publications.map(\.title) == ["Frankenstein"])
        #expect(feed.navigation.map(\.title) == ["Recently added"])

        let book = try #require(feed.publications.first)
        #expect(book.id == "urn:book:1")
        #expect(book.author == "Mary Shelley")
        #expect(book.acquisitionLink?.href.absoluteString == "https://books.example.com/books/1.epub")
        #expect(book.artworkURL?.absoluteString == "https://books.example.com/covers/1.jpg")
    }

    /// A feed that prefixes Atom has to parse the same as one that
    /// does not: namespaces are matched, not prefixes.
    @Test func readsPrefixedAtom() throws {
        let feed = try parse("""
        <atom:feed xmlns:atom="http://www.w3.org/2005/Atom">
          <atom:title>Prefixed</atom:title>
          <atom:entry>
            <atom:id>urn:book:2</atom:id>
            <atom:title>Dracula</atom:title>
            <atom:link rel="http://opds-spec.org/acquisition/open-access" href="/2.epub" type="application/epub+zip"/>
          </atom:entry>
        </atom:feed>
        """)
        #expect(feed.publications.map(\.title) == ["Dracula"])
    }

    @Test func refusesWhatIsNotAFeed() {
        #expect(throws: (any Error).self) { try parse("<html><body>Not found</body></html>") }
        #expect(throws: (any Error).self) { try parse("not xml at all") }
    }
}

/// Comic types: narrowing these is how manga stops appearing.
struct OPDSLinkTests {
    private func link(_ type: String?, _ path: String = "/file") -> OPDSLink {
        OPDSLink(rel: "http://opds-spec.org/acquisition", type: type, href: URL(string: "https://x.example\(path)")!)
    }

    @Test(arguments: [
        "application/vnd.comicbook+zip",
        "application/vnd.comicbook-rar",
        "application/x-cbz",
        "application/x-cbr",
    ])
    func comicTypes(_ type: String) {
        #expect(link(type).isComic)
        #expect(link(type).fileExtension == "cbz")
    }

    @Test func comicByPathWhenTheTypeSaysZip() {
        #expect(link("application/zip", "/chapter-1.cbz").isComic)
        #expect(!link("application/zip", "/book.zip").isComic)
    }

    @Test func epubIsNotAComic() {
        let epub = link("application/epub+zip", "/book.epub")
        #expect(!epub.isComic)
        #expect(epub.fileExtension == "epub")
    }
}

/// Search templates. Braces are not legal in a URL, so a template that
/// went through `URL` arrives as `%7BsearchTerms%7D`; replacing only
/// the braces once searched every catalog for "{searchTerms}".
@MainActor
struct SearchTemplateTests {
    private let base = URL(string: "https://books.example.com/opds/")!

    @Test func feedTemplateSurvivesPercentEncoding() throws {
        let feed = try OPDSParser(baseURL: base).parse(Data("""
        <feed xmlns="http://www.w3.org/2005/Atom"><title>C</title>
          <link rel="search" href="/opds/search?q={searchTerms}" type="application/atom+xml;profile=opds-catalog"/>
        </feed>
        """.utf8))
        let url = try #require(feed.searchURL(for: "jane eyre"))
        #expect(url.absoluteString == "https://books.example.com/opds/search?q=jane%20eyre")
    }

    @Test(arguments: ["{searchTerms}", "%7BsearchTerms%7D"])
    func expandsEitherSpelling(_ token: String) throws {
        let url = try #require(CatalogSearch.expand("/search?q=\(token)", with: "moby dick", relativeTo: base))
        #expect(url.absoluteString == "https://books.example.com/search?q=moby%20dick")
    }

    /// Optional OpenSearch parameters nobody fills in: left in, a
    /// server may reject the request.
    @Test func dropsOptionalParameters() throws {
        let url = try #require(CatalogSearch.expand(
            "https://x.example/s?q={searchTerms}&page={startPage?}&lang={language?}",
            with: "a&b",
            relativeTo: base
        ))
        #expect(url.absoluteString == "https://x.example/s?q=a%26b")
    }

    /// Gutenberg's description document answers 404 while its search
    /// works, so its template is kept by host (CatalogSearch).
    @Test(arguments: ["www.gutenberg.org", "m.gutenberg.org"])
    func gutenbergHasAKnownTemplate(_ host: String) throws {
        let template = try #require(CatalogSearch.knownTemplates[host])
        let url = try #require(CatalogSearch.expand(template, with: "jane eyre", relativeTo: base))
        #expect(url.absoluteString == "https://www.gutenberg.org/ebooks/search.opds/?query=jane%20eyre")
    }

    @Test func readsTheFeedTemplateFromADescription() {
        let xml = """
        <OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
          <Url type="text/html" template="https://x.example/web?q={searchTerms}"/>
          <Url type="application/atom+xml;profile=opds-catalog" template="https://x.example/opds?q={searchTerms}"/>
        </OpenSearchDescription>
        """
        #expect(OpenSearchDescription.parse(Data(xml.utf8)) == "https://x.example/opds?q={searchTerms}")
    }
}
