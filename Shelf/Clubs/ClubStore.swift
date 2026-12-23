import Foundation
import Observation

/// One membership: a club, on a host, under a name chosen for it.
///
/// There is no account above this. Someone in three clubs has three
/// memberships with three display names and nothing joining them —
/// which is the privacy model, and it only holds because there is no
/// profile for these to point at.
struct Membership: Codable, Hashable, Identifiable {
    let id: String
    let host: URL
    let clubID: String
    var clubName: String
    let sourceRef: String
    var displayName: String
    let isOwner: Bool
    let joinedAt: Date
    /// Index into `Identity.all`, as the host picked it. Nil until
    /// the group's state has been fetched once.
    var color: Int?
    /// The group's photo on its server.
    var photo: String?
    /// Whether the group knows you by your profile, so a new profile
    /// photo goes there too. Nil for a group from before this was asked,
    /// which is treated as no.
    var usesProfile: Bool?

    /// The member token, which is deliberately **not** encoded with the
    /// rest of this.
    ///
    /// Everything above is a label: which club, on whose machine, under
    /// what name. This is the credential, and it lives in the Keychain
    /// keyed by `id`. `ClubStore` puts it back on the way in and takes
    /// it off on the way out, so nothing else has to know.
    var token: String

    /// Empty when the Keychain had nothing for this membership —
    /// restored to a new device, say. The club is still listed, because
    /// silently dropping it would be worse, but nothing it does will
    /// work until the member joins again.
    var needsRejoining: Bool { token.isEmpty }

    private enum CodingKeys: String, CodingKey {
        case id, host, clubID, clubName, sourceRef, displayName, isOwner, joinedAt, color, photo, usesProfile
    }

    init(
        host: URL,
        club: Club,
        displayName: String,
        token: String,
        isOwner: Bool,
        color: Int? = nil,
        usesProfile: Bool? = nil,
        joinedAt: Date = Date()
    ) {
        // Keyed by host and club, so rejoining the same club replaces
        // the old membership instead of stacking up beside it.
        id = "\(host.absoluteString)#\(club.id)"
        self.host = host
        clubID = club.id
        clubName = club.name
        sourceRef = club.sourceRef
        self.displayName = displayName
        self.token = token
        self.isOwner = isOwner
        self.color = color
        self.usesProfile = usesProfile
        self.joinedAt = joinedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        host = try container.decode(URL.self, forKey: .host)
        clubID = try container.decode(String.self, forKey: .clubID)
        clubName = try container.decode(String.self, forKey: .clubName)
        sourceRef = try container.decode(String.self, forKey: .sourceRef)
        displayName = try container.decode(String.self, forKey: .displayName)
        isOwner = try container.decode(Bool.self, forKey: .isOwner)
        joinedAt = try container.decode(Date.self, forKey: .joinedAt)
        color = try container.decodeIfPresent(Int.self, forKey: .color)
        photo = try container.decodeIfPresent(String.self, forKey: .photo)
        usesProfile = try container.decodeIfPresent(Bool.self, forKey: .usesProfile)
        // Filled in by the store, from the Keychain.
        token = ""
    }
}

/// The clubs this Mac belongs to.
///
/// Two stores, on purpose. The list of clubs is ordinary data and lives
/// in `UserDefaults`; the tokens are credentials and live in the
/// Keychain. Keeping them together was the old arrangement and the
/// wrong one — defaults are copied into unencrypted device backups, and
/// a token is the whole of a member's identity, with no password behind
/// it and no account to reset.
@Observable
@MainActor
final class ClubStore {
    private(set) var memberships: [Membership] = []

    /// Each group's books as last fetched, by membership id. Kept so
    /// the reader can tell which group a book belongs to without asking
    /// every server each time a book opens.
    private(set) var books: [Membership.ID: [GroupBook]] = [:]

    /// How many people are in each group, as last fetched this run.
    private(set) var memberCounts: [Membership.ID: Int] = [:]

    /// Each group's members as last fetched, for the dots on the
    /// Groups list before the servers have answered.
    private(set) var members: [Membership.ID: [ClubMember]] = [:]

    /// What each group's server can do, as last fetched this run.
    private(set) var features: [Membership.ID: GroupState.Features] = [:]

