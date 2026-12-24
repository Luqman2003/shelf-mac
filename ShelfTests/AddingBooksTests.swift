import Foundation
import Testing
@testable import Shelf

/// Files added from the Mac: what is kept, and what is said about the rest.
@MainActor
struct AddingBooksTests {
    private let folder: URL
    private let store: LibraryStore

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = LibraryStore(file: folder.appendingPathComponent("library.json"))
    }

    private func file(_ name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data("not a book".utf8).write(to: url)
        return url
    }

    private func isInBooks(_ file: URL) -> Bool {
        FileManager.default.fileExists(atPath: Paths.books.appendingPathComponent(file.lastPathComponent).path)
    }

    @Test func aZipOfSomethingElseLeavesNothingBehind() async throws {
        let zip = try file("photos-\(UUID()).zip")
        await #expect(throws: BookImport.Failure.self) { try await BookImport.incorporate(zip) }
        #expect(!isInBooks(zip))
    }

    @Test func oneBadFileDoesNotStopTheRest() async throws {
        let zip = try file("photos-\(UUID()).zip")
        let book = try file("dracula-\(UUID()).epub")
        let adder = BookAdder()
        await adder.add([zip, book], to: store)
        defer { store.works.compactMap(\.fileURL).forEach { try? FileManager.default.removeItem(at: $0) } }

        #expect(store.works.count == 1)
        #expect(adder.added == store.works.first?.id)
        #expect(adder.failure?.contains(zip.lastPathComponent) == true)
    }

    @Test func severalBooksDoNotPickOneToShow() async throws {
        let adder = BookAdder()
        await adder.add([try file("a-\(UUID()).epub"), try file("b-\(UUID()).epub")], to: store)
        defer { store.works.compactMap(\.fileURL).forEach { try? FileManager.default.removeItem(at: $0) } }

        #expect(store.works.count == 2)
        #expect(adder.added == nil)
        #expect(adder.failure == nil)
    }

    @Test func aBookOpenedTwiceFromFinderIsAddedOnce() async throws {
        let adder = BookAdder()
        let book = try file("dracula-\(UUID()).epub")
        defer { store.works.compactMap(\.fileURL).forEach { try? FileManager.default.removeItem(at: $0) } }

        await adder.open(book, in: store).value
        #expect(store.works.count == 1)
        #expect(adder.toShow == store.works.first?.id)
        // Its page, rather than its place on the shelf.
        #expect(adder.added == nil)

        adder.hasShown()
        await adder.open(book, in: store).value
        #expect(store.works.count == 1)
        #expect(adder.toShow == store.works.first?.id)
    }

    @Test func severalBooksOpenedTogetherAreAllAdded() async throws {
        let adder = BookAdder()
        defer { store.works.compactMap(\.fileURL).forEach { try? FileManager.default.removeItem(at: $0) } }
        for name in ["a", "b", "c"] {
            let url = try file("\(name)-\(UUID()).epub")
            try Data("book \(name)".utf8).write(to: url)
            adder.open(url, in: store)
        }
        await adder.open(try file("photos-\(UUID()).zip"), in: store).value
        #expect(store.works.count == 3)
        #expect(adder.toShow == nil)
        #expect(adder.failure != nil)
    }

    @Test func finderOffersShelfForBooks() throws {
        let types = try #require(Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]])
        #expect(types.allSatisfy { $0["LSHandlerRank"] as? String == "Alternate" })
        #expect(types.contains { ($0["LSItemContentTypes"] as? [String]) == ["org.idpf.epub-container"] })
        #expect(types.contains { ($0["CFBundleTypeExtensions"] as? [String]) == ["cbz"] })
    }
}
