import CloudKit
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Keeps a copy of the profile, so a reinstalled Mac gets its
/// ratings, reviews, Backlog, name and colour back. The iCloud copy also
/// holds your photo, your servers and your groups, and keeps your devices
/// matched; passwords and tokens go through iCloud Keychain (`Keychain`).
///
/// Three places:
/// - Their own iCloud, on its own, for anyone signed in to it. See
///   `CloudProfile` and `ProfileMerge`.
/// - A backup file the reader saves to Files themselves. Works for
///   everyone, with or without a server.
/// - Their own Shelf server, if this Mac is signed in to one as an
///   account. That copy is kept up to date on its own. The server
///   stores it as given and never looks inside.
///
/// Ratings are keyed by things that survive a reinstall: a book's
/// catalog entry id or edition stamp, a series' key. A book's row id is
/// made fresh every time it is added, so it would not.
@Observable
@MainActor
final class ProfileBackup {
    /// Where copies go. Nil until a signed-in source is found.
    private(set) var source: CatalogSource?
    private(set) var lastSaved: Date?
    private(set) var problem: String?
    private(set) var busy = false
    /// When a backup file was last saved from this Mac.
    private(set) var lastExported: Date?

    /// How the iCloud copy stands.
    enum Cloud: Equatable {
        /// Switched off, or a build that cannot use iCloud.
        case off
        /// This Mac is not signed in to iCloud.
        case noAccount
        /// Not asked yet this run.
        case unknown
        case saved(Date)
        case failed(String)
    }

    private(set) var cloud: Cloud = .unknown
    let canUseCloud: Bool
    /// On unless turned off: it is the reader's own iCloud, and a backup
    /// nobody set up should still exist.
    private(set) var cloudOn: Bool

    private static let lastExportedKey = "profile.lastExported"
    private static let cloudOnKey = "profile.cloud"
    /// The iCloud copy this Mac last read or wrote. A different one
    /// there means another device has saved since.
    private static let cloudTagKey = "profile.cloudTag"
    /// Whose iCloud that was.
    private static let cloudAccountKey = "profile.cloudAccount"
    /// Set when the library here was lost, until the server's copy has
    /// been read. Saving first would replace its ratings with none.
    private static let owedRestoreKey = "profile.owedRestore"

    @ObservationIgnored private let cloudProfile: ProfileCloud?
    /// The library's own copy, brought into line after the profile's.
    @ObservationIgnored private let cloudLibrary: ProfileCloud?
    /// Books on this shelf that are now where another device was.
    @ObservationIgnored var placesTaken: (([Work]) -> Void)?
    /// Whether a book is open. Nothing on the shelf changes under it.
    @ObservationIgnored private let isReading: @MainActor () -> Bool
    @ObservationIgnored private var pendingLibrary: Task<Void, Never>?
    @ObservationIgnored private var cloudSync: Task<Void, Never>?
    /// Something changed here while the copy was going up.
    @ObservationIgnored private var changedMeanwhile = false
    /// Another device's changes are being put in place.
    @ObservationIgnored private var taking = false
    @ObservationIgnored private var lookedAt = Date.distantPast
    @ObservationIgnored private var accountWatch: NSObjectProtocol?

    @ObservationIgnored private let store: LibraryStore
    @ObservationIgnored private let clubs: ClubStore
    @ObservationIgnored private let photo: ProfilePhoto
    @ObservationIgnored private let history: ProfileHistory
    private var defaults: UserDefaults { history.defaults }
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var started = false

    init(
        store: LibraryStore, clubs: ClubStore, photo: ProfilePhoto = .shared,
        cloud cloudProfile: ProfileCloud? = CloudProfile.available, library cloudLibrary: ProfileCloud? = nil,
        history: ProfileHistory = ProfileHistory(), isReading: @escaping @MainActor () -> Bool = { ReaderPresence.shared.isOpen }
    ) {
        self.store = store
        self.clubs = clubs
        self.photo = photo
        self.cloudProfile = cloudProfile
        self.cloudLibrary = cloudLibrary
        self.isReading = isReading
        self.history = history
        lastExported = history.defaults.object(forKey: Self.lastExportedKey) as? Date
        cloudOn = history.defaults.object(forKey: Self.cloudOnKey) as? Bool ?? true
        canUseCloud = cloudProfile != nil
        if !canUseCloud || !cloudOn { cloud = .off }
        if store.unreadableFile != nil {
            defaults.set(true, forKey: Self.owedRestoreKey)
        }
        if canUseCloud { settle() }
        accountWatch = NotificationCenter.default.addObserver(forName: .CKAccountChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { _ = Task { await self?.syncCloud() } }
        }
    }

