import Foundation
import Testing
@testable import Shelf

/// Series on the shelf that go on growing on their server.
@MainActor
final class NewChaptersTests {
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
    private let store: LibraryStore
    private let home = CatalogSource(name: "Home", rootURL: URL(string: "https://home.test/opds")!)
    private let away = CatalogSource(name: "Away", rootURL: URL(string: "https://away.test/opds")!)
    private let servers = Servers()
    private let follows: Follows

    init() {
        store = LibraryStore(file: file, history: ProfileHistory(defaults: .empty()))
        follows = Follows(store: store, pace: .milliseconds(20)) { [servers] in try await servers.answer($0, $1) }
        store.addSource(home, password: nil)
        store.addSource(away, password: nil)
    }

    deinit { try? FileManager.default.removeItem(at: file) }

    @Test func aCheckAddsWhatTheServerWroteSince() async {
        shelve("Haikyu", from: home)
        servers.chapters = 3
        #expect(await follows.checkShelf() == .found(2))
        #expect(await follows.checkShelf() == .found(0))
        #expect(count("Haikyu") == 3)
    }

    @Test func aCheckByHandDoesNotWaitForTheNextTimedOne() async {
        shelve("Haikyu", from: home)
        await follows.refreshShelf()
        servers.chapters = 2
        await follows.refreshShelf()
        #expect(count("Haikyu") == 1)
        #expect(await follows.checkShelf() == .found(1))
    }

    @Test func checkingASeriesLeavesTheOthersAlone() async throws {
        shelve("Haikyu", from: home)
        shelve("Bleach", from: home)
        servers.chapters = 2
        let key = try #require(store.works.first { $0.seriesTitle == "Haikyu" }?.seriesKey)
        #expect(await follows.check(series: key) == .found(1))
        #expect(count("Bleach") == 1)
    }

    /// It is asked once, not once a series, and the other server still is.
    @Test func aServerThatIsOffIsNamedAndNotWaitedForTwice() async {
        for title in ["Haikyu", "Bleach", "Naruto"] { shelve(title, from: home) }
        shelve("One", from: away)
        servers.isOff = ["home.test"]
        servers.chapters = 2
        guard case let .failed(problem) = await follows.checkShelf() else { return #expect(Bool(false), "It said nothing") }
        #expect(problem.contains("Home"))
        #expect(servers.asked.count { $0.host() == "home.test" } == 1)
        #expect(count("One") == 2)
    }

    @Test func aWatchedSeriesGrowsAndStaysGoneOnceRemoved() async throws {
        shelve("Haikyu", from: home)
        follows.watch(series: "Haikyu", from: home)
        servers.chapters = 4
        while count("Haikyu") < 4 { try await Task.sleep(for: .milliseconds(5)) }

        store.removeSeries(key: try #require(store.works.first?.seriesKey))
        try await Task.sleep(for: .milliseconds(150))
        #expect(store.works.isEmpty)
    }

    private func count(_ title: String) -> Int { store.works.count { $0.seriesTitle == title } }

    private func shelve(_ title: String, from source: CatalogSource) {
        let entry = try! Servers.feed([(title, 1)], at: source.rootURL).entries[0]
        var work = entry.makeWork()
        work.streamTemplate = entry.streamLink!.href.absoluteString
        store.add(work)
    }
}

@MainActor
private final class Servers {
    /// How many chapters each server has of every series asked for.
    var chapters = 1
    var isOff: Set<String> = []
    private(set) var asked: [URL] = []

    func answer(_ source: CatalogSource, _ url: URL?) throws -> OPDSFeed {
        asked.append(url ?? source.rootURL)
        if isOff.contains(source.rootURL.host()!) { throw URLError(.cannotConnectToHost) }
        let title = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems?.first?.value }
        return try Self.feed(title.map { title in (1 ... chapters).map { (title, $0) } } ?? [], at: source.rootURL)
    }

    static func feed(_ chapters: [(title: String, number: Int)], at root: URL) throws -> OPDSFeed {
        let entries = chapters.map { title, number in
            """
            <entry><title>\(title) \(number)</title><id>\(root.host()!)-\(title)-\(number)</id>
              <c:series>\(title)</c:series><c:series_index>\(number)</c:series_index>
              <link rel="http://vaemendis.net/opds-pse/stream" type="image/jpeg" pse:count="20"
                href="/pages/\(title)/\(number)-{pageNumber}"/></entry>
            """
        }
        return try OPDSParser(baseURL: root).parse(Data("""
        <feed xmlns="http://www.w3.org/2005/Atom" xmlns:pse="http://vaemendis.net/opds-pse/ns" xmlns:c="http://calibre.kovidgoyal.net/2009/metadata"><title>C</title>
          <link rel="search" href="/search?q={searchTerms}" type="application/atom+xml;profile=opds-catalog"/>
          \(entries.joined())</feed>
        """.utf8))
    }
}
