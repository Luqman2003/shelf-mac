import Foundation

// How two devices agree, by way of the one copy in iCloud:
//
// - Each part of the profile goes by itself, and its newest change wins.
// - Something missing says nothing. Only a removal, which has a date of
//   its own, takes a thing away, and only if it is newer than the thing.
// - What has no date gives way to what has: a version up to 2.1.1 wrote
//   it, or it is from before changes were dated.
// - Dates come from `ProfileHistory.now()`, never earlier than one already
//   seen, so a wrong clock cannot make a later change look older.

extension ProfileBackup.Snapshot {
    /// Each part that changes by itself, by key, with a mark that is
    /// different when the part is. What a group's server says about it
    /// is left out: every device asks for that itself.
    var marks: [String: String] {
        var marks: [String: String] = [:]
        marks["name"] = nonEmpty(name)
        marks["favourite"] = nonEmpty(favourite)
        marks["shareRatings"] = shareRatings.map { "\($0)" }
        marks["color"] = color.map { "\($0)" }
        marks["photo"] = photo.map(Forgotten.digest)
        for (key, rating) in ratings { marks[Forgotten.key(rating: key)] = "\(rating)" }
        for (key, review) in reviews ?? [:] { marks[Forgotten.key(review: key)] = Forgotten.digest(of: Data(review.utf8)) }
        for item in backlog ?? [] { marks[Forgotten.key(backlog: item.id)] = "listed" }
        for (group, members) in mutes?.muted ?? [:] {
            for member in members { marks[Forgotten.key(muted: member, in: group)] = "muted" }
        }
        for (group, member) in mutes?.only ?? [:] { marks[Forgotten.key(onlyIn: group)] = member }
        for source in sources ?? [] { marks[Self.nameKey(source)] = source.name }
        for group in groups ?? [] {
            marks[Self.usesProfileKey(group)] = "\(group.joinedAt.timeIntervalSinceReferenceDate) \(group.usesProfile == true)"
        }
        return marks
    }

    // Not the keys their removals go by: whether a server or a group is
    // still there is `Forgotten.covers`'s to say, by its own dates.
    fileprivate static func nameKey(_ source: CatalogSource) -> String { "serverName:\(Forgotten.digest(of: source))" }
    fileprivate static func usesProfileKey(_ group: Membership) -> String { "usesProfile:\(group.id)" }

    /// Whether the two say the same, whatever order they say it in.
    func matches(_ other: Self) -> Bool {
        marks == other.marks && (changed ?? [:]) == (other.changed ?? [:]) && (forgotten ?? [:]) == (other.forgotten ?? [:])
    }

    /// This device's profile and iCloud's copy as one, the newest change
    /// winning part by part.
    ///
    /// Where neither side has a date, both are from before changes were
    /// dated, and iCloud's is kept, so that every device settles on the
    /// same. `isNext` says that nobody has saved since this device last
    /// did: what differs was then changed here.
    ///
    /// `books` are the keys each book on the shelf answers to.
    func merged(with copy: Self, isNext: Bool = false, books: [[String]] = []) -> Self {
        var merge = Merge(mine: self, copy: copy, isNext: isNext)
        var both = self
        both.name = merge.pick("name", nonEmpty(name), nonEmpty(copy.name))
        both.favourite = merge.pick("favourite", nonEmpty(favourite), nonEmpty(copy.favourite))
        both.shareRatings = merge.pick("shareRatings", shareRatings, copy.shareRatings)
        both.color = merge.pick("color", color, copy.color)
        both.photo = merge.pick("photo", photo, copy.photo)
        both.ratings = merge.pick(ratings, copy.ratings, books: books, key: Forgotten.key(rating:))
        both.reviews = merge.pick(reviews ?? [:], copy.reviews ?? [:], books: books, key: Forgotten.key(review:))
        both.backlog = merge.backlog()
        both.mutes = merge.mutes()
        both.sources = merge.sources()
        both.groups = merge.groups()
        both.changed = merge.changed
        both.forgotten = merge.gone
        return both
    }
}

private func nonEmpty(_ text: String?) -> String? { text?.isEmpty == false ? text : nil }

private struct Merge {
    typealias Snapshot = ProfileBackup.Snapshot
    let mine: Snapshot
    let copy: Snapshot
    let isNext: Bool
    private(set) var gone: [String: Date]
    private(set) var changed: [String: Date] = [:]

    init(mine: Snapshot, copy: Snapshot, isNext: Bool) {
        self.mine = mine
        self.copy = copy
        self.isNext = isNext
        gone = (mine.forgotten ?? [:]).merging(copy.forgotten ?? [:]) { max($0, $1) }
    }

