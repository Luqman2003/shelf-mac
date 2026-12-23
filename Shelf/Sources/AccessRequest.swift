import Foundation

/// A login this Mac asked a Shelf server for, before the admin has
/// answered. It already holds the source it will become — name, URL,
/// username, and a password the Mac made up, in the Keychain — so
/// approving it is a matter of moving it into the source list.
struct AccessRequest: Codable, Identifiable, Hashable {
    /// The server's id for the request: how the Mac checks back.
    let id: String
    var source: CatalogSource
    var status: Status
    let askedAt: Date

    enum Status: String, Codable {
        case waiting, denied, expired
    }
}

/// Asking a Shelf server for a login, and checking back.
///
/// The routes are open — whoever is asking has no login yet — and live
/// under `club/` beside the account routes. The password goes to the
/// server once, now, and only its hash is kept there.
struct AccessClient {
    let rootURL: URL

    enum Answer { case waiting, approved, denied, gone }

    private struct Asked: Codable { let id: String; let name: String }
    private struct Status: Codable { let status: String }
    private struct Failure: Codable { let error: String }

    private func url(_ path: String) throws -> URL {
        guard let url = URL(string: path, relativeTo: rootURL) else { throw AccountsError.badURL }
        return url
    }

    /// Sends the request and returns its id. The name comes back
    /// lowercased, the way the server stores it.
    func ask(name: String, password: String) async throws -> (id: String, name: String) {
        var request = URLRequest(url: try url("club/access"))
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["name": name, "password": password])
        let (data, response) = try await URLSession.app.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 202, let asked = try? JSONDecoder().decode(Asked.self, from: data) else {
            if status == 404 { throw AccessError.notOffered }
            let message = (try? JSONDecoder().decode(Failure.self, from: data))?.error
            throw AccountsError.server(status, message)
        }
        return (asked.id, asked.name)
    }

    func status(of id: String) async throws -> Answer {
        let (data, response) = try await URLSession.app.data(from: try url("club/access/\(id)"))
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { return .gone }
        guard code == 200, let status = try? JSONDecoder().decode(Status.self, from: data) else {
            throw AccountsError.server(code, nil)
        }
        switch status.status {
        case "approved": return .approved
        case "denied": return .denied
        default: return .waiting
        }
    }

    /// A password nobody types: the Mac keeps it, and the person who
    /// asked never needs to see it. `randomElement` draws from the
    /// system's secure generator.
    static func newPassword() -> String {
        let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789")
        return String((0 ..< 24).map { _ in alphabet.randomElement()! })
    }

    /// Checks every request still waiting, and turns the approved ones
    /// into sources. Returns those, so the caller can say so.
    @MainActor
    static func checkWaiting(in store: LibraryStore) async -> [CatalogSource] {
        var admitted: [CatalogSource] = []
        for request in store.accessRequests where request.status == .waiting {
            let client = AccessClient(rootURL: request.source.rootURL)
            guard let answer = try? await client.status(of: request.id) else { continue }
            switch answer {
            case .waiting:
                break
            case .denied:
                store.setAccessStatus(.denied, for: request.id)
            case .gone:
                store.setAccessStatus(.expired, for: request.id)
            case .approved:
                // The feed's own title, if the person left the name to
                // us; their own words if they typed some.
                var name = request.source.name
                if name == request.source.rootURL.host,
                   let feed = try? await OPDSClient(source: request.source).feed(),
                   !feed.title.isEmpty {
                    name = feed.title
                }
                // Another check may have let it in while this one waited.
                guard store.accessRequests.contains(where: { $0.id == request.id }) else { continue }
                store.admit(request, name: name)
                var source = request.source
                source.name = name
                admitted.append(source)
            }
        }
        return admitted
    }
}

enum AccessError: LocalizedError {
    case notOffered

    var errorDescription: String? {
        switch self {
        case .notOffered: "This server doesn’t take requests. Ask whoever runs it for a login."
        }
    }
}
