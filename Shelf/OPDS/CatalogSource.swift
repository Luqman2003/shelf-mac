import Foundation

/// One OPDS catalog the user has added — a Tachiyomi "source", except the
/// only thing installed is a URL. No code is ever downloaded.
struct CatalogSource: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var rootURL: URL
    var username: String?

    init(id: UUID = UUID(), name: String, rootURL: URL, username: String? = nil) {
        self.id = id
        self.name = name
        self.rootURL = rootURL
        self.username = username
    }

    /// The same address and login, under whatever id.
    func isSameServer(as other: CatalogSource) -> Bool {
        rootURL == other.rootURL && (username ?? "") == (other.username ?? "")
    }

    /// The same catalog at another scheme, host and port.
    func moved(to origin: URL) -> CatalogSource {
        var parts = URLComponents(url: rootURL, resolvingAgainstBaseURL: true)
        parts?.scheme = origin.scheme
        parts?.host = origin.host
        parts?.port = origin.port
        var moved = self
        moved.rootURL = parts?.url ?? rootURL
        return moved
    }

    /// Keychain account for this source's password.
    var credentialKey: String { "opds-\(id.uuidString)" }

    /// `Basic …`, or nil when this catalog needs no sign-in. For addresses
    /// built from `rootURL`; anything a feed names goes through
    /// `authorization(for:)`.
    var authorizationHeader: String? {
        guard let username, !username.isEmpty,
              let password = Credentials.password(for: credentialKey)
        else { return nil }
        return Self.basic(username, password)
    }

    static func basic(_ username: String, _ password: String) -> String {
        "Basic " + Data("\(username):\(password)".utf8).base64EncodedString()
    }

    /// The sign-in for an address a feed gave, if it is on this catalog's
    /// own server. A feed can link anywhere, and the password is not for
    /// whoever it links to.
    func authorization(for url: URL) -> String? {
        serves(url) ? authorizationHeader : nil
    }

    func serves(_ url: URL) -> Bool { origin != nil && url.origin == origin }

    var origin: String? { rootURL.origin }
}

extension URL {
    /// Scheme, host and port, written one way for every spelling of the
    /// same server.
    var origin: String? {
        guard let scheme = scheme?.lowercased(), let host = host?.lowercased() else { return nil }
        let standard = ["http": 80, "https": 443][scheme]
        let port = port.flatMap { $0 == standard ? nil : ":\($0)" } ?? ""
        return "\(scheme)://\(host)\(port)"
    }
}