    /// What is sent. Optional fields, so an older copy still reads.
    struct Snapshot: Codable {
        var version = 1
        /// Marks a backup file as Shelf's, so a stray JSON file is turned
        /// away rather than read as an empty profile.
        var app: String? = "Shelf"
        var savedAt: Date?
        var name: String?
        var favourite: String?
        var shareRatings: Bool?
        /// Your colour, an index into `Identity.all`.
        var color: Int?
        var ratings: [String: Double]
        /// What you wrote about each book, keyed as `ratings` is.
        var reviews: [String: String]?
        /// Whom you blocked, or whose comments you read alone, in each group.
        var mutes: ClubStore.Mutes?
        /// The Profile's Backlog.
        var backlog: [BacklogItem]?

        // The rest goes only to iCloud. A server's copy would tell its
        // host which other servers and groups you use, and a backup file
        // is easily sent on; neither needs a photo to give a profile back.

        /// Your photo, small.
        var photo: Data?
        /// Your servers, without passwords.
        var sources: [CatalogSource]?
        /// Your groups, without tokens.
        var groups: [Membership]?
        /// What was removed, by `Forgotten` key, and when. So what is
        /// removed on one device is not brought back by another's copy.
        var forgotten: [String: Date]?
        /// What was changed, by its key in `marks`, and when. Versions up
        /// to 2.1.1 leave this out, so nothing they write counts as newer.
        var changed: [String: Date]?
    }

    // MARK: Finding the server

    /// Looks for a server to back up to, and on a Mac with no profile
    /// yet, takes the copy it finds there. Run whenever the sources
    /// change: on a fresh install there are none until you sign in.
    func start() async {
        // First, so that a new Mac has its profile back before there is
        // any server to sign in to.
        if cloud == .unknown { await syncCloud() }
        guard let found = await findSource() else {
            source = nil
            return
        }
        let firstTime = source?.id != found.id
        source = found
        guard firstTime else { return }
        if localIsEmpty {
            await restore(asked: false)
            await syncCloud()
        } else if !started {
            schedule()
        }
        started = true
    }

    private func findSource() async -> CatalogSource? {
        if let source, store.sources.contains(where: { $0.id == source.id }) { return source }
        for candidate in store.sources where candidate.authorizationHeader != nil {
            if await AccountsClient(source: candidate).me() != nil { return candidate }
        }
        return nil
    }

    private var localIsEmpty: Bool {
        store.backupRatings().isEmpty
            && store.backupReviews().isEmpty
            && store.backlog.isEmpty
            && (defaults.string(forKey: Profile.nameKey) ?? "").isEmpty
            && (defaults.string(forKey: Profile.favouriteKey) ?? "").isEmpty
    }

    // MARK: Saving

