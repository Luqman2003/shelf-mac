import Foundation
import Testing
@testable import Shelf

/// Two devices with one library between them.
@MainActor
struct LibrarySyncTests {
    private let cloud = MemoryCloud()
    private let phone: Device
    private let mac: Device

    init() {
        phone = Device(cloud)
        mac = Device(cloud)
    }

    private func settle(_ devices: Device...) async {
        for _ in 0 ..< 3 { for device in devices { await device.sync() } }
    }

    @Test func aBookAddedOnOneIsInTheOther() async throws {
        phone.library.add(novel("Emma"))
        await settle(phone, mac)
        let there = try #require(mac.library.works.first)
        #expect(there.title == "Emma")
        #expect(there.needsDownload && there.isReadable)
    }

    @Test func aFileAddedByHandStaysWhereItIs() async {
        phone.library.add(Work(title: "Mine", downloadedFilename: "mine.epub"))
        await settle(phone, mac)
        #expect(mac.library.works.isEmpty)
        #expect(phone.library.works.count == 1)
    }

    /// Added on each by hand: the place goes between them, the book does not.
    @Test func theSameFileOnBothOpensAtThePlaceReadLast() async throws {
        phone.library.add(own("Mine"))
        read(phone, to: 0.6)
        await settle(phone, mac)
        #expect(mac.library.works.isEmpty)

        // Added after the other device read it.
        mac.library.add(own("Mine"))
        await settle(mac)
        #expect(mac.library.works.map(\.progress) == [0.6])

        read(mac, to: 0.2)
        await settle(mac, phone)
        #expect(phone.library.works.map(\.progress) == [0.2])

        phone.library.setFinished(false, for: [phone.library.works[0].id])
        await settle(phone, mac)
        #expect(mac.library.works[0].progress == 0 && !mac.library.works[0].isStarted)
        let saves = cloud.saves
        await settle(mac, phone)
        #expect(cloud.saves == saves, "They go on correcting each other")
    }

    @Test func removingYourFileLeavesTheOthers() async {
        for device in [phone, mac] { device.library.add(own("Mine")) }
        read(phone, to: 0.6)
        await settle(phone, mac)
        phone.library.remove(phone.library.works[0])
        await settle(phone, mac)
        #expect(titles(mac) == ["Mine"] && mac.library.works[0].progress == 0.6)
        #expect(phone.library.works.isEmpty)

        // Added again, it opens where it was left.
        phone.library.add(own("Mine"))
        #expect(phone.library.works.map(\.progress) == [0.6])
    }

    /// Opened at once, with iCloud not asked yet or out of reach.
    @Test func aFileOpensWhereItWasLeftElsewhereFromTheStart() async {
        phone.library.add(own("Mine"))
        read(phone, to: 0.6)
        await settle(phone, mac)
        mac.relaunch()
        mac.isReading = true
        mac.library.add(own("Mine"))
        #expect(mac.library.works.map(\.progress) == [0.6])

        // Not on another Apple account.
        cloud.switchAccount(to: "theirs")
        await settle(mac)
        mac.library.remove(mac.library.works[0])
        mac.library.add(own("Mine"))
        #expect(mac.library.works.map(\.progress) == [0])
    }

    @Test func anotherFileIsAnotherBook() async {
        phone.library.add(own("Mine"))
        mac.library.add(own("Mine", file: "file:other"))
        read(phone, to: 0.6)
        await settle(phone, mac)
        #expect(mac.library.works[0].progress == 0)
    }

    /// Only its fingerprint and the place: not what it is called.
    @Test func aFilesNameStaysHere() async throws {
        phone.library.add(own("Secret Diary"))
        read(phone, to: 0.6)
        await settle(phone)
        let copy = try #require(try await cloud.fetch()?.data)
        let json = String(decoding: copy, as: UTF8.self)
        #expect(json.contains("file:mine") && !json.contains("Secret"))
    }

    /// 2.2.0 and Mac 1.2 write the library without what they do not know.
    @Test func anOlderVersionOnAThirdDeviceLosesNothingForGood() async throws {
        for device in [phone, mac] { device.library.add(own("Mine")) }
        read(phone, to: 0.6)
        await settle(phone, mac)
        let last = try #require(try await cloud.fetch())
        var library = try #require(try JSONSerialization.jsonObject(with: last.data) as? [String: Any])
        #expect(library.removeValue(forKey: "places") != nil)
        _ = try await cloud.save(JSONSerialization.data(withJSONObject: library), over: last)

        await settle(mac)
        phone.loseFiles()
        phone.library.add(own("Mine"))
        await settle(phone)
        #expect(phone.library.works.map(\.progress) == [0.6])
    }

