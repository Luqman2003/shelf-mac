import Foundation
import Testing
@testable import Shelf

/// What a reinstalled phone gets back from the iCloud copy, and what it
/// must not.
@MainActor
struct RestoreTests {
    private func group(_ id: String, joined: Date) -> Membership {
        let json = """
        {"id":"https://h.test/#\(id)","host":"https://h.test/","clubID":"\(id)","clubName":"\(id)",
         "sourceRef":"x:y","displayName":"Me","isOwner":false,"joinedAt":\(joined.timeIntervalSinceReferenceDate)}
        """
        return try! JSONDecoder().decode(Membership.self, from: Data(json.utf8))
    }

    private func snapshot(
        sources: [CatalogSource]? = nil,
        groups: [Membership]? = nil,
        forgotten: [String: Date]? = nil
    ) -> ProfileBackup.Snapshot {
        var snapshot = ProfileBackup.Snapshot(ratings: [:])
        snapshot.sources = sources
        snapshot.groups = groups
        snapshot.forgotten = forgotten
        return snapshot
    }

    @Test func aNewPhoneTakesEverything() {
        let home = CatalogSource(name: "Home", rootURL: URL(string: "https://home.test/")!, username: "me")
        let merged = snapshot().merged(with: snapshot(sources: [home], groups: [group("a", joined: .now)]))
        #expect(merged.sources == [home])
        #expect(merged.groups?.map(\.clubID) == ["a"])
    }

    @Test func gutenbergIsNotDoubled() {
        let url = URL(string: "https://www.gutenberg.org/ebooks.opds/")!
        let mine = CatalogSource(name: "Project Gutenberg", rootURL: url)
        let theirs = CatalogSource(name: "Project Gutenberg", rootURL: url)
        let merged = snapshot(sources: [mine]).merged(with: snapshot(sources: [theirs]))
        #expect(merged.sources?.map(\.id) == [mine.id])
    }

    @Test func aRemovedServerStaysRemoved() {
        let old = CatalogSource(name: "Old", rootURL: URL(string: "https://old.test/")!)
        let removed = [Forgotten.key(source: old.id): Date()]
        let merged = snapshot(forgotten: removed).merged(with: snapshot(sources: [old]))
        #expect(merged.sources?.isEmpty == true)
    }

    @Test func aLeftGroupStaysLeftUnlessJoinedAgain() {
        let joined = Date(timeIntervalSince1970: 1_000)
        let left = [Forgotten.key(group: group("a", joined: joined).id): Date(timeIntervalSince1970: 2_000)]
        let stale = snapshot(forgotten: left).merged(with: snapshot(groups: [group("a", joined: joined)]))
        #expect(stale.groups?.isEmpty == true)
        let again = snapshot(forgotten: left).merged(with: snapshot(groups: [group("a", joined: Date(timeIntervalSince1970: 3_000))]))
        #expect(again.groups?.count == 1)
    }

    @Test func removalsFromBothDevicesAreKept() {
        let merged = snapshot(forgotten: ["group:a": Date(timeIntervalSince1970: 5)])
            .merged(with: snapshot(forgotten: ["group:a": Date(timeIntervalSince1970: 9), "source:b": Date(timeIntervalSince1970: 1)]))
        #expect(merged.forgotten?["group:a"] == Date(timeIntervalSince1970: 9))
        #expect(merged.forgotten?["source:b"] != nil)
    }

    @Test func anOlderCopyStillReads() throws {
        let old = #"{"version":1,"app":"Shelf","ratings":{"title:a|b":4}}"#
        let read = try JSONDecoder().decode(ProfileBackup.Snapshot.self, from: Data(old.utf8))
        #expect(read.groups == nil && read.sources == nil && read.photo == nil)
    }

    @Test func aTokenIsNotRewrittenWhenUnchanged() {
        let drawer = Keychain(service: "dev.shelf.reader.tests")
        drawer.save("one", for: "k")
        #expect(drawer.secret(for: "k") == "one")
        drawer.save("one", for: "k")
        drawer.save("two", for: "k")
        #expect(drawer.secret(for: "k") == "two")
        drawer.delete("k")
        #expect(drawer.secret(for: "k") == nil)
    }

    /// Whether this build may use the Keychain at all: one signed
    /// without a team may not. Only writing says so. Reading finds
    /// nothing, as if there were nothing there.
    private nonisolated static let keychainOpens: Bool = {
        let status = SecItemAdd(item("probe") as CFDictionary, nil)
        SecItemDelete(item("probe") as CFDictionary)
        return status != errSecMissingEntitlement
    }()

    private nonisolated static func item(_ key: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword, kSecAttrService: "dev.shelf.reader.tests",
            kSecAttrAccount: key, kSecAttrSynchronizable: true,
        ]
    }

    private nonisolated static func inKeychain(_ key: String) -> OSStatus {
        SecItemCopyMatching(item(key) as CFDictionary, nil)
    }

    @Test(.enabled(if: keychainOpens, "Needs a build signed by a team"))
    func aSecretReachesTheKeychain() {
        let drawer = Keychain(service: "dev.shelf.reader.tests")
        drawer.save("one", for: "kept")
        #expect(Self.inKeychain("kept") == errSecSuccess)
        drawer.delete("kept")
        #expect(Self.inKeychain("kept") == errSecItemNotFound)
    }

    @Test(.enabled(if: !keychainOpens, "Needs a build signed without a team"))
    func aRefusedSecretIsReportedAndLastsUntilQuit() async {
        let drawer = Keychain(service: "dev.shelf.reader.tests")
        await confirmation { reported in
            let watch = NotificationCenter.default.addObserver(forName: .secretNotSaved, object: nil, queue: nil) { _ in reported() }
            drawer.save("one", for: "refused")
            // The same one again is not news.
            drawer.save("one", for: "refused")
            await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
            NotificationCenter.default.removeObserver(watch)
        }
        #expect(drawer.secret(for: "refused") == "one")
        drawer.delete("refused")
        #expect(drawer.secret(for: "refused") == nil)
    }
}
