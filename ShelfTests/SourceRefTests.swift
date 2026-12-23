import Foundation
import Testing
@testable import Shelf

/// Which edition a file with no stamp is: what lets a group read a book
/// its members added themselves.
struct SourceRefTests {
    private func file(_ text: String, _ name: String = "book.epub") throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    /// A fixed value: groups keep these on the server, so one that
    /// changed with an app update would lose everyone's book.
    @Test func theFingerprintIsTheFilesSHA256() async throws {
        let ref = await SourceRef.fingerprint(of: try file("abc"))
        #expect(ref == "file:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test func theNameDoesNotMatterAndTheContentsDo() async throws {
        let mine = await SourceRef.fingerprint(of: try file("same", "book.epub"))
        let renamed = await SourceRef.fingerprint(of: try file("same", "book (2).epub"))
        let edited = await SourceRef.fingerprint(of: try file("Same", "book.epub"))
        #expect(mine == renamed)
        #expect(mine != edited)
    }

    @Test func longFilesAreReadToTheEnd() async throws {
        let long = String(repeating: "a", count: 3 << 20)
        let one = await SourceRef.fingerprint(of: try file(long + "1"))
        let two = await SourceRef.fingerprint(of: try file(long + "2"))
        #expect(one != nil)
        #expect(one != two)
    }

    @Test func aMissingFileHasNone() async {
        #expect(await SourceRef.fingerprint(of: URL(fileURLWithPath: "/nowhere/book.epub")) == nil)
    }

    /// The whole series would take this one chapter's fingerprint.
    @Test func aChapterOfASeriesHasNone() async throws {
        let url = try file("chapter", "1.cbz")
        var chapter = Work(kind: .comic, title: "Chapter 1")
        #expect(await SourceRef.of(chapter, at: url) != nil)
        chapter.seriesTitle = "A Series"
        #expect(await SourceRef.of(chapter, at: url) == nil)
    }

    @Test func anAddedFileCanBeSuggested() async throws {
        let work = try await BookImport.incorporate(try file("mine \(UUID())"))
        defer { work.fileURL.map { try? FileManager.default.removeItem(at: $0) } }
        #expect(work.sourceRef.map(SourceRef.isFingerprint) == true)
    }

    @Test func onlyTheGroupsFileIsKept() async throws {
        let url = try file("the group's \(UUID())", "group-\(UUID()).epub")
        let ref = try #require(await SourceRef.fingerprint(of: url))
        let kept = try #require(try await BookImport.incorporate(url, matching: ref))
        defer { kept.fileURL.map { try? FileManager.default.removeItem(at: $0) } }
        #expect(kept.sourceRef == ref)

        let other = try file("another copy", "other-\(UUID()).epub")
        #expect(try await BookImport.incorporate(other, matching: ref) == nil)
        #expect(!FileManager.default.fileExists(atPath: Paths.books.appendingPathComponent(other.lastPathComponent).path))
    }

    /// A backup names a book by its steadiest key, and another phone's
    /// copy of it can be a different file.
    @Test func ratingsAreNotKeptUnderAFingerprint() {
        var work = Work(title: "Dracula")
        work.sourceRef = "file:abc"
        #expect(work.backupKey == "title:dracula|")
        work.sourceRef = "novels:/dracula"
        #expect(work.backupKey == "ref:novels:/dracula")
    }
}

/// A chapter's stamp read out of a zip on a server, a range at a time.
struct RemoteStampTests {
    private static let xml = Data("<ComicInfo><shelf:SourceRef>1:42</shelf:SourceRef></ComicInfo>".utf8)

    /// A zip of one stored file, as its table of contents describes it.
    private func zip(size: Int = xml.count, directoryOffset: Int? = nil) -> Data {
        func bytes(_ value: Int, _ count: Int) -> Data { Data((0 ..< count).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }) }
        let name = Data("ComicInfo.xml".utf8)
        let local = bytes(0x0403_4B50, 4) + Data(count: 22) + bytes(name.count, 2) + bytes(0, 2) + name + Self.xml
        let directory = bytes(0x0201_4B50, 4) + Data(count: 16) + bytes(size, 4) + bytes(size, 4)
            + bytes(name.count, 2) + Data(count: 16) + name
        let end = bytes(0x0605_4B50, 4) + Data(count: 8) + bytes(directory.count, 4)
            + bytes(directoryOffset ?? local.count, 4) + bytes(0, 2)
        return local + directory + end
    }

    private func stamp(in zip: Data) async -> String? {
        await SourceRef.readRemote { range in
            let parts = range.split(separator: "-", omittingEmptySubsequences: false)
            guard let from = Int(parts[0]) else { return (zip, zip.count) }
            guard let to = Int(parts[1]), from <= to, from < zip.count else { return nil }
            return (zip.subdata(in: from ..< min(to + 1, zip.count)), zip.count)
        }
    }

    @Test func theStampIsRead() async {
        #expect(await stamp(in: zip()) == "1:42")
    }

    @Test(arguments: [0, 1, 50, 5000, 0xFFFF_FFFE])
    func aWrongDirectoryOffsetHasNoStamp(offset: Int) async {
        #expect(await stamp(in: zip(directoryOffset: offset)) == nil)
    }

    @Test(arguments: [Int.min, -1, 10])
    func aFileSmallerThanItsEndHasNoStamp(total: Int) async {
        #expect(await SourceRef.readRemote { _ in (zip(), total) } == nil)
    }

    @Test(arguments: [100_000, 0xFFFF_FFFF])
    func aWrongSizeHasNoStamp(size: Int) async {
        #expect(await stamp(in: zip(size: size)) == nil)
    }
}
