import Foundation
import UIKit
import ReadiumShared
import UniformTypeIdentifiers

/// Taking a file from elsewhere on the Mac into the library.
///
/// The point of this is the books no server of ours will ever carry.
/// `lnreader` fetches light novels and nothing else; a copy of *When
/// Breath Becomes Air* you already own is a file in Finder, and without
/// this there was no way in short of putting it on the server by hand.
///
/// Two things it does that a plain copy would not.
///
/// It reads the metadata rather than the file name. A book imported as
/// `when_breath_becomes_air_epub_final(2)` is a book you will not find
/// again, and every EPUB already carries its own title and author.
/// Only when the file refuses to open does the name get used, and then
/// it is tidied.
///
/// And it never overwrites. Two files of the same name are two books,
/// not one book twice, so the second gets a numbered name of its own.
enum BookImport {
    /// What the picker will offer. Comic archives have no system type,
    /// so CBZ is declared by its extension and `.zip` is allowed
    /// alongside it — half the CBZs in the world are named `.zip`, and
    /// the parser decides what a file really is by looking inside it.
    static var readableTypes: [UTType] {
        [
            .epub,
            UTType(filenameExtension: "cbz") ?? .zip,
            .zip,
        ]
    }

    enum Failure: LocalizedError {
        case unreadable(String)
        case noRoom(String)

        var errorDescription: String? {
            switch self {
            case let .unreadable(name): "Couldn’t open \(name). Shelf opens EPUB and CBZ files."
            case let .noRoom(name): "There’s no room on this Mac for \(name)."
            }
        }
    }

    /// Copies a picked file into the library and returns the work it
    /// became. Throws when the file cannot be copied, or is a zip of
    /// something else.
    static func incorporate(_ picked: URL) async throws -> Work {
        // A file handed over by the document picker lives outside this
        // app's sandbox and is readable only between these two calls.
        let scoped = picked.startAccessingSecurityScopedResource()
        defer { if scoped { picked.stopAccessingSecurityScopedResource() } }

        // The file a link leads to, since copying a link copies only the
        // link. A folder is neither format, and copying one takes all of it.
        let original = picked.resolvingSymlinksInPath()
        guard try original.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw Failure.unreadable(picked.lastPathComponent)
        }
        let destination = uniqueDestination(for: picked.lastPathComponent)
        try copy(original, to: destination)

        let fallbackTitle = tidied(picked.deletingPathExtension().lastPathComponent)

        // Opened once, purely to ask it what it is. If that fails the
        // file still goes in the library under its file name: it may
        // be a format Readium reads later, and a book you can see and
        // delete beats one that vanished with a message. Not a `.zip`,
        // though: most of those were never a book.
        guard
            let fileURL = FileURL(url: destination),
            let publication = try? await PublicationFactory.open(fileURL)
        else {
            if picked.pathExtension.lowercased() == "zip" {
                try FileManager.default.removeItem(at: destination)
                throw Failure.unreadable(picked.lastPathComponent)
            }
            var work = Work(
                kind: kind(forExtension: picked.pathExtension),
                title: fallbackTitle,
                downloadedFilename: destination.lastPathComponent
            )
            work.sourceRef = await SourceRef.of(work, at: destination)
            work.fileID = await fingerprint(of: destination, ref: work.sourceRef)
            return work
        }

        let title = publication.metadata.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let author = publication.metadata.authors.first?.name

        var work = Work(
            kind: publication.isComic ? .comic : .book,
            title: (title?.isEmpty == false ? title! : fallbackTitle),
            author: author,
            summary: publication.metadata.description,
            language: publication.metadata.languages.first,
            downloadedFilename: destination.lastPathComponent
        )
        // The book's own cover, kept as the picture the library shows:
        // a file from the Mac has no catalog to ask for one.
        work.customCover = await savedCover(of: publication)
        work.sourceRef = await SourceRef.of(work, at: destination)
        work.fileID = await fingerprint(of: destination, ref: work.sourceRef)
        return work
    }

    /// The book here whose file is the same as this one, byte for byte.
    static func copy(of picked: URL, in works: [Work]) async -> Work.ID? {
        let files = works.compactMap { work in work.fileURL.map { (id: work.id, file: $0) } }
        return await Task.detached {
            let scoped = picked.startAccessingSecurityScopedResource()
            defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
            let picked = picked.resolvingSymlinksInPath()
            func size(_ file: URL) -> Int? { try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize }
            guard let wanted = size(picked) else { return nil }
            return files.first {
                size($0.file) == wanted && FileManager.default.contentsEqual(atPath: $0.file.path, andPath: picked.path)
            }?.id
        }.value
    }

    /// The ref already is one when nobody stamped the file.
    private static func fingerprint(of file: URL, ref: String?) async -> String? {
        if let ref, SourceRef.isFingerprint(ref) { return ref }
        return await SourceRef.fingerprint(of: file)
    }

    /// Adds a picked file only if it is the edition with this ref, for
    /// someone sent a copy of the book their group reads. Nil when it is
    /// another one, and nothing is kept.
    static func incorporate(_ picked: URL, matching ref: String) async throws -> Work? {
        let work = try await incorporate(picked)
        if work.sourceRef == ref { return work }
        if let file = work.fileURL { try? FileManager.default.removeItem(at: file) }
        if let cover = work.customCover { try? FileManager.default.removeItem(at: Paths.covers.appendingPathComponent(cover)) }
        return nil
    }

    /// The publication's cover written to `Paths.covers`, by the name
    /// it is saved under, or nil if it has none.
    static func savedCover(of publication: Publication) async -> String? {
        guard case let .success(image?) = await publication.coverFitting(maxSize: CGSize(width: 2048, height: 2048)),
              let data = image.jpegData(compressionQuality: 0.85)
        else { return nil }
        let name = "\(UUID().uuidString).jpg"
        guard (try? data.write(to: Paths.covers.appendingPathComponent(name), options: .atomic)) != nil else { return nil }
        return name
    }

    /// A copy that stops partway, for want of room, leaves nothing behind.
    private static func copy(_ file: URL, to destination: URL) throws {
        do {
            try FileManager.default.copyItem(at: file, to: destination)
        } catch {
            let code = (error as? CocoaError)?.code
            if code != .fileWriteFileExists { try? FileManager.default.removeItem(at: destination) }
            if code == .fileWriteOutOfSpace {
                throw Failure.noRoom(file.lastPathComponent)
            }
            throw error
        }
    }

    // MARK: Naming

    /// A free name in the books directory, numbering rather than
    /// replacing when one is taken.
    private static func uniqueDestination(for filename: String) -> URL {
        let base = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        var candidate = Paths.books.appendingPathComponent(filename)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let numbered = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            candidate = Paths.books.appendingPathComponent(numbered)
            n += 1
        }
        return candidate
    }

    /// Underscores and dots back into spaces, for the case where the
    /// file name is all we have.
    private static func tidied(_ name: String) -> String {
        let spaced = name
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: ".", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        let words = spaced.split(separator: " ").filter { !$0.isEmpty }
        return words.isEmpty ? name : words.joined(separator: " ")
    }

    private static func kind(forExtension ext: String) -> WorkKind {
        ["cbz", "cbr", "cb7"].contains(ext.lowercased()) ? .comic : .book
    }
}