    /// Files from before they were told apart are read once, at launch.
    @Test func filesAlreadyInTheLibraryAreIdentified() async throws {
        let bytes = Data(UUID().uuidString.utf8)
        for device in [phone, mac] {
            let name = "\(UUID().uuidString).cbz"
            try bytes.write(to: Paths.books.appendingPathComponent(name))
            device.library.add(Work(kind: .comic, title: "Mine", downloadedFilename: name))
            await device.library.identifyFiles()
        }
        defer { for device in [phone, mac] { device.library.remove(device.library.works[0]) } }
        read(mac, to: 0.4)
        mac.relaunch()
        await settle(mac, phone)
        #expect(phone.library.works.map(\.progress) == [0.4])
        #expect(phone.library.works[0].fileID == mac.library.works[0].fileID)
    }

    /// The app's own answer to a change stops it anywhere but the main thread.
    @Test func identifyingFilesSaysSoOnTheMainThread() async throws {
        let name = "\(UUID().uuidString).cbz"
        try Data(name.utf8).write(to: Paths.books.appendingPathComponent(name))
        phone.library.add(Work(kind: .comic, title: "Mine", downloadedFilename: name))
        var onMain: [Bool] = []
        phone.library.booksChanged = { onMain.append(Thread.isMainThread) }
        await phone.library.identifyFiles()
        #expect(onMain == [true])
        phone.library.remove(phone.library.works[0])
    }

    @Test func removingSaysWhetherItLeavesYourOtherDevices() {
        #expect(!phone.backup.removedElsewhere([novel("Emma")]).isEmpty)
        #expect(phone.backup.removedElsewhere([Work(title: "Mine", downloadedFilename: "mine.epub")]).isEmpty)
        phone.backup.setCloud(false)
        #expect(phone.backup.removedElsewhere([novel("Emma")]).isEmpty)
    }

    /// The first sync after the update: nothing is lost on either.
    @Test func twoLibrariesBecomeOne() async {
        phone.library.add(novel("Emma"))
        phone.library.add(novel("Both"))
        mac.library.add(novel("Both"))
        mac.library.add(novel("Persuasion"))
        await settle(phone, mac)
        #expect(titles(phone) == ["Both", "Emma", "Persuasion"])
        #expect(titles(mac) == titles(phone))
    }

    @Test func removingABookRemovesItAndItsFileEverywhere() async throws {
        phone.library.add(novel("Emma"))
        await settle(phone, mac)
        let there = try #require(mac.library.works.first)
        let name = "\(UUID().uuidString).epub"
        try Data("x".utf8).write(to: Paths.books.appendingPathComponent(name))
        mac.library.setFile(name, for: there.id)

        phone.library.remove(phone.library.works[0])
        await settle(phone, mac)
        #expect(titles(mac).isEmpty && titles(phone).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: Paths.books.appendingPathComponent(name).path))
    }

    @Test func aBookAddedAgainStays() async {
        phone.library.add(novel("Emma"))
        await settle(phone, mac)
        phone.library.remove(phone.library.works[0])
        await settle(phone, mac)
        var again = novel("Emma")
        again.addedAt = .distantPast // a clock far behind
        mac.library.add(again)
        await settle(mac, phone)
        #expect(titles(phone) == ["Emma"] && titles(mac) == ["Emma"])
    }