    /// Reports waiting for you in the groups you host.
    private(set) var reportCounts: [Membership.ID: Int] = [:]

    /// Whom you have blocked, by group: member ids, which mean nothing
    /// outside their group. The screens say "block" because App Review
    /// looks for that. It is still "muted" here, the app's first word for
    /// it, so that the backups people already have can be read. Kept on
    /// this Mac and in your profile backup only, so neither they nor whoever
    /// runs the server ever learns of it.
    private(set) var muted: [Membership.ID: Set<String>] = [:]

    /// The one member whose comments you are reading alone, by group.
    private(set) var only: [Membership.ID: String] = [:]

    private let defaultsKey = "clubs.memberships.v1"
    private let booksKey = "clubs.books.v1"
    private let membersKey = "clubs.members.v1"
    private let mutesKey = "clubs.mutes.v1"
    private let inviteExpiryKey = "clubs.inviteExpiry.v1"

    /// A group joined, left or renamed, for the iCloud copy.
    @ObservationIgnored var membershipsChanged: (() -> Void)?

    private let history: ProfileHistory
    private var defaults: UserDefaults { history.defaults }

    init(history: ProfileHistory = ProfileHistory()) {
        self.history = history
        load()
    }

    /// The groups you are in, once another device's have been merged with
    /// these. Each token comes through iCloud Keychain, which can arrive
    /// after the copy does; until it is here the group asks to be joined
    /// again, and `refillTokens` picks it up when it lands.
    func takeMemberships(_ merged: [Membership]) {
        let before = memberships
        memberships = merged.map { membership in
            let here = before.first { $0.id == membership.id && $0.joinedAt == membership.joinedAt }
            var taken = membership
            taken.token = here?.token ?? ClubTokens.token(for: membership.id) ?? ""
            return taken
        }
        guard memberships != before else { return }
        for left in before where !memberships.contains(where: { $0.id == left.id }) {
            books[left.id] = nil
            members[left.id] = nil
        }
        save()
    }

    /// Tokens iCloud Keychain delivered since: for a group that came with
    /// the iCloud copy, or one joined again on another device.
    func refillTokens() {
        var filled = false
        for index in memberships.indices {
            if let token = ClubTokens.token(for: memberships[index].id), token != memberships[index].token {
                memberships[index].token = token
                filled = true
            }
        }
        if filled { save() }
    }

    /// Fetches a group and remembers its books and name.
    @discardableResult
    func refresh(_ membership: Membership) async throws -> GroupState {
        let state = try await ClubClient(host: membership.host).group(clubID: membership.clubID, token: membership.token)
        apply(state, to: membership.id)
        return state
    }

    func apply(_ state: GroupState, to id: Membership.ID) {
        books[id] = (state.books ?? []) + (state.finished ?? [])
        memberCounts[id] = state.members.count
        members[id] = state.members
        features[id] = state.features ?? GroupState.Features()
        reportCounts[id] = state.reports ?? 0
        syncRatings()
        if let i = memberships.firstIndex(where: { $0.id == id }) {
            memberships[i].clubName = state.club.name
            memberships[i].color = state.club.color
            memberships[i].photo = state.club.photo
            if let you = state.you { memberships[i].displayName = you.displayName }
        }
        save()
    }

    /// Every group again, so the badges on the Groups tab and its list
    /// are current. Failures are quiet: the badge keeps its last count.
    func refreshAll() async {
        refillTokens()
        for membership in memberships where !membership.token.isEmpty {
            _ = try? await refresh(membership)
        }
    }

    // MARK: Unread

    /// You opened a book's comments. Its "1 new" clears at once; the
    /// server hears about it in the background and the next refresh
    /// brings back anything that arrived in between.
    func markSeen(bookID: String, upTo: Double, in membership: Membership) {
        if let index = books[membership.id]?.firstIndex(where: { $0.id == bookID }) {
            books[membership.id]?[index].unread = 0
            save()
        }
        let host = membership.host, token = membership.token
        Task { try? await ClubClient(host: host).markSeen(bookID: bookID, upTo: upTo, token: token) }
    }

    /// The group book a copy belongs to, in one membership.
    func book(forSourceRef ref: String, in membership: Membership) -> GroupBook? {
        books[membership.id]?.first { $0.sourceRef == ref }
    }

