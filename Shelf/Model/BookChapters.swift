import Foundation
import Observation
import ReadiumShared

/// Where each chapter of a book starts, 0...1, by its source ref.
///
/// A group's server is told only how far through you are, never which
/// chapter, so "Chapter 18 of 31" beside somebody is worked out here,
/// from this phone's copy of the same edition. Finding the chapters
/// means walking the whole book, so they are kept once found.
@MainActor @Observable
final class BookChapters {
    static let shared = BookChapters()

    private var starts: [String: [Double]] = [:]
    @ObservationIgnored private var looking: Set<String> = []

    private var file: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("chapters.json")
    }

    private init() {
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([String: [Double]].self, from: data) {
            starts = saved
        }
    }

    func keep(_ marks: [ChapterMark], for ref: String?) {
        guard let ref, !marks.isEmpty else { return }
        let found = ChapterMark.counted(marks).map(\.start)
        guard starts[ref] != found else { return }
        starts[ref] = found
        if let data = try? JSONEncoder().encode(starts) { try? data.write(to: file, options: .atomic) }
    }

    /// Looks in a downloaded book that has not been opened since
    /// chapters were kept.
    func find(in work: Work) async {
        guard let ref = work.sourceRef, starts[ref] == nil, looking.insert(ref).inserted,
              let path = work.fileURL, let url = FileURL(url: path),
              let publication = try? await PublicationFactory.open(url), !publication.isComic,
              let links = try? await publication.tableOfContents().get(),
              let grouped = try? await publication.positionsByReadingOrder().get()
        else { return }
        keep(ChapterMark.build(
            contents: TOCEntry.flatten(links),
            readingOrder: publication.readingOrder,
            positionsByResource: grouped
        ), for: ref)
    }

    /// "Chapter 2 of 31" for somebody this far through, or nil when this
    /// phone has never seen the book's chapters.
    func label(_ progress: Double, in ref: String) -> String? {
        starts[ref].flatMap { Self.label(progress, starts: $0) }
    }

    nonisolated static func label(_ progress: Double, starts: [Double]) -> String? {
        guard starts.count > 1 else { return nil }
        let at = max(starts.filter { $0 <= progress + 0.0001 }.count, 1)
        return "Chapter \(at) of \(starts.count)"
    }
}