    /// A copy in two seconds, unless something else changes first: a
    /// run of ratings goes up once.
    func schedule() {
        note()
        // What iCloud just gave needs to go only to the server.
        let received = taking
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            if received { await saveToServer() } else { await save() }
        }
    }

    /// The profile as it stands on this Mac, with what only iCloud
    /// keeps when `cloud` is set.
    private func current(cloud: Bool = false) -> Snapshot {
        var snapshot = Snapshot(
            name: defaults.string(forKey: Profile.nameKey),
            favourite: defaults.string(forKey: Profile.favouriteKey),
            // Nil when never chosen, so that a new Mac's default does not
            // win over a backup in which it was turned off.
            shareRatings: defaults.object(forKey: Profile.shareRatingsKey) as? Bool,
            color: defaults.object(forKey: Profile.colorKey) as? Int,
            ratings: store.backupRatings(),
            reviews: store.backupReviews(),
            mutes: clubs.backupMutes,
            backlog: store.backlog.map(\.forBackup)
        )
        guard cloud else { return snapshot }
        snapshot.photo = photo.backupData
        snapshot.sources = store.sources
        snapshot.groups = clubs.memberships
        snapshot.forgotten = history.forgotten
        snapshot.changed = history.changed
        return snapshot
    }

    /// Takes a server's or a file's name, favourite and sharing choice. Its
    /// ratings win where both have one; ratings only this Mac has are kept.
    private func apply(_ snapshot: Snapshot) {
        if let name = snapshot.name, !name.isEmpty { defaults.set(name, forKey: Profile.nameKey) }
        if let favourite = snapshot.favourite { defaults.set(favourite, forKey: Profile.favouriteKey) }
        if let share = snapshot.shareRatings { defaults.set(share, forKey: Profile.shareRatingsKey) }
        if let color = snapshot.color { defaults.set(color, forKey: Profile.colorKey) }
        store.restoreRatings(snapshot.ratings)
        if let reviews = snapshot.reviews { store.restoreReviews(reviews) }
        if let mutes = snapshot.mutes { clubs.restoreMutes(mutes) }
        if let backlog = snapshot.backlog { store.restoreBacklog(backlog) }
    }

    func save() async {
        await saveToServer()
        changedMeanwhile = cloudSync != nil
        await syncCloud()
    }

    private func saveToServer() async {
        if defaults.bool(forKey: Self.owedRestoreKey) {
            await restore(asked: false)
            guard problem == nil else { return }
        }
        guard let source else { return }
        let snapshot = current()
        busy = true
        defer { busy = false }
        do {
            lastSaved = try await AccountsClient(source: source).saveProfile(snapshot)
            problem = nil
        } catch AccountsError.server(404, _) {
            problem = "Can’t back up to \(source.name) until its Shelf Server is updated."
        } catch {
            problem = error.localizedDescription
        }
    }

    // MARK: Restoring

    /// Takes the server's copy. Its ratings win where both have one;
    /// ratings only this Mac has are kept.
    ///
    /// Asked for, what it brings counts as changed now and goes to your
    /// other devices. Otherwise it fills in for what was lost here, and
    /// gives way to anything newer.
    func restore(asked: Bool = true) async {
        guard let source else { return }
        busy = true
        defer { busy = false }
        do {
            let copy = try await AccountsClient(source: source).profile()
            defaults.removeObject(forKey: Self.owedRestoreKey)
            guard let (snapshot, at) = copy else { return }
            note()
            taking = !asked
            apply(snapshot)
            taking = false
            if asked { schedule() } else if canUseCloud { settle() }
            lastSaved = at
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}

// MARK: Backup file

extension ProfileBackup {
    enum FileError: LocalizedError {
        case notABackup
        var errorDescription: String? { "That file isn’t a Shelf backup. Choose another." }
    }

    /// The profile as a file for the Files picker to save.
    func file() -> BackupFile {
        var snapshot = current()
        snapshot.savedAt = .now
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return BackupFile(data: (try? encoder.encode(snapshot)) ?? Data())
    }

    /// Default name for a saved file: the date, so several sort in order.
    static var fileName: String {
        "Shelf profile \(Date.now.formatted(.iso8601.year().month().day()))"
    }

    /// The Files picker saved it.
    func exported() {
        lastExported = .now
        defaults.set(lastExported, forKey: Self.lastExportedKey)
    }

    /// Reads a backup file picked in Files. Nothing changes until it
    /// is passed to `restore(from:)`.
    func readFile(_ url: URL) throws -> Snapshot {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snapshot = try? decoder.decode(Snapshot.self, from: data), snapshot.app == "Shelf" else {
            throw FileError.notABackup
        }
        return snapshot
    }

    /// Takes a backup file's copy, then sends the result to the server
    /// too, if there is one.
    func restore(from snapshot: Snapshot) {
        apply(snapshot)
        schedule()
    }
}

// MARK: iCloud

extension ProfileBackup {
    /// Brings iCloud's copy and this device's into line, both ways: the
    /// newest change to each part of the profile wins. See `ProfileMerge`.
    ///
    /// One at a time. Asked while one is running, it waits for that one.
    func syncCloud() async {
        guard let cloudProfile, cloudOn else { return }
        if let running = cloudSync { return await running.value }
        let sync = Task {
            repeat {
                changedMeanwhile = false
                await sync(with: cloudProfile)
            } while changedMeanwhile
            cloudSync = nil
        }
        cloudSync = sync
        await sync.value
    }

    private func sync(with cloudProfile: ProfileCloud) async {
        do {
            guard let account = try await cloudProfile.account() else {
                cloud = .noAccount
                return
            }
            expect(account)
            do {
                try await exchange(with: cloudProfile)
            } catch CloudProfile.Problem.changedMeanwhile {
                try await exchange(with: cloudProfile)
            }
            guard let cloudLibrary else { return }
            do {
                try await exchangeLibrary(with: cloudLibrary)
            } catch CloudProfile.Problem.changedMeanwhile {
                try await exchangeLibrary(with: cloudLibrary)
            }
        } catch {
            cloud = .failed(CloudProfile.sentence(for: error))
        }
    }

    private func exchange(with cloudProfile: ProfileCloud) async throws {
        let remote = try await cloudProfile.fetch()
        lookedAt = .now
        // Switched off while waiting: nothing more goes up.
        guard cloudOn else { return }
        // Up to `save` nothing waits, so no change made here can fall
        // between what is read and what is replaced.
        note()
        var mine = current(cloud: true)
        var latest = remote
        if let remote {
            // Never written over: it may be a newer version's, and the only copy.
            guard let copy = try? JSONDecoder().decode(Snapshot.self, from: remote.data) else {
                throw CloudProfile.Problem.unreadable
            }
            let isNext = remote.tag != nil && remote.tag == defaults.string(forKey: Self.cloudTagKey)
            mine = mine.merged(with: copy, isNext: isNext, books: store.backupKeys)
            take(mine)
            if !mine.matches(copy) { latest = try await cloudProfile.save(Self.encoded(mine), over: remote) }
        } else {
            latest = try await cloudProfile.save(Self.encoded(mine), over: nil)
        }
        guard let latest else { return }
        defaults.set(latest.tag, forKey: Self.cloudTagKey)
        cloud = .saved(latest.savedAt)
    }

    /// The library, the same way. After the profile, which brings the
    /// servers its books come from.
    ///
    /// Hundreds of chapters take a moment to read and write, so that is
    /// done off the main thread. What is between waits for nothing, for
    /// the reason `exchange` gives.
    private func exchangeLibrary(with cloudLibrary: ProfileCloud) async throws {
        let remote = try await cloudLibrary.fetch()
        guard cloudOn else { return }
        var copy: SyncedLibrary?
        if let data = remote?.data {
            copy = await Task.detached { try? JSONDecoder().decode(SyncedLibrary.self, from: data) }.value
            // Never written over: it may be a newer version's.
            guard copy != nil else { throw CloudProfile.Problem.unreadable }
            guard cloudOn else { return }
        }
        let mine = store.synced
        let merged = copy.map(mine.merged(with:)) ?? mine
        // Closing the book looks again.
        if !isReading() {
            let moved = store.takeBooks(merged)
            if !moved.isEmpty { placesTaken?(moved) }
        }
        guard merged != copy else { return }
        let data = try await Task.detached { try Self.encoded(merged) }.value
        guard cloudOn else { return }
        _ = try await cloudLibrary.save(data, over: remote)
    }

    /// For a question about removing these: that they leave your other
    /// devices too. Empty when they don't.
    func removedElsewhere(_ works: [Work]) -> String {
        guard cloudLibrary != nil, cloudOn, works.contains(where: { $0.syncKey != nil }) else { return "" }
        return "It’s removed from your other devices too. "
    }

    /// The library has changed: a copy in two seconds, as `schedule` does
    /// for the profile.
    func scheduleLibrary() {
        guard cloudLibrary != nil, cloudOn else { return }
        pendingLibrary?.cancel()
        pendingLibrary = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await sendLibrary()
        }
    }

    /// At once, if anything waits: for the app leaving the screen.
    func sendLibrary() async {
        guard pendingLibrary != nil else { return }
        pendingLibrary?.cancel()
        pendingLibrary = nil
        changedMeanwhile = cloudSync != nil
        await syncCloud()
    }

    /// Another Apple account's copy is nothing this device has seen, and
    /// what was changed or removed under the last one must not replace
    /// anything in it.
    private func expect(_ account: String) {
        let last = defaults.string(forKey: Self.cloudAccountKey)
        guard account != last else { return }
        if last != nil {
            history.forgetDates()
            store.forgetRemovedBooks()
            defaults.removeObject(forKey: Self.cloudTagKey)
        }
        defaults.set(account, forKey: Self.cloudAccountKey)
    }

    /// Takes what is here as it is, dating none of it. An older value than
    /// was last seen does not count as changed since the last copy either.
    private func settle() {
        if history.settle(on: current(cloud: true).marks) { defaults.removeObject(forKey: Self.cloudTagKey) }
    }

    /// Dates what has changed here. Done as it changes and not when it
    /// goes up, so that a change made offline counts from when it was made.
    private func note() {
        guard canUseCloud, !taking else { return }
        history.note(current(cloud: true).marks) { store.backupKeys }
    }

    /// Makes this device's profile the merged one. None of it counts as
    /// changed here, and no group is told: the device it was changed on
    /// has done that.
    private func take(_ merged: Snapshot) {
        let oldName = defaults.string(forKey: Profile.nameKey), oldGroups = clubs.memberships.map(\.id)
        let sharedRatings = defaults.object(forKey: Profile.shareRatingsKey) as? Bool
        taking = true
        defer { taking = false }
        // Only what is different, because every write redraws the screens
        // that show it.
        if let name = merged.name, name != oldName { defaults.set(name, forKey: Profile.nameKey) }
        if let favourite = merged.favourite, favourite != defaults.string(forKey: Profile.favouriteKey) { defaults.set(favourite, forKey: Profile.favouriteKey) }
        if let color = merged.color, color != defaults.object(forKey: Profile.colorKey) as? Int {
            defaults.set(color, forKey: Profile.colorKey)
        }
        if let photo = merged.photo { self.photo.receive(photo) }
        clubs.takeMutes(merged.mutes ?? .init())
        store.takeSources(merged.sources ?? [])
        clubs.takeMemberships(merged.groups ?? [])
        store.takeRatings(merged.ratings, reviews: merged.reviews ?? [:], backlog: merged.backlog ?? [])
        if let share = merged.shareRatings, share != sharedRatings {
            defaults.set(share, forKey: Profile.shareRatingsKey)
            clubs.syncRatings()
        }

        history.forgotten = merged.forgotten ?? [:]
        history.changed = merged.changed ?? [:]
        history.seen = current(cloud: true).marks

        // What the groups' servers say about a new group, or your new name.
        if merged.name != oldName || clubs.memberships.map(\.id) != oldGroups {
            Task { await clubs.refreshAll() }
        }
    }

    /// The same profile is always the same bytes, so a launch with
    /// nothing new to save saves nothing.
    private nonisolated static func encoded(_ copy: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(copy)
    }

    /// Coming back to the app: what another device has saved since.
    func lookAgain() async {
        if case .saved = cloud, Date.now.timeIntervalSince(lookedAt) < 30 { return }
        await syncCloud()
    }

    /// Looks every five minutes until the app quits, since a Mac app can
    /// stay open for days.
    func keepLooking() {
        Task {
            while true {
                try? await Task.sleep(for: .seconds(5 * 60), tolerance: .seconds(30))
                await lookAgain()
            }
        }
    }

    func setCloud(_ on: Bool) {
        cloudOn = on
        defaults.set(on, forKey: Self.cloudOnKey)
        cloud = on ? .unknown : .off
        if on { Task { await syncCloud() } }
    }

    /// Off leaves the copy there, for another device or a change of mind.
    /// This is for when it should not be.
    func deleteCloudCopy() async throws {
        do {
            try await cloudProfile?.delete()
            try await cloudLibrary?.delete()
            defaults.removeObject(forKey: Self.cloudTagKey)
        } catch {
            throw CloudFailure(errorDescription: CloudProfile.sentence(for: error))
        }
    }

    struct CloudFailure: LocalizedError { let errorDescription: String? }
}

