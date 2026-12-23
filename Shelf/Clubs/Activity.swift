import Foundation
import Observation
import UserNotifications

// Activity: what happened in your groups that is about you, gathered
// from every group's server into one list, and the notifications the
// app posts about it.
//
// The app asks each group's server itself: when it opens, when it comes
// back to the front, and every fifteen minutes for as long as it runs.
// What is new since the last ask becomes a notification posted by this
// Mac, to this Mac. That needs nobody in the middle, and works with any
// server.

/// What the app tells you about, as Settings › Notifications sets it.
enum NotifySettings {
    static let onKey = "notify.on"
    static let repliesKey = "notify.replies"
    static let commentsKey = "notify.comments"
    static let membersKey = "notify.members"
    static let proposalsKey = "notify.proposals"

    /// How much one group may tell you, on top of the switches above.
    enum Level: String, CaseIterable {
        case all, replies, nothing

        /// As the Notifications page lists a group.
        var label: String {
            switch self {
            case .all: "All activity"
            case .replies: "Replies only"
            case .nothing: "Muted"
            }
        }
    }

    static func levelKey(_ id: Membership.ID) -> String { "notify.level.\(id)" }

    static func level(for id: Membership.ID) -> Level {
        UserDefaults.standard.string(forKey: levelKey(id)).flatMap(Level.init) ?? .all
    }

    static var on: Bool { flag(onKey, default: true) }
    static var replies: Bool { flag(repliesKey, default: true) }
    /// Off unless asked for: a busy group comments a lot.
    static var comments: Bool { flag(commentsKey, default: false) }
    static var members: Bool { flag(membersKey, default: true) }
    static var proposals: Bool { flag(proposalsKey, default: true) }

    private static func flag(_ key: String, default value: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? value
    }

    /// Whether something of this kind, in this group, is worth a
    /// notification.
    static func wants(_ kind: ActivityEvent.Kind, in id: Membership.ID) -> Bool {
        guard on else { return false }
        switch level(for: id) {
        case .nothing: return false
        case .replies: return kind == .reply && replies
        case .all:
            switch kind {
            case .reply: return replies
            case .comment: return comments
            case .joined: return members
            case .proposed: return proposals
            case .other: return false
            }
        }
    }
}

/// Every group's activity in one list, what of it you have read, and
/// the notifications about what is new.
@Observable
@MainActor
final class ActivityStore {
    /// One event, with the group it happened in.
    struct Item: Identifiable, Hashable {
        let group: Membership.ID
        let event: ActivityEvent
        var id: String { "\(group)|\(event.id)" }
    }

    /// For a clicked notification, which arrives with no view to hand it
    /// the store.
    static var current: ActivityStore?

    /// Every group's events as last fetched, newest first.
    private(set) var items: [Item] = []
    /// Groups whose server is too old to list activity.
    private(set) var unsupported: [Membership.ID] = []
    private(set) var loading = false
    private(set) var loadedOnce = false
    /// A notification was clicked: the item to open. The Groups tab picks
    /// it up, opens Activity, and Activity opens the item.
    var requested: Item.ID?

    /// `NotifySettings.comments`, kept here as well because nothing
    /// redraws when a default changes, and the Groups badge is on screen
    /// while its switch is flipped.
    var showsComments = NotifySettings.comments

    /// Read one at a time, by clicking.
    private var read: Set<String> = []
    /// Everything at or before this, per group, is read: "Mark all read".
    private var readUpTo: [String: Double] = [:]
    /// Everything at or before this, per group, has been notified about
    /// or was there before notifications could be.
    private var notifiedUpTo: [String: Double] = [:]

    @ObservationIgnored private let clubs: ClubStore

    private let readKey = "activity.read.v1"
    private let readUpToKey = "activity.readUpTo.v1"
    private let notifiedKey = "activity.notifiedUpTo.v1"

    init(clubs: ClubStore) {
        self.clubs = clubs
        let defaults = UserDefaults.standard
        read = Set(defaults.stringArray(forKey: readKey) ?? [])
        readUpTo = defaults.dictionary(forKey: readUpToKey) as? [String: Double] ?? [:]
        notifiedUpTo = defaults.dictionary(forKey: notifiedKey) as? [String: Double] ?? [:]
    }

