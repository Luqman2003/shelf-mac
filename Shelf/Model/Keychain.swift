import Foundation
import Synchronization

extension Notification.Name {
    /// The Keychain refused a secret. It works until the app quits, and
    /// then has to be given again. Posted on the main queue.
    static let secretNotSaved = Notification.Name("secretNotSaved")
}

/// A named drawer in the Keychain.
///
/// The app keeps two kinds of secret and they have nothing to do with
/// each other: the Basic-auth password for a catalog, and the token
/// that *is* a member's identity in a book club. Giving them separate
/// services means a delete aimed at one can never reach the other, and
/// that a leaked or revoked catalog password says nothing about the
/// clubs on the same Mac.
///
/// `afterFirstUnlock` rather than `whenUnlocked`: a download finishing
/// or a sync running with the screen locked still needs to authenticate,
/// and a secret the app cannot read is not more secure, only broken.
///
/// Synchronised through iCloud Keychain, which is end-to-end encrypted
/// and has its own switch in System Settings. The iPhone app keeps its
/// secrets the same way, under the same names, so each device has what
/// the other saved, and the iCloud profile copy says which server and
/// group each belongs to. With iCloud Keychain off they stay on this
/// Mac. A club token on two of your devices is one member reading in two
/// places, which the server allows: it keeps nothing per device.
///
/// The Keychain only opens to an app signed by a team. A build signed
/// without one (`Config/Development.xcconfig`) is refused every time, so
/// a refused secret is kept in memory, never on disk, and reported.
struct Keychain {
    let service: String

    /// What the Keychain refused, for as long as the app runs.
    private static let refused = Mutex<[String: String]>([:])

    private func refusedKey(_ key: String) -> String { "\(service)/\(key)" }

    private func item(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecAttrSynchronizable as String: true,
        ]
    }

    func save(_ secret: String, for key: String) {
        guard !secret.isEmpty else {
            delete(key)
            return
        }
        // Written only when it changed: a write travels to every other
        // device through iCloud, and the clubs rewrite all their tokens
        // on each save.
        guard self.secret(for: key) != secret else { return }
        let value = [kSecValueData as String: Data(secret.utf8)]
        var status = SecItemUpdate(item(key) as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            let new = item(key)
                .merging(value) { $1 }
                .merging([kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]) { $1 }
            status = SecItemAdd(new as CFDictionary, nil)
        }
        let saved = status == errSecSuccess
        Self.refused.withLock { $0[refusedKey(key)] = saved ? nil : secret }
        if !saved {
            DispatchQueue.main.async { NotificationCenter.default.post(name: .secretNotSaved, object: nil) }
        }
    }

    func secret(for key: String) -> String? {
        if let refused = Self.refused.withLock({ $0[refusedKey(key)] }) { return refused }
        var query = item(key)
        query[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard
            SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess,
            let data = found as? Data
        else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    func delete(_ key: String) {
        Self.refused.withLock { $0[refusedKey(key)] = nil }
        SecItemDelete(item(key) as CFDictionary)
    }
}

/// Basic-auth passwords for the catalogs this Mac has been pointed at.
enum Credentials {
    private static let store = Keychain(service: "dev.shelf.reader.opds")

    static func save(password: String, for key: String) { store.save(password, for: key) }
    static func password(for key: String) -> String? { store.secret(for: key) }
    static func delete(_ key: String) { store.delete(key) }
}

/// Club member tokens.
///
/// A token is the whole of a member's identity: anyone holding it can
/// read the group's conversation and write in that member's name. There
/// is no password behind it to re-derive it from, and no account to
/// reset — so this is the only copy, and `UserDefaults`, a plain file
/// that every backup copies, was the wrong place for it.
enum ClubTokens {
    private static let store = Keychain(service: "dev.shelf.reader.club")

    static func save(_ token: String, for membershipID: String) {
        store.save(token, for: membershipID)
    }

    static func token(for membershipID: String) -> String? {
        store.secret(for: membershipID)
    }

    static func delete(_ membershipID: String) { store.delete(membershipID) }
}