    /// A chapter the other device found later does not bring the series back.
    @Test func aRemovedSeriesStaysGoneWhenTheOtherFoundMoreOfIt() async throws {
        for number in 1 ... 3 { phone.library.add(chapter(number)) }
        await settle(phone, mac)
        phone.library.removeSeries(key: try #require(chapter(1).seriesKey))
        mac.library.add(chapter(4))
        await settle(mac, phone)
        #expect(mac.library.works.isEmpty && phone.library.works.isEmpty)

        phone.library.add(chapter(1))
        await settle(phone, mac)
        #expect(mac.library.works.count == 1)
    }

    /// Added again on one before the other hears that it was removed.
    @Test func aSeriesRemovedAndAddedAgainKeepsTheOthersFiles() async throws {
        phone.library.add(chapter(1))
        await settle(phone, mac)
        mac.library.setFile("kept.cbz", for: mac.library.works[0].id)
        phone.library.removeSeries(key: try #require(chapter(1).seriesKey))
        phone.library.add(chapter(1))
        await settle(phone, mac)
        #expect(mac.library.works.map(\.downloadedFilename) == ["kept.cbz"])
        #expect(phone.library.works.count == 1)
    }

    /// And what the other finds and reads afterwards counts.
    @Test func aSeriesRemovedAndAddedAgainGoesOnGrowingOnTheOther() async throws {
        phone.library.add(chapter(1))
        await settle(phone, mac)
        phone.library.removeSeries(key: try #require(chapter(1).seriesKey))
        phone.library.add(chapter(1))
        await settle(phone, mac)

        mac.library.add(chapter(2))
        read(mac, to: 0.5)
        await settle(mac, phone)
        #expect(titles(mac) == ["Harbor 1", "Harbor 2"] && titles(phone) == titles(mac))
        #expect(phone.library.works.contains { $0.progress > 0.4 })
    }

    @Test func aLostLibraryComesBackRatherThanEmptyingTheOther() async {
        phone.library.add(novel("Emma"))
        await settle(phone, mac)
        phone.loseFiles()
        await settle(phone, mac)
        #expect(titles(phone) == ["Emma"] && titles(mac) == ["Emma"])
    }

    @Test func thePlaceReadLastWins() async throws {
        phone.library.add(chapter(1))
        await settle(phone, mac)
        read(phone, to: 0.5)
        await settle(phone, mac)
        #expect(abs(mac.library.works[0].progress - 0.5) < 0.03)

        // Opening is not reading, however late.
        let here = mac.library.works[0]
        read(phone, to: 0.8)
        mac.library.setPosition(progress: here.progress, locatorJSON: nil, for: here.id)
        mac.library.flushPosition()
        await settle(mac, phone)
        #expect(mac.library.works[0].progress > 0.75 && phone.library.works[0].progress > 0.75)

        // Going back on purpose is.
        phone.library.setFinished(false, for: [phone.library.works[0].id])
        await settle(phone, mac)
        #expect(mac.library.works[0].progress == 0)
    }

    /// One has the file, the other streams the pages.
    @Test func aPageIsThePageInAFileAndInAStream() async throws {
        phone.library.add(chapter(1))
        await settle(phone, mac)
        mac.library.setFile("one.cbz", for: mac.library.works[0].id)
        read(phone, to: 9.0 / 19)
        await settle(phone, mac)
        #expect(mac.library.works[0].place.page == 10)
        let saves = cloud.saves
        await settle(mac, phone)
        #expect(cloud.saves == saves, "They go on correcting each other")
        #expect(phone.library.works[0].place.page == 10)
    }

    @Test func nothingMovesWhileABookIsOpen() async {
        phone.library.add(chapter(1))
        await settle(phone, mac)
        read(phone, to: 0.5)
        mac.isReading = true
        await settle(phone, mac)
        #expect(mac.library.works[0].progress == 0)
        mac.isReading = false
        await settle(mac)
        #expect(mac.library.works[0].progress > 0.4)
    }

    @Test func aBookWaitsForItsServer() async {
        phone.library.add(novel("Emma"))
        phone.library.add(novel("Away", host: "away.test"))
        await settle(phone, mac)
        #expect(titles(mac) == ["Emma"])
        #expect(titles(phone) == ["Away", "Emma"], "Having no server is not removing")
        mac.library.addSource(CatalogSource(name: "Away", rootURL: URL(string: "https://away.test/opds")!), password: nil)
        await settle(mac)
        #expect(titles(mac) == ["Away", "Emma"])
    }

    @Test func anotherAppleAccountLosesNothing() async {
        phone.library.add(novel("Emma"))
        phone.library.remove(phone.library.works[0])
        await settle(phone)
        cloud.switchAccount(to: "theirs")
        #expect(phone.library.removedBooks.isEmpty == false)
        await settle(phone)
        #expect(phone.library.removedBooks.isEmpty)
    }

    @Test func aRatingWaitingForTheBookIsThere() async {
        phone.library.add(novel("Emma"))
        // As the profile's copy brings it, before the book.
        mac.library.restoreRatings(phone.library.works[0].backupKeys.prefix(1).reduce(into: [:]) { $0[$1] = 4.5 })
        await settle(phone, mac)
        #expect(mac.library.works.first?.rating == 4.5)
    }

    @Test func aRelaunchForgetsNothing() async {
        phone.library.add(novel("Emma"))
        await settle(phone, mac)
        phone.library.remove(phone.library.works[0])
        phone.relaunch()
        await settle(mac, phone)
        await settle(mac)
        #expect(mac.library.works.isEmpty)
    }

    /// iCloud takes no more than a megabyte. Written the way a catalog does,
    /// with an id for each chapter that does not compress.
    @Test func aBigLibraryFits() throws {
        var library = SyncedLibrary()
        for series in 0 ..< 25 {
            for number in 1 ... 400 {
                let id = UUID().uuidString.lowercased()
                var work = Work(
                    kind: .comic, title: "Series \(series) \(number)", summary: "Chapter \(number) of a long story.",
                    coverURL: URL(string: "https://home.test/covers/\(id).jpg"),
                    acquisitionURL: URL(string: "https://home.test/files/Series%20\(series)/\(id).cbz"), entryID: "urn:uuid:\(id)",
                    streamTemplate: "https://home.test/pages/\(id)?page={pageNumber}", streamPageCount: 40,
                    seriesTitle: "Series \(series)", seriesOrder: Double(number)
                )
                if number < 100 { work.progress = 1; work.lastOpenedAt = .now }
                library.books[work.syncKey!] = SyncedBook(work)
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(library)
        let packed = try (data as NSData).compressed(using: .zlib).count
        #expect(packed < 900_000)
    }

    // MARK: Pieces

    private func titles(_ device: Device) -> [String] { device.library.works.map(\.title).sorted() }

    private func read(_ device: Device, to progress: Double) {
        device.library.setPosition(progress: progress, locatorJSON: nil, for: device.library.works[0].id)
        device.library.flushPosition()
    }

    private func novel(_ title: String, host: String = "home.test") -> Work {
        Work(title: title, acquisitionURL: URL(string: "https://\(host)/files/\(title).epub"), entryID: "id-\(title)")
    }

    /// A file added by hand.
    private func own(_ title: String, file: String = "file:mine") -> Work {
        var work = Work(title: title, downloadedFilename: "\(title).epub")
        work.fileID = file
        return work
    }

    private func chapter(_ number: Int) -> Work {
        Work(
            kind: .comic, title: "Harbor \(number)", entryID: "harbor-\(number)",
            streamTemplate: "https://home.test/pages/harbor/\(number)-{pageNumber}", streamPageCount: 20,
            seriesTitle: "Harbor", seriesOrder: Double(number)
        )
    }

    /// The library's own record; there is nobody's profile to keep here.
    @MainActor
    private final class Device {
        private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        private let defaults = UserDefaults.empty()
        private let cloud: MemoryCloud
        var isReading = false
        private(set) var library: LibraryStore!
        private(set) var backup: ProfileBackup!

        init(_ cloud: MemoryCloud) {
            self.cloud = cloud
            launch()
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        private func launch() {
            try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let history = ProfileHistory(defaults: defaults)
            library = LibraryStore(file: folder.appendingPathComponent("library.json"), history: history)
            if library.sources.isEmpty {
                library.addSource(CatalogSource(name: "Home", rootURL: URL(string: "https://home.test/opds")!), password: nil)
            }
            backup = ProfileBackup(
                store: library, clubs: ClubStore(history: history), photo: ProfilePhoto(folder: folder),
                cloud: profiles, library: cloud, history: history, isReading: { [weak self] in self?.isReading ?? false }
            )
        }

        private lazy var profiles = ProfileOf(cloud)

        func relaunch() {
            library.finishWriting()
            launch()
        }

        func loseFiles() {
            library.finishWriting()
            try? FileManager.default.removeItem(at: folder)
            launch()
        }

        func sync() async { await backup.syncCloud() }
    }

    /// A profile record nobody else sees, on the same account.
    @MainActor
    private final class ProfileOf: ProfileCloud {
        private let shared: MemoryCloud
        private let own = MemoryCloud()
        init(_ shared: MemoryCloud) { self.shared = shared }
        func account() async throws -> String? { try await shared.account() }
        func fetch() async throws -> CloudProfile.Copy? { try await own.fetch() }
        func save(_ data: Data, over previous: CloudProfile.Copy?) async throws -> CloudProfile.Copy { try await own.save(data, over: previous) }
        func delete() async throws { try await own.delete() }
    }
}