    // MARK: What shows

    /// The list as Activity draws it: nobody you blocked, nothing from a
    /// group you have left, and comments in your books only with that
    /// switched on, since a busy group says a lot.
    var shown: [Item] {
        let groups = Set(clubs.memberships.map(\.id))
        return items.filter { item in
            groups.contains(item.group) && (item.event.kind != .comment || showsComments) && visible(item)
        }
    }

    private func visible(_ item: Item) -> Bool {
        if item.event.kind == .other { return false }
        guard let who = item.event.member?.id else { return true }
        switch item.event.kind {
        case .reply, .comment: return clubs.shows(authorID: who, in: item.group)
        default: return !clubs.isBlocked(who, in: item.group)
        }
    }

    func isUnread(_ item: Item) -> Bool {
        item.event.at > (readUpTo[item.group] ?? 0) && !read.contains(item.id)
    }

    /// For the Groups tab and the bell on its list.
    ///
    /// Not the servers' own unread counts: those include comments this
    /// list leaves out (ahead of where you are, or from someone blocked),
    /// and a badge for something you cannot see here never clears.
    var unreadCount: Int { shown.filter(isUnread).count }

    /// For a group's row, and the bell inside it.
    func unreadCount(in id: Membership.ID) -> Int {
        shown.filter { $0.group == id && isUnread($0) }.count
    }

    func markRead(_ item: Item) {
        guard isUnread(item) else { return }
        read.insert(item.id)
        save()
        withdraw([item.id])
    }

    /// Comments read in the book itself.
    ///
    /// By id rather than by item: the reader asks the server afresh, so
    /// it can show a comment this list has not fetched yet, which would
    /// then arrive as news. The Mac cannot tell whether the server
    /// will call one a reply, so both names are kept; the next refresh
    /// drops the one that matches nothing.
    func markRead(_ comments: [ClubComment], in group: Membership.ID) {
        let ids = comments
            .filter { !$0.isMine && $0.createdAt > (readUpTo[group] ?? 0) }
            .flatMap { ["\(group)|reply:\($0.id)", "\(group)|comment:\($0.id)"] }
            .filter { !read.contains($0) }
        guard !ids.isEmpty else { return }
        read.formUnion(ids)
        save()
        withdraw(ids)
    }

    /// Everything in one group, or in every group (nil), as read.
    func markAllRead(in group: Membership.ID? = nil) {
        let scope = shown.filter { group == nil || $0.group == group }
        for item in scope {
            readUpTo[item.group] = max(readUpTo[item.group] ?? 0, item.event.at)
        }
        let groups = Set(scope.map(\.group))
        read = read.filter { id in !groups.contains { id.hasPrefix("\($0)|") } }
        save()
        withdraw(scope.map(\.id))
    }

