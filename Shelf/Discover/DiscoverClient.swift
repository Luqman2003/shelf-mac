#if !APP_STORE
import Foundation

/// Talks to the discover shim: search the LNReader plugin sources for a
/// novel the server has never pulled, and add it to the pipeline.
///
/// The shim lives at `/discover` on the same origin as the catalog, so it
/// reuses the source's credentials and needs no configuration of its own.
///
/// Everything here is a job rather than a request. A search across every
/// English source is 221 plugins and about three minutes; even the
/// shortlist is a few seconds. So `start…` returns an id and the caller
/// polls, watching results fill in as each source answers.
struct DiscoverClient {
    /// Which fetcher this is talking to.
    ///
    /// Two of them now, and they speak the same routes on purpose —
    /// shelf-novels at `/discover` and shelf-manga at `/manga`. That
    /// is the whole reason this file is not two files: a novel and a
    /// manga are both "a thing the server can go and get", and the
    /// only difference the app needs to know is which path to ask.
    enum Shim: String, Hashable {
        case novels = "discover"
        case manga = "manga"
    }

    let source: CatalogSource
    var shim: Shim = .novels

    var root: URL { source.rootURL.appendingPathComponent(shim.rawValue) }

    /// How each shim names a language. LNReader says "English" and
    /// Suwayomi's extensions say "en"; neither understands the other.
    private var language: String { shim == .novels ? "English" : "en" }

    // MARK: Wire types

    struct Result: Decodable, Identifiable, Hashable {
        let plugin: String
        /// The source's display name — "COTE Reader", not "cotereader".
        let source: String
        let name: String
        let path: String
        let cover: URL?
        /// `plugin:path`, exactly the line that goes into library.txt.
        let ref: String
        let score: Double

        var id: String { ref }
    }

    struct SearchJob: Decodable {
        let jobId: String
        let state: String
        let error: String?
        let query: String
        let scope: String
        let searched: Int
        let total: Int
        let failed: Int
        let results: [Result]

        var isRunning: Bool { state == "running" }
        var progress: Double { total > 0 ? Double(searched) / Double(total) : 0 }
    }

    struct FollowJob: Decodable {
        let jobId: String
        let state: String
        let error: String?
        let ref: String
        let alreadyInLibrary: Bool
        /// The book was written but some chapters failed and will be
        /// retried by the next sync. Usable, not finished.
        let partial: Bool
        let warning: String?
        let files: [String]

        var isRunning: Bool { state == "running" }
    }

    /// One Tachiyomi extension, as the manga shim describes it.
    ///
    /// Only the manga shim has these. Suwayomi searches the extensions
    /// it has installed and a fresh one has none, so a server nobody
    /// has set up answers every search with nothing — correctly and
    /// uselessly. Installing one is the first thing a new server
    /// needs, not an advanced feature.
    struct Extension: Decodable, Identifiable, Hashable {
        let pkgName: String
        let name: String
        let language: String
        let version: String
        let isInstalled: Bool
        let hasUpdate: Bool
        let isObsolete: Bool
        let icon: URL?
        /// Whether the extension is for adults. Optional: shelf-manga
        /// sends it only once it asks Suwayomi for `isNsfw`.
        let isNsfw: Bool?

        var id: String { pkgName }

        /// `all` is the real value for a multi-language extension, and
        /// shouting it in a list of two-letter codes reads as an error.
        var languageLabel: String {
            language.lowercased() == "all" ? "all languages" : language.uppercased()
        }
    }

    /// Asking another machine to install somebody's code. Spelled out
    /// rather than hidden behind a boolean, so it is noticed.
    enum ExtensionChange: String {
        case install, uninstall, update
    }

    private struct Started: Decodable { let jobId: String }

    private struct Plain: Decodable {
        let jobId: String
        let state: String
        let error: String?
        var isRunning: Bool { state == "running" }
    }

    // MARK: Requests

    private func request(_ url: URL, method: String = "GET", body: [String: Any]? = nil) throws -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let header = source.authorizationHeader {
            request.setValue(header, forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return request
    }

    private func send<T: Decodable>(_ request: URLRequest, as type: T.Type) async throws -> T {
        let (data, response) = try await URLSession.app.data(for: request)
        if let http = response as? HTTPURLResponse {
            switch http.statusCode {
            case 200 ..< 300: break
            case 401, 403: throw OPDSClient.ClientError.unauthorized
            case 404: throw DiscoverError.unavailable
            default: throw OPDSClient.ClientError.http(http.statusCode)
            }
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// Does this source have a discover shim at all? Catalogs that are
    /// only OPDS — somebody else's Calibre, say — will not.
    func isAvailable() async -> Bool {
        guard var request = try? request(root.appendingPathComponent("healthz")) else { return false }
        request.timeoutInterval = 8
        guard let (_, response) = try? await URLSession.app.data(for: request),
              let http = response as? HTTPURLResponse
        else { return false }
        return http.statusCode == 200
    }

    /// Begin a search. `everywhere` trades about five seconds for about
    /// three minutes, in exchange for every source rather than the
    /// server's shortlist.
    func startSearch(_ query: String, everywhere: Bool) async throws -> String {
        let request = try request(
            root.appendingPathComponent("search"),
            method: "POST",
            body: ["q": query, "all": everywhere, "lang": language]
        )
        return try await send(request, as: Started.self).jobId
    }

    func searchJob(_ id: String) async throws -> SearchJob {
        try await send(
            try request(root.appendingPathComponent("search").appendingPathComponent(id)),
            as: SearchJob.self
        )
    }

    /// Add a novel to `library.txt` and pull it now. The daily sync keeps
    /// it up to date afterwards.
    func startFollow(ref: String) async throws -> String {
        let request = try request(
            root.appendingPathComponent("follow"),
            method: "POST",
            body: ["ref": ref]
        )
        return try await send(request, as: Started.self).jobId
    }

    // MARK: Extensions

    private struct Extensions: Decodable { let extensions: [Extension] }

    func extensions() async throws -> [Extension] {
        try await send(
            try request(root.appendingPathComponent("extensions")),
            as: Extensions.self
        ).extensions
    }

    /// Install, remove or update one extension, and wait for it.
    ///
    /// The shim answers 202 with a job because fetching and loading an
    /// extension takes real time on the server; this hides that from
    /// the caller, which only ever wants to know when it is done.
    func change(extension pkgName: String, to change: ExtensionChange) async throws {
        let started = try await send(
            try request(
                root.appendingPathComponent("extensions").appendingPathComponent(pkgName),
                method: "POST",
                body: ["action": change.rawValue]
            ),
            as: Started.self
        )
        try await settle(started.jobId)
    }

    func refreshExtensions() async throws {
        let started = try await send(
            try request(root.appendingPathComponent("extensions"), method: "POST"),
            as: Started.self
        )
        try await settle(started.jobId)
    }

    /// Poll a job until it stops running.
    private func settle(_ id: String) async throws {
        while true {
            let job = try await send(
                try request(root.appendingPathComponent("jobs").appendingPathComponent(id)),
                as: Plain.self
            )
            guard job.isRunning else {
                if let message = job.error { throw DiscoverError.server(message) }
                return
            }
            try await Task.sleep(for: .milliseconds(900))
        }
    }

    func followJob(_ id: String) async throws -> FollowJob {
        try await send(
            try request(root.appendingPathComponent("jobs").appendingPathComponent(id)),
            as: FollowJob.self
        )
    }
}
#endif
