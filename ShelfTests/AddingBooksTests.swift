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
}