    /// Takes notifications about these out of Notification Center.
    private func withdraw(_ ids: [Item.ID]) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
    }

    // MARK: Fetching

    /// Asks every group again, then posts what is new.
    ///
    /// A group first met here starts with everything older than a day
    /// read and nothing notified, so updating the app, or joining a
    /// group with a month behind it, never arrives as a pile.
    func refresh() async {
        guard !loading else { return }
        loading = true
        defer {
            loading = false
            loadedOnce = true
        }

        let now = Date().timeIntervalSince1970 * 1000
        var all: [Item] = []
        var cannot: [Membership.ID] = []
        for membership in clubs.memberships where !membership.token.isEmpty {
            do {
                let client = ClubClient(host: membership.host)
                guard let events = try await client.activity(clubID: membership.clubID, token: membership.token) else {
                    cannot.append(membership.id)
                    continue
                }
                all += events.map { Item(group: membership.id, event: $0) }
            } catch {
                // Off, or out of reach: keep what it said last time.
                all += items.filter { $0.group == membership.id }
            }
            if readUpTo[membership.id] == nil { readUpTo[membership.id] = now - 86_400_000 }
            if notifiedUpTo[membership.id] == nil { notifiedUpTo[membership.id] = now }
        }
        items = all.sorted { $0.event.at > $1.event.at }
        unsupported = cannot

        // Read marks for what has aged out of every list are no use.
        let ids = Set(items.map(\.id))
        read = read.filter { ids.contains($0) }
        save()

        await post()
    }

    /// Asks again every fifteen minutes until the app quits. Held here
    /// rather than by a view, because a Mac app runs on with its window
    /// closed. The wait counts time asleep, so a Mac that wakes looks
    /// soon after.
    func keepLooking() {
        Task {
            while true {
                try? await Task.sleep(for: .seconds(15 * 60), tolerance: .seconds(60))
                if UserDefaults.standard.object(forKey: "social") as? Bool ?? true { await refresh() }
            }
        }
    }

    // MARK: Notifications

    /// Asks macOS whether the app may notify, once, when there is a group
    /// to be told about and the switch in Settings is on.
    func askIfNeeded() async {
        guard NotifySettings.on, !clubs.memberships.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    /// Posts one notification for each new event worth one, at most a
    /// few per group, and moves each group's mark past what it saw. The
    /// mark moves even when nothing may be posted, so turning
    /// notifications on later does not bring a backlog with it.
    private func post() async {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        let allowed = NotifySettings.on && (status == .authorized || status == .provisional)

        for membership in clubs.memberships {
            let mine = items.filter { $0.group == membership.id }
            guard let newest = mine.first?.event.at else { continue }
            let since = notifiedUpTo[membership.id] ?? newest
            if allowed {
                let fresh = mine
                    .filter { $0.event.at > since && isUnread($0) && visible($0) }
                    .filter { NotifySettings.wants($0.event.kind, in: membership.id) }
                    .reversed()
                for item in fresh.suffix(5) {
                    let content = UNMutableNotificationContent()
                    content.title = membership.clubName
                    content.body = item.event.sentence(in: membership.clubName, quoting: true)
                    content.sound = .default
                    content.threadIdentifier = membership.id
                    content.userInfo = ["activity": item.id]
                    try? await center.add(UNNotificationRequest(identifier: item.id, content: content, trigger: nil))
                }
            }
            notifiedUpTo[membership.id] = max(since, newest)
        }
        save()
    }

    private func save() {
        let defaults = UserDefaults.standard
        defaults.set(Array(read.prefix(500)), forKey: readKey)
        defaults.set(readUpTo, forKey: readUpToKey)
        defaults.set(notifiedUpTo, forKey: notifiedKey)
    }
}

extension ActivityEvent {
    /// Who did what, in a sentence: "Maya replied to your comment".
    /// `group` is said only where it is needed: a join says where.
    func sentence(in group: String?, quoting: Bool = false) -> String {
        let who = member?.displayName ?? "Someone"
        var said = switch kind {
        case .reply: "\(who) replied to your comment"
        case .comment: "\(who) commented on \(bookTitle ?? "your book")"
        case .joined: "\(who) joined \(group ?? "the group")"
        case .proposed: member == nil
            ? "\(bookTitle ?? "A book") was suggested"
            : "\(who) suggested \(bookTitle ?? "a book")"
        case .other: "\(who) did something new"
        }
        if quoting, let quote { said += ": \(quote)" }
        return said
    }

    /// What was said, in quotation marks, or what was attached.
    var quote: String? {
        if let text, !text.isEmpty { return "“\(text)”" }
        return hasMedia == true ? "Sent a photo" : nil
    }

    /// Where in the book: "Ch. 12" on a page of a series, "Page 3" in
    /// a comic of one chapter, else the chapter's own name, else how
    /// far in.
    var place: String? {
        guard let anchor else { return nil }
        if let chapter = anchor.chapter {
            return "Ch. \(chapter.formatted(.number.precision(.fractionLength(0 ... 1))))"
        }
        if let page = anchor.page { return "Page \(page + 1)" }
        if let title = anchor.chapterTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }
        if let progression = anchor.progression { return "\(Int(progression * 100))%" }
        return nil
    }
}

/// Hears a clicked notification and hands it to Activity. Set as the
/// notification centre's delegate before launch finishes, so a click that
/// opens the app is not missed.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    /// In the app already: a banner, as outside it, except over an open
    /// book, where it would be an interruption; there it goes straight
    /// to Notification Centre and the bell says it.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let reading = await MainActor.run { ReaderPresence.shared.isOpen }
        return reading ? [.list] : [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo["activity"] as? String else { return }
        await MainActor.run { ActivityStore.current?.requested = id }
    }
}
