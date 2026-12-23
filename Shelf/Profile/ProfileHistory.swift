import CryptoKit
import Foundation

/// When each part of the profile changed on this device, so that between
/// two devices the newest change wins.
///
/// A part is whatever changes by itself: the name, one book's rating, one
/// server. `ProfileBackup.Snapshot.marks` lists them.
struct ProfileHistory {
    var defaults = UserDefaults.standard
    var clock: () -> Date = { Date() }

    /// Parts removed, and when. Older versions pass these along.
    var forgotten: [String: Date] {
        get { dates("profile.forgotten") }
        nonmutating set { keep(newValue, "profile.forgotten") }
    }

    /// Parts changed, and when. One that has no date is from before
    /// changes were dated, and gives way to any that has.
    var changed: [String: Date] {
        get { dates("profile.changed") }
        nonmutating set { keep(newValue, "profile.changed") }
    }

    /// The profile's marks at the last look. Nil on the first launch that
    /// keeps a history.
    var seen: [String: String]? {
        get { defaults.dictionary(forKey: "profile.seen") as? [String: String] }
        nonmutating set { defaults.set(newValue, forKey: "profile.seen") }
    }

    /// Now, or just after the latest change known here if this clock is
    /// behind another device's: a change made after seeing another one
    /// always counts as newer.
    func now() -> Date {
        let latest = [forgotten.values.max(), changed.values.max()].compactMap(\.self).max() ?? .distantPast
        return max(clock(), latest.addingTimeInterval(0.001))
    }

    /// Dates a `Forgotten` key: something removed, or a server added.
    /// `after` is for a removal that has to be newer than what it removes.
    func record(_ key: String, after: Date = .distantPast) {
        forgotten[key] = max(now(), after.addingTimeInterval(0.001))
    }

    /// At launch, before anything can change: a value that is not the one
    /// last seen is an older one, whose replacement was never written,
    /// because the app was ended or the disk was full. It loses its date,
    /// so that it gives way to the newer value and never replaces it.
    ///
    /// Returns whether there was any. On the first launch that keeps a
    /// history nothing has been seen, and nothing has a date to lose.
    func settle(on marks: [String: String]) -> Bool {
        let old = seen.map { seen in marks.keys.filter { seen[$0] != marks[$0] } } ?? []
        var changed = changed
        for key in old { changed[key] = nil }
        if !old.isEmpty { self.changed = changed }
        seen = (seen ?? [:]).merging(marks) { $1 }
        return !old.isEmpty
    }

    /// For another Apple account, whose devices saw none of what was
    /// changed or removed under the last one.
    func forgetDates() {
        changed = [:]
        forgotten = [:]
    }

    /// Dates whatever is different from the last look. Something missing
    /// is no change unless its removal was recorded: a book taken off the shelf
    /// takes its rating with it, and that is not clearing the rating.
    ///
    /// `books` are the keys each book on the shelf answers to.
    func note(_ marks: [String: String], books: () -> [[String]]) {
        var seen = seen ?? [:]
        var changed = changed
        let gone = forgotten
        let before = seen
        let when = now()
        lazy var alike = Dictionary(books().flatMap { keys in keys.map { ($0, keys) } }) { first, _ in first }
        for (key, mark) in marks where seen[key] != mark {
            // A book that has just been given a steadier key keeps the
            // date it had under the old one.
            let prefix = ["rating:", "review:"].first { key.hasPrefix($0) }
            if before[key] == nil, let prefix,
               let old = alike[String(key.dropFirst(prefix.count))]?.map({ prefix + $0 }).first(where: { before[$0] == mark }) {
                changed[key] = changed[old]
            } else if key != "color" || before[key] != nil {
                // The first color is dealt at random, not chosen.
                changed[key] = when
            }
            seen[key] = mark
        }
        for key in before.keys where marks[key] == nil && gone[key] != nil {
            seen[key] = nil
            changed[key] = nil
        }
        self.changed = changed
        self.seen = seen
    }

    private func dates(_ key: String) -> [String: Date] {
        (defaults.dictionary(forKey: key) as? [String: Double] ?? [:]).mapValues { Date(timeIntervalSince1970: $0) }
    }

    private func keep(_ dates: [String: Date], _ key: String) {
        defaults.set(dates.mapValues(\.timeIntervalSince1970), forKey: key)
    }
}

/// What a removed part is called in `ProfileHistory.forgotten`.
enum Forgotten {
    static func key(source id: UUID) -> String { "source:\(id.uuidString)" }
    static func key(group id: Membership.ID) -> String { "group:\(id)" }
    static func key(rating key: String) -> String { "rating:\(key)" }
    static func key(review key: String) -> String { "review:\(key)" }
    static func key(muted member: String, in group: Membership.ID) -> String { "mute:\(group) \(member)" }
    static func key(onlyIn group: Membership.ID) -> String { "only:\(group)" }
    /// Hashed for the reason a server is: the id starts with its address.
    static func key(backlog id: BacklogItem.ID) -> String { "backlog:\(digest(of: Data(id.utf8)))" }

    /// The server by its address and login, whatever id a device knows it
    /// by: 2.0 to 2.1.1 gave every server a new id at each launch, so two
    /// devices hold the same one under two. Hashed, because this outlives
    /// the server and some catalogs have a key in their address.
    static func key(server: CatalogSource) -> String { "server:\(digest(of: server))" }

    /// The same server added by hand, which outdoes an earlier removal.
    /// Older versions pass it along with the rest.
    static func key(added server: CatalogSource) -> String { "added:\(digest(of: server))" }

    static func digest(of server: CatalogSource) -> String {
        digest(of: Data("\(server.rootURL.absoluteString)|\(server.username ?? "")".utf8))
    }

    static func digest(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Whether this server was removed, here or on another device.
    static func covers(_ source: CatalogSource, in gone: [String: Date]) -> Bool {
        if gone[key(source: source.id)] != nil { return true }
        guard let removed = gone[key(server: source)] else { return false }
        return removed > gone[key(added: source)] ?? .distantPast
    }

    /// Whether this group was left. One joined again since is kept.
    static func covers(_ group: Membership, in gone: [String: Date]) -> Bool {
        guard let left = gone[key(group: group.id)] else { return false }
        return left >= group.joinedAt
    }
}