/// A backup file's bytes, for `fileExporter`.
struct BackupFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

extension Work {
    /// Every key this book could have been backed up under, steadiest
    /// first. The catalog's entry id comes before the edition stamp
    /// because the stamp is sometimes filled in later, and a favourite
    /// saved before that should still find its book.
    var backupKeys: [String] {
        var keys: [String] = []
        if let entryID, !entryID.isEmpty { keys.append("entry:\(entryID)") }
        // Not a fingerprint: it would come before the title, and a rating
        // would no longer find its book on a Mac with another copy.
        if let sourceRef, !sourceRef.isEmpty, !SourceRef.isFingerprint(sourceRef) { keys.append("ref:\(sourceRef)") }
        keys.append("title:\(title.lowercased())|\((author ?? "").lowercased())")
        return keys
    }

    var backupKey: String { backupKeys[0] }

    static func seriesBackupKey(_ key: String) -> String { "series:\(key)" }
}

extension AccountsClient {
    /// The copy on the server, or nil if there is none yet.
    func profile() async throws -> (ProfileBackup.Snapshot, Date)? {
        struct Response: Codable { let profile: ProfileBackup.Snapshot; let updatedAt: Double }
        do {
            let response = try await send(request("GET", "club/accounts/me/profile"), as: Response.self)
            return (response.profile, Date(timeIntervalSince1970: response.updatedAt / 1000))
        } catch AccountsError.server(404, _) {
            return nil
        }
    }

    func saveProfile(_ snapshot: ProfileBackup.Snapshot) async throws -> Date {
        struct Response: Codable { let updatedAt: Double }
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot))
        let response = try await send(request("PUT", "club/accounts/me/profile", body: ["profile": object]), as: Response.self)
        return Date(timeIntervalSince1970: response.updatedAt / 1000)
    }
}
