import Foundation
import os
import ReadiumShared
import Testing
@testable import Shelf

/// Two devices signed in to one shelf-server, carrying on from each
/// other. Each runs the app's own library and `PlaceSync`, over HTTP; the
/// server is a small stand-in that keeps shelf-server's rules.
@MainActor
struct PlaceSyncTests {
    private let server: PlaceServer
    private let phone: Reader
    private let mac: Reader

    init() {
        server = PlaceServer()
        phone = Reader(server, login: "ada")
        mac = Reader(server, login: "ada")
    }

    @Test func aBookOpensWhereAnotherDeviceLeftIt() async {
        await phone.read("dune", to: 0.62, locator: #"{"href":"ch9.xhtml","type":"text/html"}"#)
        #expect(await mac.open("dune") == 0.62)
        #expect(mac.work("dune").locatorJSON?.contains("ch9.xhtml") == true)
    }

    @Test func theLatestPlaceWinsEvenFurtherBack() async {
        await phone.read("dune", to: 0.6)
        #expect(await mac.open("dune") == 0.6)
        await mac.turn("dune", to: 0.2)
        await mac.close("dune")
        #expect(await phone.open("dune") == 0.2)
    }

    @Test func whenBothWereReadOfflineTheLaterOneIsUsedOnBoth() async {
        await phone.read("dune", to: 0.1)
        _ = await mac.open("dune")
        await mac.close("dune")

        await server.set(.down)
        await mac.read("dune", to: 0.7)
        await pause()
        await phone.read("dune", to: 0.3)

        await server.set(.on)
        // The later one is heard of first, then the earlier one.
        await phone.places.send()
        await mac.places.send()
        #expect(await mac.open("dune") == 0.3)
        #expect(await phone.open("dune") == 0.3)
    }

    @Test func readingOfflineIsSentLaterEvenByTheNextLaunch() async {
        await server.set(.down)
        await phone.read("dune", to: 0.45)
        phone.relaunch()
        await server.set(.on)
        await phone.places.send()
        #expect(await mac.open("dune") == 0.45)
    }

    /// The server is off for all of it, and the other device reads in
    /// between.
    @Test func readingOnOfflineCountsFromTheLastPage() async {
        await server.set(.down)
        await phone.read("dune", to: 0.2)
        await pause()
        await server.set(.on)
        await mac.read("dune", to: 0.6)
        await pause()
        await server.set(.down)
        await phone.read("dune", to: 0.3)
        phone.relaunch()
        await server.set(.on)
        await phone.places.send()
        #expect(await mac.open("dune") == 0.3)
    }

    @Test func aClockThatIsWrongChangesNothing() async {
        mac.clockAhead = -7200
        await phone.read("dune", to: 0.3)
        await pause()
        await mac.read("dune", to: 0.5)
        #expect(await phone.open("dune") == 0.5)
        await phone.turn("dune", to: 0.55)
        await phone.close("dune")
        #expect(await mac.open("dune") == 0.55)
    }

    @Test func aSlowServerDoesNotKeepTheBookShutOrLoseTheLaterPlace() async {
        await mac.read("dune", to: 0.1)
        await pause()
        await phone.read("dune", to: 0.8)

        await server.set(.slow)
        let started = ContinuousClock.now
        #expect(await mac.open("dune") == 0.1)
        #expect(ContinuousClock.now - started < .seconds(1.5))
        // The page says where it is again without having been turned.
        await mac.turn("dune", to: 0.1)
        await mac.close("dune")
        await server.set(.on)
        #expect(await phone.open("dune") == 0.8)
        #expect(await mac.open("dune") == 0.8)
    }

    /// The answer comes after the book is open: the page stays, and the
    /// later place is there to go to.
    @Test func aLatePlaceIsOfferedOnceTheBookIsOpen() async {
        await mac.read("dune", to: 0.1)
        await pause()
        await phone.read("dune", to: 0.8)

        await server.set(.slow)
        #expect(await mac.open("dune") == 0.1)
        await mac.turn("dune", to: 0.12)
        #expect(await mac.places.late(for: mac.work("dune").id)?.progress == 0.8)
        #expect(mac.work("dune").progress == 0.12)
    }

    /// Sending this device's place before the slow answer is in would
    /// replace the later one, and there would be nothing to offer.
    @Test func aPlaceIsNotSentBeforeTheLateOneIsKnown() async {
        let quick = Reader(server, login: "ada", pace: .milliseconds(50))
        await quick.read("dune", to: 0.1)
        await pause()
        await phone.read("dune", to: 0.8)

        await server.set(.slowToFind)
        #expect(await quick.open("dune") == 0.1)
        await quick.turn("dune", to: 0.12)
        let late = await quick.places.late(for: quick.work("dune").id)
        #expect(late?.progress == 0.8)

        // Going there is reading, so it is what the server ends up with.
        await server.set(.on)
        await quick.turn("dune", to: 0.8)
        await quick.close("dune")
        #expect(await server.progress(of: "dune", for: "ada") == 0.8)
    }

    @Test func nothingIsOfferedWhenThereIsNoLaterPlace() async {
        await phone.read("dune", to: 0.3)
        #expect(await mac.open("dune") == 0.3)
        // Heard in time.
        #expect(await mac.places.late(for: mac.work("dune").id) == nil)
        await mac.turn("dune", to: 0.4)
        await mac.close("dune")

        await server.set(.slow)
        // Late, but this device was the last to read.
        _ = await mac.open("dune")
        #expect(await mac.places.late(for: mac.work("dune").id) == nil)
        // Late, and the book is there already.
        _ = await phone.open("dune")
        await phone.turn("dune", to: 0.4)
        #expect(await phone.places.late(for: phone.work("dune").id) == nil)
    }

    @Test func readingOnAfterASlowOpeningCounts() async {
        await mac.read("dune", to: 0.1)
        await phone.read("dune", to: 0.8)
        await server.set(.down)
        #expect(await mac.open("dune") == 0.1)
        await mac.turn("dune", to: 0.12)
        await server.set(.on)
        await mac.close("dune")
        #expect(await phone.open("dune") == 0.12)
    }

    @Test func justOpeningABookSendsNothing() async {
        await phone.read("dune", to: 0.4)
        _ = await mac.open("dune")
        await mac.close("dune")
        #expect(await server.writes == 1)
    }

    /// A book left open says where it is again when nobody has turned a
    /// page, with a little rounding.
    @Test func aBookLeftOpenDoesNotUndoALaterPlace() async {
        _ = await mac.open("dune")
        await mac.turn("dune", to: 0.04646)
        await mac.places.send()
        await pause()
        await phone.read("dune", to: 0.0575)

        await mac.turn("dune", to: 0.046455)
        await mac.close("dune")
        #expect(await mac.open("dune") == 0.0575)
    }

    @Test func itIsSentWhileReadingToo() async throws {
        let quick = Reader(server, login: "ada", pace: .milliseconds(50))
        _ = await quick.open("dune")
        await quick.turn("dune", to: 0.2)
        for _ in 0 ..< 100 where await server.writes == 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(await mac.open("dune") == 0.2)
    }

    @Test func aStreamedChapterOpensAtItsPage() async {
        await phone.read("one-1", to: 0.5)
        #expect(await server.page(of: "one-1", for: "ada") == 11)
        #expect(await mac.open("one-1") == 0.5)
    }

    @Test func aSeriesMarkedFinishedIsFinishedElsewhere() async {
        let ids = (0 ..< 120).map { "saga-\($0)" }
        ids.forEach(phone.add)
        phone.library.setFinished(true, for: phone.library.works.map(\.id))
        await phone.places.send()
        mac.add("saga-119")
        #expect(await mac.open("saga-119") == 1)
        #expect(await server.writes == 3)
    }

    @Test func someoneElseSigningInStartsAfresh() async {
        await phone.read("dune", to: 0.6)
        let sam = Reader(server, login: "sam")
        #expect(await sam.open("dune") == 0)
        await sam.turn("dune", to: 0.2)
        await sam.close("dune")
        #expect(await phone.open("dune") == 0.6)

        // Read offline as Ada, then Sam signs in on the same phone.
        await server.set(.down)
        await phone.read("dune", to: 0.9)
        phone.signIn("sam")
        await server.set(.on)
        await phone.places.send()
        #expect(await server.progress(of: "dune", for: "sam") == 0.2)
        #expect(await server.progress(of: "dune", for: "ada") == 0.6)
    }

    @Test func anOlderServerIsSentNothing() async {
        await server.set(.old)
        await phone.read("dune", to: 0.6)
        #expect(await phone.open("dune") == 0.6)
        #expect(await server.asked == ["GET /club/accounts/me"])
    }

    @Test func booksFromAnywhereElseAreSentNowhere() async {
        phone.library.add(Work(title: "Mine", entryID: "mine"))
        phone.library.add(Work(title: "Emma", acquisitionURL: URL(string: "https://www.gutenberg.org/158.epub"), entryID: "emma"))
        await phone.read("mine", to: 0.5)
        await phone.read("emma", to: 0.5)
        #expect(await server.asked.isEmpty)
    }

    @Test func turningItOffDeletesThePlacesAndSendsNoMore() async {
        await phone.read("dune", to: 0.6)
        await phone.places.setOn(false)
        #expect(await server.progress(of: "dune", for: "ada") == nil)
        #expect(!phone.places.isDeleting)
        await phone.read("dune", to: 0.7)
        #expect(await server.progress(of: "dune", for: "ada") == nil)
        phone.relaunch()
        #expect(!phone.places.isOn)

        await phone.places.setOn(true)
        await phone.read("dune", to: 0.75)
        #expect(await mac.open("dune") == 0.75)
    }

    @Test func turningItOffOfflineDeletesThemLater() async {
        await phone.read("dune", to: 0.6)
        await server.set(.down)
        await phone.places.setOn(false)
        #expect(phone.places.isDeleting)
        phone.relaunch()
        await server.set(.on)
        await phone.places.send()
        #expect(await server.progress(of: "dune", for: "ada") == nil)
        #expect(!phone.places.isDeleting)
    }

    @Test func aPlaceLeavesTheBooksWordsBehind() throws {
        let place = ReadingPlace(progress: 0.5, locator: #"{"href":"a.xhtml","text":{"highlight":"secret"},"type":"text/html"}"#)
        let sent = try #require(place.forServer.locator)
        #expect(sent.contains("a.xhtml") && !sent.contains("secret"))
        let long = ReadingPlace(progress: 0.5, locator: #"{"href":"\#(String(repeating: "a", count: 5000))"}"#)
        #expect(long.forServer == ReadingPlace(progress: 0.5))
    }

    // MARK: Finding a place in another copy

    @Test func aPlaceIsFoundInABook() async throws {
        let book = try publication(["a.xhtml", "b.xhtml"], comic: false)
        let exact = ReadingPlace(progress: 0.9, locator: #"{"href":"b.xhtml","type":"text/html","locations":{"progression":0.25}}"#)
        let found = try #require(await exact.locator(in: book))
        #expect(found.href.string == "b.xhtml")
        #expect(found.locations.progression == 0.25)

        let gone = ReadingPlace(progress: 0.5, locator: #"{"href":"z.xhtml","type":"text/html"}"#)
        #expect(await gone.locator(in: book)?.locations.totalProgression == 0.5)
    }

    @Test func aPlaceIsFoundInAComic() async throws {
        let comic = try publication((1 ... 4).map { "\($0).jpg" }, comic: true)
        // Streamed on the other device, so a page and no locator.
        #expect(await ReadingPlace(progress: 0.66, page: 3).locator(in: comic)?.href.string == "3.jpg")
        // A longer printing's page: as far in.
        #expect(await ReadingPlace(progress: 0.5, page: 40).locator(in: comic)?.href.string == "3.jpg")
    }

    private func publication(_ files: [String], comic: Bool) throws -> Publication {
        let type: MediaType = comic ? .jpeg : .xhtml
        let positions = try files.enumerated().map { index, file in
            [Locator(
                href: try #require(AnyURL(string: file)), mediaType: type,
                locations: .init(totalProgression: Double(index) / Double(files.count), position: index + 1)
            )]
        }
        return Publication(
            manifest: Manifest(
                metadata: Metadata(conformsTo: [comic ? .divina : .epub], title: "T"),
                readingOrder: files.map { Link(href: $0, mediaType: type) }
            ),
            servicesBuilder: PublicationServicesBuilder(positions: InMemoryPositionsService.makeFactory(positionsByReadingOrder: positions))
        )
    }

    /// Long enough for one reading to be later than another by more than
    /// a request takes.
    private func pause() async { try? await Task.sleep(for: .milliseconds(300)) }
}

// MARK: - A pretend device

@MainActor
private final class Reader {
    let defaults = UserDefaults.empty()
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let server: PlaceServer
    private let pace: Duration
    var clockAhead: Double = 0

    private(set) var library: LibraryStore!
    private(set) var places: PlaceSync!

    init(_ server: PlaceServer, login: String, pace: Duration = .seconds(60)) {
        self.server = server
        self.pace = pace
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        launch()
        library.addSource(CatalogSource(name: "Home", rootURL: server.url.appendingPathComponent("opds"), username: login), password: server.password(for: login))
        library.add(Work(title: "Dune", acquisitionURL: server.url.appendingPathComponent("dune.epub"), entryID: "dune", downloadedFilename: "dune.epub"))
        library.add(Work(
            kind: .comic, title: "One 1", entryID: "one-1",
            streamTemplate: server.url.absoluteString + "/page/one/{pageNumber}", streamPageCount: 21
        ))
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func launch() {
        library = LibraryStore(file: folder.appendingPathComponent("library.json"), history: ProfileHistory(defaults: defaults))
        places = PlaceSync(
            store: library, file: folder.appendingPathComponent("places.json"), defaults: defaults,
            clock: { [weak self] in Date().addingTimeInterval(MainActor.assumeIsolated { self?.clockAhead ?? 0 }) },
            pace: pace, patience: .milliseconds(500), session: PlaceProtocol.session
        )
        library.placeChanged = { [weak places] ids in MainActor.assumeIsolated { places?.moved(ids) } }
    }

    func relaunch() {
        library.flushPosition()
        library.finishWriting()
        launch()
    }

    func signIn(_ login: String) {
        library.signIn(library.sources[0], username: login, password: server.password(for: login))
    }

    func add(_ id: String) {
        library.add(Work(title: id, acquisitionURL: server.url.appendingPathComponent(id), entryID: id))
    }

    func work(_ id: String) -> Work { library.work(id: library.works.first { $0.entryID == id }!.id)! }

    /// As `BookReader` opens a book. Returns how far in it opened.
    func open(_ id: String) async -> Double {
        let work = work(id)
        if let found = await places.latest(for: work.id) {
            let progress = work.streamPageCount.map(found.place.progress(ofPages:)) ?? found.place.progress
            library.setPosition(progress: progress, locatorJSON: found.place.locator, for: work.id)
            places.took(found, for: work.id)
        }
        places.opened(work.id, at: self.work(id).place)
        return self.work(id).progress
    }

    func turn(_ id: String, to progress: Double, locator: String? = nil) async {
        library.setPosition(progress: progress, locatorJSON: locator, for: work(id).id)
    }

    func close(_ id: String) async {
        library.flushPosition()
        await places.closed(work(id).id)
    }

    func read(_ id: String, to progress: Double, locator: String? = nil) async {
        _ = await open(id)
        await turn(id, to: progress, locator: locator)
        await close(id)
    }
}

// MARK: - The stand-in server

/// Answers from inside the app: a Mac app in its sandbox may not listen
/// for connections.
private actor PlaceServer {
    enum Mode { case on, down, slow, slowToFind, old }

    nonisolated let url = URL(string: "http://\(UUID().uuidString.lowercased()).test")!
    private var mode = Mode.on
    private var places: [String: [String: (place: [String: Any], writer: String, readAt: Double)]] = [:]
    /// Every request, and how many of them had places in.
    private(set) var asked: [String] = []
    private(set) var writes = 0

    init() { PlaceProtocol.servers.withLock { $0[url.host()!] = self } }

    nonisolated func password(for login: String) -> String { "password-of-\(login)" }
    func set(_ mode: Mode) { self.mode = mode }
    func progress(of book: String, for login: String) -> Double? { places[login]?[book]?.place["progress"] as? Double }
    func page(of book: String, for login: String) -> Int? { places[login]?[book]?.place["page"] as? Int }

    func serve(_ request: URLRequest, body: Data) async -> (status: Int, json: Data) {
        let login = request.value(forHTTPHeaderField: "Authorization").flatMap { Data(base64Encoded: String($0.dropFirst(6))) }
            .map { String(String(decoding: $0, as: UTF8.self).split(separator: ":")[0]) }
        if mode == .slow || mode == .slowToFind && request.url!.path.hasSuffix("/find") { try? await Task.sleep(for: .seconds(2)) }
        let sent = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        let (status, answer) = answer("\(request.httpMethod!) \(request.url!.path)", login: login ?? "", sent ?? [:])
        return (status, try! JSONSerialization.data(withJSONObject: answer))
    }

    private func answer(_ request: String, login: String, _ body: [String: Any]) -> (Int, [String: Any]) {
        if mode == .down { return (502, [:]) }
        asked.append(request)
        let me: [String: Any] = ["name": login, "role": "user", "builtin": false]
        switch request {
        case "GET /club/accounts/me":
            return (200, mode == .old ? me : me.merging(["places": true]) { $1 })
        case _ where mode == .old:
            return (403, ["error": "only an admin can manage accounts"])
        case "PUT /club/accounts/me/places":
            writes += 1
            var newer: [String] = []
            let writer = body["writer"] as! String
            for place in body["places"] as! [[String: Any]] {
                let book = place["book"] as! String
                let readAt = Date().timeIntervalSince1970 * 1000 - max(place["ago"] as! Double, 0)
                if let last = places[login]?[book], last.writer != writer, last.readAt > readAt {
                    newer.append(book)
                } else {
                    places[login, default: [:]][book] = (place, writer, readAt)
                }
            }
            return (200, ["newer": newer])
        case "POST /club/accounts/me/places/find":
            guard let kept = places[login]?[body["book"] as! String] else { return (200, ["place": NSNull()]) }
            let found: [String: Any] = [
                "progress": kept.place["progress"]!, "locator": kept.place["locator"] ?? NSNull(), "page": kept.place["page"] ?? NSNull(),
                "writer": kept.writer, "ago": Date().timeIntervalSince1970 * 1000 - kept.readAt,
            ]
            return (200, ["place": found])
        case "DELETE /club/accounts/me/places":
            places[login] = nil
            return (200, ["ok": true])
        default:
            return (404, ["error": "not found"])
        }
    }
}

/// Hands a session's requests to the `PlaceServer` they are addressed to.
private final class PlaceProtocol: Foundation.URLProtocol, @unchecked Sendable {
    static let servers = OSAllocatedUnfairLock<[String: PlaceServer]>(initialState: [:])

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlaceProtocol.self]
        return URLSession(configuration: configuration)
    }()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let request = request, body = body
        let server = Self.servers.withLock { $0[request.url!.host()!]! }
        Task {
            let (status, json) = await server.serve(request, body: body)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: json)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    /// A session gives a request's body as a stream.
    private var body: Data {
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data(), chunk = [UInt8](repeating: 0, count: 4096)
        while case let count = stream.read(&chunk, maxLength: chunk.count), count > 0 { data += chunk[..<count] }
        return data
    }
}
