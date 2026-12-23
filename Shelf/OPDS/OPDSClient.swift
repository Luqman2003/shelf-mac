import Foundation

/// Fetches and parses OPDS feeds, and downloads EPUBs.
struct OPDSClient {
    enum ClientError: Error, LocalizedError {
        case unauthorized
        /// Refused at an address that was not sent the password, because
        /// it is not the one the reader signed in to.
        case unauthorizedElsewhere(URL)
        case http(Int)
        case unreadableType(String?)

        /// A sign-in problem, which trying again will not fix.
        var isRefusal: Bool {
            switch self {
            case .unauthorized, .unauthorizedElsewhere: true
            case .http, .unreadableType: false
            }
        }

        var errorDescription: String? {
            switch self {
            case .unauthorized:
                "Wrong username or password."
            case let .unauthorizedElsewhere(url):
                "This server keeps its books at \(url.origin ?? url.absoluteString), and Shelf only sends your password to the address you added. If that’s your server too, make it the address in Discover › Servers › Edit."
            case let .http(code):
                "This server isn’t working right now. Try again later. (Error \(code))"
            case .unreadableType:
                "Shelf can’t open this kind of file."
            }
        }
    }

    let source: CatalogSource
    /// A password being tried, before the source is kept and it goes in
    /// the Keychain.
    var trying: String?

    private func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue(
            "application/atom+xml;profile=opds-catalog, application/atom+xml, */*",
            forHTTPHeaderField: "Accept"
        )
        if let header = authorization(for: url) {
            request.setValue(header, forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func authorization(for url: URL) -> String? {
        guard let trying, let username = source.username else { return source.authorization(for: url) }
        return source.serves(url) ? CatalogSource.basic(username, trying) : nil
    }

    /// Fetch a feed. Pass nil for the catalog root.
    func feed(at url: URL? = nil) async throws -> OPDSFeed {
        let target = url ?? source.rootURL
        let (data, response) = try await URLSession.app.data(for: request(target))
        try check(response)
        let feed = try OPDSParser(baseURL: target).parse(data)
        // Here rather than in each screen, so Discover, Folders and
        // search all see Gutenberg's books as books.
        return Gutenberg.serves(target) ? Gutenberg.books(in: feed) : feed
    }

    /// Raw bytes from an address this catalog gave.
    ///
    /// For the documents that are part of a catalog without being
    /// feeds — an OpenSearch description, say. Going through the client
    /// rather than `URLSession` directly is what keeps the catalog's
    /// password on the one code path that is allowed to send it.
    func data(at url: URL) async throws -> Data {
        let (data, response) = try await URLSession.app.data(for: request(url))
        try check(response)
        return data
    }

    /// Download a publication into the Books directory and return its
    /// filename.
    func download(_ entry: OPDSEntry) async throws -> String {
        guard let link = entry.acquisitionLink else { throw ClientError.unreadableType(nil) }
        return try await download(
            from: link.href,
            named: Self.filename(for: entry, link: link)
        )
    }

    /// Download a file this app already knows the address of.
    ///
    /// For a shelf item that has been read by streaming and is now
    /// wanted offline. The feed entry it came from is long gone by
    /// then — only the `Work` is left — so this takes the URL rather
    /// than an entry.
    func download(from url: URL, named filename: String) async throws -> String {
        let (temp, response) = try await URLSession.app.download(for: request(url))
        try check(response)

        // A catalogue that labels its files correctly is a catalogue
        // we can check. Plenty do not, and `octet-stream` or a missing
        // header is not a reason to refuse a file the reader may well
        // open — so only a type we positively recognise as wrong gets
        // turned away.
        if let type = (response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Type")?
            .split(separator: ";").first.map(String.init),
           !Self.acceptedTypes.contains(type)
        {
            throw ClientError.unreadableType(type)
        }

        let destination = Paths.books.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temp, to: destination)
        return filename
    }

    /// What a server may say a publication is. Zip and octet-stream
    /// are here because a CBZ is a zip and many servers say so.
    private static let acceptedTypes: Set<String> = [
        "application/epub+zip",
        "application/octet-stream",
        "application/zip",
        "application/vnd.comicbook+zip",
        "application/vnd.comicbook-rar",
        "application/x-cbz",
        "application/x-cbr",
    ]

    private func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        switch http.statusCode {
        case 200 ..< 300: return
        case 401, 403:
            // Where the answer came from, which a redirect can change.
            // `URLSession` drops the password when one does.
            if let url = http.url, !source.serves(url), authorization(for: source.rootURL) != nil {
                throw ClientError.unauthorizedElsewhere(url)
            }
            throw ClientError.unauthorized
        default: throw ClientError.http(http.statusCode)
        }
    }

    /// A filesystem-safe, collision-resistant name for the downloaded file.
    /// A filename for something already on the shelf.
    ///
    /// Same shape as the entry form — the work's id stands in for the
    /// entry's, and the extension comes off the URL, since a `Work`
    /// kept no link.
    static func filename(for work: Work, url: URL) -> String {
        let allowed = CharacterSet.alphanumerics.union(.init(charactersIn: " -_"))
        let stem = String(
            work.title.unicodeScalars
                .map { allowed.contains($0) ? Character($0) : "-" }
                .prefix(80)
        )
        .trimmingCharacters(in: .whitespaces)
        let ext = url.pathExtension.isEmpty
            ? (work.kind == .comic ? "cbz" : "epub")
            : url.pathExtension
        // The work's own id, not a hash of it. Swift seeds `Hasher`
        // randomly per process, so `hashValue` gave a different suffix
        // every launch: re-downloading a book wrote a second file
        // beside the first and orphaned it, because the name no longer
        // matched the one recorded in the library.
        let suffix = work.id.uuidString.prefix(8).lowercased()
        return "\(stem.isEmpty ? "book" : stem)-\(suffix).\(ext)"
    }

    static func filename(for entry: OPDSEntry, link: OPDSLink) -> String {
        let allowed = CharacterSet.alphanumerics.union(.init(charactersIn: " -_"))
        let stem = String(
            entry.title.unicodeScalars
                .map { allowed.contains($0) ? Character($0) : "-" }
                .prefix(80)
        )
        .trimmingCharacters(in: .whitespaces)

        // Entry ids are stable per publication; the hash keeps two books of
        // the same title in different sources from overwriting each other.
        // FNV-1a rather than `hashValue`, which Swift seeds afresh every
        // launch: the same entry downloaded again in a later launch got a
        // new name and left the old file behind (the bug the `Work` form
        // above already fixed).
        let suffix = String(format: "%08x", fnv1a(entry.id))
        return "\(stem.isEmpty ? "book" : stem)-\(suffix).\(link.fileExtension)"
    }

    private static func fnv1a(_ text: String) -> UInt32 {
        var hash: UInt32 = 0x811C_9DC5
        for byte in text.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 0x0100_0193
        }
        return hash
    }
}
