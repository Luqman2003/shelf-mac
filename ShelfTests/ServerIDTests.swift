import Foundation
import Testing
@testable import Shelf

/// A server's id names its password in the Keychain, its saved Discover
/// page and its removal on other devices, so it must not change.
@MainActor
struct ServerIDTests {
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")

    private let history = ProfileHistory(defaults: .empty())

    private func server(_ id: UUID = UUID(), _ name: String = "Home") -> CatalogSource {
        CatalogSource(id: id, name: name, rootURL: URL(string: "https://home.test/opds")!, username: "me")
    }

    /// What the next launch reads.
    private func relaunched(_ store: LibraryStore) -> LibraryStore {
        store.finishWriting()
        return LibraryStore(file: file, history: history)
    }

    private func password(_ source: CatalogSource) -> String? { Credentials.password(for: source.credentialKey) }

    private func tidy(_ sources: [CatalogSource]) {
        sources.forEach { Credentials.delete($0.credentialKey) }
        try? FileManager.default.removeItem(at: file)
    }

    @Test func aServerKeepsItsIDAndPassword() {
        let home = server()
        var store = LibraryStore(file: file, history: history)
        store.addSource(home, password: "secret")
        defer { tidy(store.sources + [home]) }
        for _ in 1 ... 3 {
            store = relaunched(store)
            #expect(store.sources == [home])
            #expect(store.sources.first.flatMap(password) == "secret")
        }
    }

    @Test func serversSharingAnIDAreSeparatedOnce() {
        let first = server(), second = server(first.id, "Home again")
        var store = LibraryStore(file: file, history: history)
        store.addSource(first, password: "secret")
        store.addSource(second, password: nil)

        store = relaunched(store)
        let separated = store.sources
        defer { tidy(separated + store.sources + [first]) }
        #expect(separated.map(\.name) == ["Home", "Home again"])
        #expect(separated.first?.id == first.id)
        #expect(Set(separated.map(\.id)).count == 2)
        #expect(separated.map(password) == ["secret", "secret"])

        store = relaunched(store)
        #expect(store.sources == separated)
    }

    @Test func onlyPagesOfServersStillHereAreKept() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let home = server()
        for id in [home.id, UUID(), UUID()] {
            try Data().write(to: folder.appendingPathComponent("\(id.uuidString)-v1.json"))
        }
        DiscoverCache.tidy(keeping: [home], in: folder)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["\(home.id.uuidString)-v1.json"])
    }

    // MARK: Two devices

    private func copy(_ sources: [CatalogSource], _ forgotten: [String: Date] = [:]) -> ProfileBackup.Snapshot {
        var snapshot = ProfileBackup.Snapshot(ratings: [:])
        snapshot.sources = sources
        snapshot.forgotten = forgotten
        return snapshot
    }

    private let early = Date(timeIntervalSince1970: 1_000), late = Date(timeIntervalSince1970: 2_000)

    @Test func twoIDsForOneServerStayOneServer() {
        let here = server(), there = server()
        #expect(copy([here]).merged(with: copy([there])).sources == [here])
        #expect(copy([there]).merged(with: copy([here])).sources == [there])
    }

    @Test func aRemovalReachesTheServerUnderAnotherID() {
        let here = server(), there = server()
        let phone = LibraryStore(file: file, history: history)
        phone.addSource(here, password: "secret")
        Credentials.save(password: "secret", for: there.credentialKey)
        defer { tidy([here, there]) }
        phone.removeSource(here)
        let phoneCopy = copy(phone.sources, history.forgotten)

        // Not brought back here, and gone there.
        #expect(phoneCopy.merged(with: copy([there])).sources == [])
        #expect(copy([there]).merged(with: phoneCopy).sources == [])
        phone.takeSources(phoneCopy.merged(with: copy([there])).sources ?? [])
        #expect(phone.sources.isEmpty)
        // Nothing that another device may sign in with was deleted.
        #expect(password(there) == "secret")
    }

    @Test func removingOneOfTwoAlikeKeepsTheOther() {
        let one = server(), two = server()
        let store = LibraryStore(file: file, history: history)
        store.addSource(one, password: "secret")
        store.addSource(two, password: "secret")
        defer { tidy([one, two]) }
        store.removeSource(one)
        store.takeSources(copy(store.sources, history.forgotten).merged(with: copy([])).sources ?? [])
        #expect(store.sources == [two])
        #expect(password(two) == "secret")
    }

    @Test func aServerAddedAgainIsKept() {
        let old = server(), new = server()
        let gone = [
            Forgotten.key(source: old.id): early, Forgotten.key(server: old): early,
            Forgotten.key(added: new): late,
        ]
        #expect(copy([new], gone).merged(with: copy([old])).sources == [new])
        // The other device swaps the old one for the new, in one go.
        #expect(copy([old]).merged(with: copy([new], gone)).sources == [new])
    }

    @Test func anotherLoginOnTheSameServerIsNotRemoved() {
        var other = server()
        other.username = "someone else"
        #expect(copy([other]).merged(with: copy([], [Forgotten.key(server: server()): late])).sources == [other])
    }

    /// A new install adds Gutenberg by itself, which is not a change of mind.
    @Test func gutenbergStaysRemovedOnANewInstall() {
        let gutenberg = CatalogSource(name: Gutenberg.name, rootURL: Gutenberg.root)
        let store = LibraryStore(file: file, history: history)
        store.addSource(gutenberg, password: nil, byReader: false)
        defer { tidy([gutenberg]) }
        store.takeSources(copy(store.sources, history.forgotten).merged(with: copy([], [Forgotten.key(server: gutenberg): late])).sources ?? [])
        #expect(store.sources.isEmpty)
    }

    /// Two devices can share an id, and so a password. Changing the login
    /// on one must not leave the other with its name and a new password.
    @Test(arguments: [true, false]) func aNewLoginLeavesTheOldPassword(byLink: Bool) {
        let shared = server()
        let store = LibraryStore(file: file, history: history)
        store.addSource(shared, password: "secret")
        defer { tidy(store.sources + [shared]) }
        if byLink {
            store.signIn(shared, username: "you", password: "new")
        } else {
            var edited = shared
            edited.username = "you"
            store.updateSource(edited, password: "new")
        }
        #expect(password(shared) == "secret")
        #expect(store.sources.map(\.username) == ["you"])
        #expect(store.sources.first.flatMap(password) == "new")
    }

    @Test func aNewPasswordForTheSameLoginKeepsTheID() {
        let home = server()
        let store = LibraryStore(file: file, history: history)
        store.addSource(home, password: "secret")
        defer { tidy([home]) }
        store.updateSource(home, password: "new")
        #expect(store.sources == [home])
        #expect(password(home) == "new")
    }
}