    @discardableResult
    func join(host: URL, club: Club, displayName: String, token: String, isOwner: Bool = false, color: Int? = nil, usesProfile: Bool? = nil) -> Membership.ID {
        let membership = Membership(
            host: host,
            club: club,
            displayName: displayName,
            token: token,
            isOwner: isOwner,
            color: color,
            usesProfile: usesProfile,
            joinedAt: history.now()
        )
        memberships.removeAll { $0.id == membership.id }
        memberships.append(membership)
        ClubTokens.save(token, for: membership.id)
        save()
        membershipsChanged?()
        return membership.id
    }

    /// Whether a group follows your profile photo from now on.
    func setUsesProfile(_ on: Bool, in id: Membership.ID) {
        guard let index = memberships.firstIndex(where: { $0.id == id }) else { return }
        memberships[index].usesProfile = on
        save()
        membershipsChanged?()
    }

    /// Leaves the group on its server and forgets it here, or for its
    /// host, disbands it. One already gone is only forgotten.
    func quit(_ membership: Membership) async throws {
        let client = ClubClient(host: membership.host)
        do {
            if membership.isOwner {
                try await client.disband(clubID: membership.clubID, token: membership.token)
            } else {
                try await client.leave(clubID: membership.clubID, token: membership.token)
            }
        } catch ClubError.gone {}
        leave(membership)
    }

    func leave(_ membership: Membership) {
        memberships.removeAll { $0.id == membership.id }
        books[membership.id] = nil
        members[membership.id] = nil
        for member in muted[membership.id] ?? [] { history.record(Forgotten.key(muted: member, in: membership.id)) }
        if only[membership.id] != nil { history.record(Forgotten.key(onlyIn: membership.id)) }
        muted[membership.id] = nil
        only[membership.id] = nil
        forgetInvite(for: membership.id)
        // The token is dead on the server the moment the membership is;
        // leaving it on the Mac would only be a secret nobody can use
        // and nobody meant to keep.
        ClubTokens.delete(membership.id)
        history.record(Forgotten.key(group: membership.id), after: membership.joinedAt)
        save()
        membershipsChanged?()
    }

    /// Whether this Mac is in a club reading a given edition.
    /// The group reading this edition: one where it is a group book,
    /// else one that was started on it before groups had shelves.
    /// Tells every group reading this book how far along you are. Only
    /// groups where you have started the book hear about it, the same
    /// rule the reader follows: marking a book finished on your shelf
    /// should not sign you up to read it with a group you never opened
    /// it in.
    ///
    /// The requests run off the main thread, so that quitting can wait
    /// there for them.
    @discardableResult
    func shareProgress(sourceRef: String?) -> [Task<Void, Never>] {
        guard let sourceRef, let progress = yourProgress?(sourceRef) else { return [] }
        let chapter = yourChapter?(sourceRef)
        return memberships.filter { !$0.token.isEmpty }.compactMap { membership in
            guard let book = book(forSourceRef: sourceRef, in: membership), book.youRead else { return nil }
            let host = membership.host, token = membership.token
            return Task.detached { _ = try? await ClubClient(host: host).setProgress(progress, chapter: chapter, bookID: book.id, token: token) }
        }
    }

    /// How far through the book with this ref your shelf says you are,
    /// as the group should see it: a manga series counts as a whole,
    /// not as the chapter you happen to be in. Set once by the app.
    @ObservationIgnored var yourProgress: ((String) -> Double?)?

    /// For a manga: the chapter you are on and how far into it, which is
    /// what a comment on one of its pages is measured against before it
    /// reaches your Activity. Set once by the app.
    @ObservationIgnored var yourChapter: ((String) -> (chapter: Double, progress: Double)?)?

    /// Your stars for a book by its source ref: what your shelf says,
    /// or nil when it has none or you have stopped sharing. Set once by
    /// the app, so this store needs no idea where ratings live.
    @ObservationIgnored var yourRating: ((String) -> Double?)?

