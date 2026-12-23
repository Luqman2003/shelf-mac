import Foundation

/// The grid's last full read of each catalog, kept in Caches so the
/// next launch can draw it at once.
///
/// OPDShelf sends its feeds with no `ETag`, `Last-Modified` or
/// `Cache-Control`, so URLCache cannot ask whether a page changed and
/// every launch read all thirty-odd pages again. This keeps what they
/// said, with a `Mark` of what the catalog looked like then, and the
/// grid reads the pages again only when the mark no longer matches.
///
/// Caches, not Application Support: losing it costs one slow launch,
/// and the system may take it back when the Mac is short of room.
enum DiscoverCache {
    struct Kept: Codable {
        /// Which catalog this was read from. A source whose address was
        /// edited keeps its id, and must not be shown another server's
        /// titles.
        var root: String
        var url: URL
        var label: String
        var last: URL?
        var entries: [OPDSEntry]
        var mark: Mark
    }

    /// What says a catalog has changed since it was read, taken from
    /// the root (which Discover asks for anyway) and the list's first
    /// page (one request, read alongside it).
    ///
    /// OPDShelf dates each of the root's menu entries by its newest
    /// file and counts the books in its text, so a chapter added,
    /// removed or rewritten anywhere moves `listed`. The first page's
    /// total and entries are there for catalogs whose menu says less:
    /// they still catch a count that moved or a first page that did.
    struct Mark: Codable, Equatable {
        var listed: String?
        var total: Int?
        var last: String?
        var head: [String]

        init(root: OPDSFeed, url: URL, first: OPDSFeed) {
            listed = root.navigation
                .first { $0.subsectionLink?.href.absoluteString == url.absoluteString }
                .map { "\($0.updated ?? "")|\($0.summary ?? "")" }
            total = first.total
            last = first.lastPageURL?.absoluteString
            head = first.readable.map { "\($0.id)|\($0.updated ?? "")" }
        }
    }

    private static let folder: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Discover", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    // The version is in the name so a later shape of `Kept` starts over
    // rather than failing to decode the old one on every launch.
    private static func file(for id: UUID) -> URL {
        folder.appendingPathComponent("\(id.uuidString)-v1.json")
    }

    /// Off the main actor: sixteen hundred entries take long enough to
    /// decode to drop a frame.
    static func read(_ source: CatalogSource) async -> Kept? {
        let file = file(for: source.id)
        let root = source.rootURL.absoluteString
        return await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: file),
                  let kept = try? JSONDecoder().decode(Kept.self, from: data),
                  kept.root == root
            else { return nil }
            return kept
        }.value
    }

    static func write(_ kept: Kept, for source: CatalogSource) async {
        let file = file(for: source.id)
        await Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(kept) else { return }
            try? data.write(to: file, options: .atomic)
        }.value
    }

    static func forget(_ source: CatalogSource) {
        try? FileManager.default.removeItem(at: file(for: source.id))
    }

    /// Deletes what was kept for servers no longer here. 2.0 to 2.1.1 left
    /// a file behind at every launch.
    static func tidy(keeping sources: [CatalogSource], in folder: URL = folder) {
        let kept = Set(sources.map { file(for: $0.id).lastPathComponent })
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where !kept.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
