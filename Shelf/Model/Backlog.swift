import Foundation

/// A title you mean to read, kept from a search of your sources: one
/// item of the Profile's Backlog.
///
/// It is the catalog's own entry, saved whole, and where it came from,
/// not a copy of the book. Nothing is downloaded until you ask for it
/// on its page, so the Backlog can hold more than the phone has room
/// for, and a title from a friend's Kavita sits beside one from your
/// own server.
///
/// It leaves the Backlog once the book is finished on your shelf:
/// `backlogUnread` asks the shelf each time the Profile draws.
struct BacklogItem: Codable, Identifiable, Hashable {
    /// The source's address and the title: the same title from two
    /// catalogs is two items, and the same one twice is one. The
    /// address rather than the source's id, because a source added
    /// again after a reinstall gets a new id and the same address.
    var id: String
    var sourceID: UUID
    /// What the source was called, for when it is no longer on this
    /// phone and the item still needs to say where it was.
    var sourceName: String
    var sourceURL: URL
    /// The entry as the catalog gave it: the chapter that leads a
    /// series, or the book.
    var entry: OPDSEntry
    /// The series, when the title is a run of chapters.
    var series: String?
    /// Where a series' chapters can be listed from: the catalog's
    /// search for its name. A catalog has no page for a series found
    /// in a search, only files that name it.
    var feed: URL?
    var addedAt: Date

    init(_ finding: CatalogFinding, feed: URL? = nil, at date: Date = .now) {
        id = Self.id(for: finding)
        sourceID = finding.source.id
        sourceName = finding.source.name
        sourceURL = finding.source.rootURL
        entry = finding.lead
        series = finding.series
        self.feed = feed
        addedAt = date
    }

    static func id(for finding: CatalogFinding) -> String {
        "\(finding.source.rootURL.absoluteString)#\(finding.series ?? finding.lead.id)"
    }

    var title: String { series ?? entry.title }
    var isSeries: Bool { series != nil }

    /// Its source on this phone: the same one, else one at the same
    /// address.
    func source(in sources: [CatalogSource]) -> CatalogSource? {
        sources.first { $0.id == sourceID } ?? sources.first { $0.rootURL == sourceURL }
    }

    /// The item as the profile backup keeps it: the blurb cut to its
    /// first 600 characters, so a long Backlog still fits in what a
    /// server accepts for a profile. Everything else is kept whole.
    var forBackup: BacklogItem {
        guard let summary = entry.summary, summary.count > 600 else { return self }
        var copy = self
        copy.entry.summary = String(summary.prefix(600)) + "…"
        return copy
    }
}

extension LibraryStore {
    /// The Backlog's item for a search result, if it is in there.
    func backlogItem(for finding: CatalogFinding) -> BacklogItem? {
        let id = BacklogItem.id(for: finding)
        return backlog.first { $0.id == id }
    }

    /// The Backlog as the Profile shows it: what you have not finished.
    var backlogUnread: [BacklogItem] {
        backlog.filter { !hasFinished($0.entry, series: $0.series) }
    }

    /// What the shelf has of a title a catalog lists: the book, or the
    /// series' chapters. Matched as Discover matches them: the
    /// catalog's entry id or file for a book; the series' key, else
    /// its name, for a series.
    func copies(of entry: OPDSEntry, series: String?) -> [Work] {
        if let series {
            if let key = entry.seriesKey {
                let found = works.filter { $0.seriesKey == key }
                if !found.isEmpty { return found }
            }
            return works.filter { $0.seriesTitle?.localizedCaseInsensitiveCompare(series) == .orderedSame }
        }
        let file = entry.acquisitionLink?.href
        return works.filter { work in
            (!entry.id.isEmpty && work.entryID == entry.id) || (file != nil && work.acquisitionURL == file)
        }
    }

    /// Whether you have finished this title on your shelf: the book,
    /// or every chapter of the series the shelf has.
    func hasFinished(_ entry: OPDSEntry, series: String?) -> Bool {
        let copies = copies(of: entry, series: series)
        return !copies.isEmpty && copies.allSatisfy { $0.progress >= ProfileTitle.done }
    }
}