    /// Brings every group book you read in line with your shelf's
    /// stars. Only differences go out, so this is cheap to call after
    /// any change and after every refresh.
    func syncRatings() {
        guard let yourRating else { return }
        for membership in memberships where !membership.token.isEmpty {
            for (index, book) in (books[membership.id] ?? []).enumerated() {
                guard let reader = book.readers.firstIndex(where: \.isYou) else { continue }
                let wanted = yourRating(book.sourceRef)
                guard book.readers[reader].rating != wanted else { continue }
                books[membership.id]?[index].readers[reader].rating = wanted
                let host = membership.host, token = membership.token
                Task { try? await ClubClient(host: host).setRating(wanted, bookID: book.id, token: token) }
            }
        }
    }

    /// Every group with this edition on its shelf, in the order you
    /// joined them.
    func memberships(forSourceRef ref: String) -> [Membership] {
        memberships.filter { book(forSourceRef: ref, in: $0) != nil }
    }

    func membership(forSourceRef ref: String) -> Membership? {
        memberships.first { book(forSourceRef: ref, in: $0) != nil }
            ?? memberships.first { $0.sourceRef == ref }
    }

    // MARK: Invites

    /// The invite code you last made for a group you host, and when it
    /// stops working.
    ///
    /// The server keeps only a hash of a code, so the Mac that made
    /// it is the only place it can be read again. The code goes in the
    /// Keychain beside the member token, since it lets a stranger in;
    /// when it expires is just a date.
    func invite(for id: Membership.ID) -> GroupInvite? {
        guard let code = ClubTokens.token(for: Self.inviteKey(id)) else { return nil }
        let expiries = defaults.dictionary(forKey: inviteExpiryKey) as? [String: Double] ?? [:]
        return GroupInvite(code: code, expiresAt: expiries[id])
    }

    func remember(_ invite: GroupInvite, for id: Membership.ID) {
        ClubTokens.save(invite.code, for: Self.inviteKey(id))
        var expiries = defaults.dictionary(forKey: inviteExpiryKey) as? [String: Double] ?? [:]
        expiries[id] = invite.expiresAt
        defaults.set(expiries, forKey: inviteExpiryKey)
    }

    /// After leaving, or once the server has retired the code, as it
    /// does when the host removes somebody.
    func forgetInvite(for id: Membership.ID) {
        ClubTokens.delete(Self.inviteKey(id))
        var expiries = defaults.dictionary(forKey: inviteExpiryKey) as? [String: Double] ?? [:]
        expiries[id] = nil
        defaults.set(expiries, forKey: inviteExpiryKey)
    }

    private static func inviteKey(_ id: Membership.ID) -> String { "invite:\(id)" }

    // MARK: Blocking

    func isBlocked(_ memberID: String, in id: Membership.ID) -> Bool {
        muted[id]?.contains(memberID) ?? false
    }

    func setBlocked(_ on: Bool, memberID: String, in id: Membership.ID) {
        var set = muted[id] ?? []
        if on {
            set.insert(memberID)
        } else {
            set.remove(memberID)
            history.record(Forgotten.key(muted: memberID, in: id))
        }
        muted[id] = set.isEmpty ? nil : set
        if on, only[id] == memberID {
            only[id] = nil
            history.record(Forgotten.key(onlyIn: id))
        }
        saveMutes()
    }

    /// Shows one member's comments alone, or everyone's again (nil).
    func setOnly(_ memberID: String?, in id: Membership.ID) {
        only[id] = memberID
        if let memberID {
            if muted[id]?.remove(memberID) != nil { history.record(Forgotten.key(muted: memberID, in: id)) }
        } else {
            history.record(Forgotten.key(onlyIn: id))
        }
        saveMutes()
    }

    /// Whether a comment by `authorID` shows in a group, by whom you blocked.
    /// A comment from someone who has left (no id) always shows.
    func shows(authorID: String?, in id: Membership.ID) -> Bool {
        guard let authorID else { return only[id] == nil }
        if let alone = only[id] { return alone == authorID }
        return !isBlocked(authorID, in: id)
    }

    /// The comments on a thread that you see: none by people you have
    /// blocked, and no replies under a comment of theirs, which go with
    /// it. The comments sheet, the page badges, the unread counts and
    /// the highlights all count with this, so a page never says it has
    /// comments that the sheet then does not show.
    func visibleComments(of thread: ClubThread, in id: Membership.ID) -> [ClubComment] {
        let byID = thread.commentsByID
        return thread.comments.filter { comment in
            guard shows(authorID: comment.authorId, in: id) else { return false }
            guard let root = ClubThread.root(of: comment, in: byID), let top = byID[root] else { return true }
            return shows(authorID: top.authorId, in: id)
        }
    }

