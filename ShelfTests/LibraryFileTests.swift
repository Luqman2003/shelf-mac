import Foundation
import Testing
@testable import Shelf

/// The library's file: what is on the shelf must outlive a file that does
/// not open and a disk that does not take it.
@MainActor
struct LibraryFileTests {
    private let folder: URL
    private var file: URL { folder.appendingPathComponent("library.json") }

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func files() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path)
    }

    @Test func booksComeBack() {
        let store = LibraryStore(file: file)
        store.add(Work(title: "Dracula"))
        store.finishWriting()

        let next = LibraryStore(file: file)
        #expect(next.works.map(\.title) == ["Dracula"])
        #expect(next.unreadableFile == nil)
    }

    /// A server's id names its password in the Keychain.
    @Test func aServerKeepsItsIDAndOneSharingItGetsItsOwn() {
        let server = CatalogSource(name: "Home", rootURL: URL(string: "https://home.example")!)
        let store = LibraryStore(file: file)
        store.addSource(server, password: nil)
        store.addSource(server, password: nil)
        store.finishWriting()

        let next = LibraryStore(file: file).sources
        #expect(next.first?.id == server.id)
        #expect(Set(next.map(\.id)).count == 2)
    }

    @Test(arguments: ["", "{\"works\": [", "{\"works\": 1, \"sources\": []}"])
    func aLibraryThatDoesNotOpenIsKept(contents: String) throws {
        try Data(contents.utf8).write(to: file)

        let store = LibraryStore(file: file)
        store.add(Work(title: "Dracula"))
        store.finishWriting()

        let kept = try #require(store.unreadableFile)
        #expect(try String(contentsOf: kept, encoding: .utf8) == contents)
        #expect(LibraryStore(file: file).works.map(\.title) == ["Dracula"])
    }

    @Test func aFirstLaunchHasNothingToKeep() throws {
        #expect(LibraryStore(file: file).unreadableFile == nil)
        #expect(try files().isEmpty)
    }

    @Test func aFailedSaveIsReportedAndTriedAgain() async throws {
        let store = LibraryStore(file: file)
        try FileManager.default.removeItem(at: folder)
        store.add(Work(title: "Dracula"))
        try await until { store.saveFailed }

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store.finishWriting()
        try await until { !store.saveFailed }
        #expect(LibraryStore(file: file).works.map(\.title) == ["Dracula"])
    }

    private func until(_ done: () -> Bool) async throws {
        for _ in 0 ..< 100 where !done() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(done())
    }
}