    /// The newer of the two, or nothing if it was removed after both.
    mutating func pick<Value>(_ key: String, _ here: Value?, _ there: Value?) -> Value? {
        let hereAt = mine.changed?[key], thereAt = copy.changed?[key]
        let keepsHere = if here == nil || there == nil {
            here != nil
        } else if hereAt == nil, thereAt == nil {
            isNext
        } else {
            hereAt ?? .distantPast > thereAt ?? .distantPast
        }
        guard let value = keepsHere ? here : there else { return nil }
        let at = keepsHere ? hereAt : thereAt
        if let removed = gone[key], removed >= at ?? .distantPast { return nil }
        changed[key] = at
        return value
    }

    mutating func pick<Value>(_ here: [String: Value], _ there: [String: Value], key: (String) -> String) -> [String: Value] {
        var both: [String: Value] = [:]
        for id in Set(here.keys).union(there.keys) { both[id] = pick(key(id), here[id], there[id]) }
        return both
    }

    /// Ratings or reviews. Two devices can know one book by different
    /// keys, a file from a catalog and the same one from a folder, say.
    /// The newest change under any of a book's keys goes for them all.
    mutating func pick<Value>(
        _ here: [String: Value], _ there: [String: Value], books: [[String]], key: (String) -> String
    ) -> [String: Value] {
        var both = pick(here, there, key: key)
        for ids in books where ids.count > 1 {
            let known = ids.filter { both[$0] != nil || gone[key($0)] != nil }
            let newest = known.filter { both[$0] != nil }
                .max { changed[key($0)] ?? .distantPast < changed[key($1)] ?? .distantPast }
            guard known.count > 1, let newest else { continue }
            let at = changed[key(newest)]
            let removed = known.compactMap { gone[key($0)] }.max()
            let value = removed.map { $0 >= at ?? .distantPast } == true ? nil : both[newest]
            for id in known {
                both[id] = value
                changed[key(id)] = value == nil ? nil : at
                if value == nil { gone[key(id)] = removed }
            }
        }
        return both
    }

    mutating func backlog() -> [BacklogItem] {
        func byID(_ items: [BacklogItem]?) -> [String: BacklogItem] {
            Dictionary((items ?? []).map { ($0.id, $0) }) { first, _ in first }
        }
        return pick(byID(mine.backlog), byID(copy.backlog), key: Forgotten.key(backlog:)).values
            .sorted { ($0.addedAt, $0.id) > ($1.addedAt, $1.id) }
    }

    mutating func mutes() -> ClubStore.Mutes {
        let here = mine.mutes ?? .init(), there = copy.mutes ?? .init()
        var both = ClubStore.Mutes()
        for group in Set(here.muted.keys).union(there.muted.keys) {
            func members(_ mutes: ClubStore.Mutes) -> [String: String] {
                Dictionary((mutes.muted[group] ?? []).map { ($0, $0) }) { first, _ in first }
            }
            let ids = pick(members(here), members(there)) { Forgotten.key(muted: $0, in: group) }
            if !ids.isEmpty { both.muted[group] = ids.keys.sorted() }
        }
        both.only = pick(here.only, there.only, key: Forgotten.key(onlyIn:))
        return both
    }

    /// Matched on address and login, each device keeping the id it has: a
    /// new install adds Gutenberg under an id of its own.
    mutating func sources() -> [CatalogSource] {
        var mine = (mine.sources ?? []).filter { !Forgotten.covers($0, in: gone) }
        var others = (copy.sources ?? []).filter { !Forgotten.covers($0, in: gone) }
        // One id at two addresses: 2.1.1 changes an address and says
        // nothing about the old one.
        func moved(_ source: CatalogSource, in list: [CatalogSource]) -> Bool {
            list.contains { $0.id == source.id && !$0.isSameServer(as: source) }
        }
        if isNext { others.removeAll { moved($0, in: mine) } } else { mine.removeAll { moved($0, in: others) } }

        for index in mine.indices {
            let source = mine[index]
            let other = others.first { $0.isSameServer(as: source) }
            mine[index].name = pick(Snapshot.nameKey(source), source.name, other?.name) ?? source.name
        }
        for other in others where !mine.contains(where: { $0.isSameServer(as: other) }) {
            _ = pick(Snapshot.nameKey(other), nil, other.name)
            mine.append(other)
        }
        return mine
    }

    mutating func groups() -> [Membership] {
        let here = (mine.groups ?? []).filter { !Forgotten.covers($0, in: gone) }
        let there = (copy.groups ?? []).filter { !Forgotten.covers($0, in: gone) }
        let new = there.filter { group in !here.contains { $0.id == group.id } }
        return (here + new).map { group in
            let mine = here.first { $0.id == group.id }, other = there.first { $0.id == group.id }
            // Joined again on the other device: that is the one its token is for.
            var latest = if let mine, let other, other.joinedAt > mine.joinedAt { other } else { group }
            latest.usesProfile = pick(Snapshot.usesProfileKey(group), mine?.usesProfile, other?.usesProfile)
            return latest
        }
    }
}