    /// For the profile backup: mutes travel with you to a new Mac.
    struct Mutes: Codable, Equatable {
        var muted: [String: [String]] = [:]
        var only: [String: String] = [:]
    }

    var backupMutes: Mutes {
        Mutes(muted: muted.mapValues { Array($0).sorted() }, only: only)
    }

    /// A backup's mutes, added to this Mac's.
    func restoreMutes(_ mutes: Mutes) {
        for (id, ids) in mutes.muted { muted[id, default: []].formUnion(ids) }
        for (id, member) in mutes.only where only[id] == nil { only[id] = member }
        saveMutes()
    }

    /// Whom you blocked, once another device's have been merged with these.
    func takeMutes(_ merged: Mutes) {
        guard merged != backupMutes else { return }
        muted = merged.muted.mapValues(Set.init)
        only = merged.only
        saveMutes()
    }

    /// Called after mutes change, so the backup can be scheduled.
    @ObservationIgnored var mutesChanged: (() -> Void)?

    private func saveMutes() {
        if let data = try? JSONEncoder().encode(backupMutes) {
            defaults.set(data, forKey: mutesKey)
        }
        mutesChanged?()
    }

    // MARK: Persistence

    private func save() {
        // Only where there is none: one that differs is newer, from
        // joining again on another device.
        for membership in memberships where !membership.token.isEmpty && ClubTokens.token(for: membership.id) == nil {
            ClubTokens.save(membership.token, for: membership.id)
        }
        // `Membership` does not encode its token, so what lands here is
        // only the labels.
        guard let data = try? JSONEncoder().encode(memberships) else { return }
        defaults.set(data, forKey: defaultsKey)
        if let data = try? JSONEncoder().encode(books) {
            defaults.set(data, forKey: booksKey)
        }
        if let data = try? JSONEncoder().encode(members) {
            defaults.set(data, forKey: membersKey)
        }
    }

    private func load() {
        if let data = defaults.data(forKey: booksKey),
           let decoded = try? JSONDecoder().decode([Membership.ID: [GroupBook]].self, from: data) {
            books = decoded
        }
        if let data = defaults.data(forKey: membersKey),
           let decoded = try? JSONDecoder().decode([Membership.ID: [ClubMember]].self, from: data) {
            members = decoded
        }
        if let data = defaults.data(forKey: mutesKey),
           let decoded = try? JSONDecoder().decode(Mutes.self, from: data) {
            muted = decoded.muted.mapValues(Set.init)
            only = decoded.only
        }
        guard
            let data = defaults.data(forKey: defaultsKey),
            var decoded = try? JSONDecoder().decode([Membership].self, from: data)
        else { return }

        // Anything written before the tokens moved still has them
        // inline. Read those out of the same payload, put them where
        // they belong, and rewrite without them.
        let stranded = legacyTokens(in: data)
        var moved = false

        for index in decoded.indices {
            if let token = ClubTokens.token(for: decoded[index].id) {
                decoded[index].token = token
            } else if let token = stranded[decoded[index].id], !token.isEmpty {
                decoded[index].token = token
                ClubTokens.save(token, for: decoded[index].id)
                moved = true
            }
        }

        // Nothing is ever dropped here, even with no token to be found.
        // A Keychain read can come back empty for reasons that have
        // nothing to do with the membership — a device that has not
        // been unlocked since boot, a restore that did not carry the
        // Keychain across — and deleting the list on the strength of
        // one empty read would be unrecoverable. A membership with no
        // token says so instead, and rejoining fixes it.
        memberships = decoded
        if moved { save() }
    }

    /// Tokens left in an old defaults payload, by membership id.
    private func legacyTokens(in data: Data) -> [String: String] {
        struct Legacy: Decodable {
            let id: String
            let token: String?
        }
        guard let rows = try? JSONDecoder().decode([Legacy].self, from: data) else { return [:] }
        return Dictionary(
            rows.compactMap { row in row.token.map { (row.id, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
    }
}
