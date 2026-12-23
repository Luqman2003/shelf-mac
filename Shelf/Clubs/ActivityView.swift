import SwiftUI

/// Activity, as the Final draws it: who replied to you, who joined and
/// what was suggested, across every group or in one, newest first. A
/// reply opens the book at it; anything else opens its group.
///
/// Reached from the bell on the Groups list (every group) and the bell
/// inside a group (that group, to begin with).
struct ActivityView: View {
    /// The group this was opened from, if any.
    let group: Membership.ID?

    @Environment(ActivityStore.self) private var activity
    @Environment(ClubStore.self) private var clubs
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    /// The group shown, or nil for all of them.
    @State private var filter: Membership.ID?
    @State private var only: Only = .all
    @State private var reading: Reading?
    @State private var openGroup: Membership?
    @State private var settingsOpen = false

    enum Only { case all, replies, unread }

    /// A book opened at a comment.
    struct Reading: Identifiable {
        let id = UUID()
        let work: Work
        let visit: ReaderVisit
    }

    init(group: Membership.ID? = nil) {
        self.group = group
        _filter = State(initialValue: group)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader {
                    RoundButton(systemImage: "slider.horizontal.3", label: "Notification settings") { settingsOpen = true }
                }
                titleRow
                chips

                if unsupportedHere.count > 0 {
                    Notice(text: unsupportedText, systemImage: "info.circle")
                }

                if !fresh.isEmpty {
                    section(fresh, title: "New · \(fresh.count)", markAll: true)
                }
                if !earlier.isEmpty {
                    section(earlier, title: "Earlier", markAll: false)
                }
                if fresh.isEmpty, earlier.isEmpty {
                    if activity.loading, !activity.loadedOnce {
                        LoadingLine(text: "Asking your groups…")
                    } else {
                        EmptyHint(title: emptyTitle, message: emptyMessage)
                            .padding(.top, 24)
                    }
                }
            }
            .pageColumn(Token.Width.flow)
        }
        .shelfScreen()
        .dropdownHost()
        .refreshable { await activity.refresh() }
        .menuCommand(.refresh) { Task { await activity.refresh() } }
        .task {
            await activity.askIfNeeded()
            await activity.refresh()
        }
        // A notification was clicked.
        .task(id: activity.requested) { await openRequested() }
        .navigationDestination(isPresented: $settingsOpen) { NotificationSettings() }
        .navigationDestination(item: $openGroup) { GroupView(membership: $0) }
        .cover(item: $reading, onDismiss: { Task { await activity.refresh() } }) {
            ReaderScreen(work: $0.work, visit: $0.visit)
        }
    }

    // MARK: Header

    private var titleRow: some View {
        HStack(spacing: 12) {
            ScreenTitle("Activity")
            Spacer(minLength: 8)
            if clubs.memberships.count > 1 {
                GroupFilter(selection: $filter, groups: clubs.memberships)
            }
        }
    }

    private var chips: some View {
        let unread = scoped.filter(activity.isUnread).count
        return HStack(spacing: 8) {
            Pill(title: "All", selected: only == .all) { only = .all }
            Pill(title: "Replies", selected: only == .replies) { only = .replies }
            Pill(title: unread > 0 ? "Unread · \(unread)" : "Unread", selected: only == .unread) { only = .unread }
        }
    }

    // MARK: The list

    /// The chosen group's, or everyone's.
    private var scoped: [ActivityStore.Item] {
        activity.shown.filter { filter == nil || $0.group == filter }
    }

    private var listed: [ActivityStore.Item] {
        switch only {
        case .all: scoped
        case .replies: scoped.filter { $0.event.kind == .reply }
        case .unread: scoped.filter(activity.isUnread)
        }
    }

    private var fresh: [ActivityStore.Item] { listed.filter(activity.isUnread) }
    private var earlier: [ActivityStore.Item] { listed.filter { !activity.isUnread($0) } }

    private func section(_ items: [ActivityStore.Item], title: String, markAll: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                SectionLabel(title)
                Spacer(minLength: 8)
                if markAll {
                    HeaderPill("Mark all read") {
                        withAnimation(.easeOut(duration: 0.2)) { activity.markAllRead(in: filter) }
                    }
                }
            }
            .frame(minHeight: markAll ? Token.touchTarget : 0)
            .padding(.bottom, 6)

            VStack(spacing: 0) {
                ForEach(items) { item in
                    row(item)
                }
            }
            .overlay(alignment: .top) { Hairline() }
        }
    }

    private func row(_ item: ActivityStore.Item) -> some View {
        let event = item.event
        let unread = activity.isUnread(item)
        let quote = event.kind == .reply || event.kind == .comment ? event.quote : nil
        let meta = meta(for: item)
        let tall = quote != nil || meta != nil
        return Button { open(item) } label: {
            HStack(alignment: tall ? .top : .center, spacing: 12) {
                avatar(item)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        headline(item)
                            .font(Token.sans(15, 340))
                            .foregroundStyle(Token.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(Self.age(event.date))
                            .font(Token.sans(12, 340))
                            .foregroundStyle(Token.textMuted)
                            .lineLimit(1)
                    }
                    if let quote {
                        Text(quote)
                            .font(Token.sans(15, 340))
                            .lineSpacing(3)
                            .foregroundStyle(Token.text)
                            .lineLimit(2)
                    }
                    if let meta {
                        Text(meta)
                            .font(Token.sans(13, 340))
                            .foregroundStyle(Token.textMuted)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Circle()
                    .fill(unread ? Token.accentFill : .clear)
                    .frame(width: 8, height: 8)
                    .padding(.top, tall ? 6 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 16)
            .overlay(alignment: .bottom) { Hairline() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .background {
            RoundedRectangle(cornerRadius: Token.Radius.md)
                .fill(unread ? Token.activeFill : .clear)
                .padding(.horizontal, -12)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(unread ? "Unread" : "")
    }

    @ViewBuilder
    private func avatar(_ item: ActivityStore.Item) -> some View {
        if let member = item.event.member {
            ColourDot(
                index: member.colorIndex,
                initials: ColourDot.initials(member.displayName),
                size: 44,
                photo: clubs.memberships.first { $0.id == item.group }?.photoRef(member.photo)
            )
        } else {
            // A suggestion the group keeps anonymous has nobody to draw.
            Image(systemName: "book.closed")
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(Token.textMuted)
                .frame(width: 44, height: 44)
                .background(Token.fill, in: Circle())
                .accessibilityHidden(true)
        }
    }

    /// "**Maya** replied to your comment", the name in the heavier weight.
    private func headline(_ item: ActivityStore.Item) -> Text {
        let event = item.event
        let name = Text(event.member?.displayName ?? "").font(Token.sans(15, 540))
        let groupName = filter == nil ? clubName(item.group) : nil
        return switch event.kind {
        case .reply: Text("\(name) replied to your comment")
        case .comment: Text("\(name) commented")
        case .joined: Text("\(name) joined \(groupName ?? "the group")")
        case .proposed where event.member == nil: Text("\(Text(event.bookTitle ?? "A book").font(Token.sans(15, 540))) was suggested")
        case .proposed: Text("\(name) suggested \(Text(event.bookTitle ?? "a book").font(Token.sans(15, 540)))")
        case .other: Text(event.sentence(in: groupName))
        }
    }

    /// "Friday Readers · Alice’s Adventures in Wonderland · Ch. 1": the
    /// group is left out once the list is one group's.
    private func meta(for item: ActivityStore.Item) -> String? {
        let event = item.event
        var parts: [String] = []
        if filter == nil, clubs.memberships.count > 1, event.kind != .joined, let name = clubName(item.group) {
            parts.append(name)
        }
        if event.kind == .reply || event.kind == .comment {
            if let title = event.bookTitle, !title.isEmpty { parts.append(title) }
            if let place = event.place { parts.append(place) }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func clubName(_ id: Membership.ID) -> String? {
        clubs.memberships.first { $0.id == id }?.clubName
    }

    // MARK: Empty, and old servers

    private var emptyTitle: String {
        switch only {
        case .all: "Nothing yet"
        case .replies: "No replies yet"
        case .unread: "All caught up"
        }
    }

    private var emptyMessage: String {
        switch only {
        case .all: "Replies to your comments, people joining and books your groups suggest show up here."
        case .replies: "When someone answers one of your comments, it shows up here."
        case .unread: "You’ve read everything new."
        }
    }

    private var unsupportedHere: [Membership] {
        clubs.memberships.filter { activity.unsupported.contains($0.id) && (filter == nil || filter == $0.id) }
    }

    private var unsupportedText: String {
        let names = ListFormatter.localizedString(byJoining: unsupportedHere.map(\.clubName))
        let update = unsupportedHere.count == 1 ? "the host updates the server" : "their hosts update their servers"
        return "Activity isn’t available for \(names) until \(update). You’ll still see comments in the book."
    }

    // MARK: Opening

    private func open(_ item: ActivityStore.Item) {
        activity.markRead(item)
        guard let membership = clubs.memberships.first(where: { $0.id == item.group }) else { return }
        let event = item.event
        if event.kind == .reply || event.kind == .comment, let anchor = event.anchor, let work = copy(of: event) {
            reading = Reading(work: work, visit: ReaderVisit(anchor: anchor, commentID: event.commentId))
            return
        }
        // Joins, suggestions, and a comment in a book this Mac does
        // not have yet: the group, where the book can be got.
        if group == membership.id {
            dismiss()
        } else {
            openGroup = membership
        }
    }

    /// This Mac's copy of the book an event is in: for a series, the
    /// chapter the comment is on.
    private func copy(of event: ActivityEvent) -> Work? {
        guard let ref = event.sourceRef, let title = ProfileTitle.forSourceRef(ref, in: library) else { return nil }
        guard title.isSeries else { return title.works.first }
        if let chapter = event.anchor?.chapter {
            return title.works.first { $0.seriesOrder == chapter }
        }
        return title.next
    }

    private func openRequested() async {
        guard let id = activity.requested else { return }
        if !activity.items.contains(where: { $0.id == id }) { await activity.refresh() }
        guard activity.requested == id else { return }
        activity.requested = nil
        if let item = activity.items.first(where: { $0.id == id }) {
            filter = group == nil ? nil : filter
            open(item)
        }
    }

    // MARK: Time

    /// "45m", "2h", "Yesterday", "Mon", "Last week", "12 Nov".
    static func age(_ date: Date, now: Date = .now) -> String {
        let seconds = max(now.timeIntervalSince(date), 0)
        let calendar = Calendar.current
        if seconds < 60 { return "Now" }
        if seconds < 3600 { return "\(Int(seconds / 60))m" }
        if seconds < 6 * 3600 || calendar.isDateInToday(date) { return "\(Int(seconds / 3600))h" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        if seconds < 6 * 86_400 { return date.formatted(.dateTime.weekday(.abbreviated)) }
        if seconds < 14 * 86_400 { return "Last week" }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }
}

/// "All groups ⌄" with the groups' marks, opening the design's
/// dropdown: which group's activity to show.
private struct GroupFilter: View {
    @Binding var selection: Membership.ID?
    let groups: [Membership]

    @Environment(DropdownCenter.self) private var center: DropdownCenter?
    @State private var id = UUID()

    var body: some View {
        let chosen = groups.first { $0.id == selection }
        Button {
            guard let center else { return }
            if center.request?.id == id {
                center.close()
                return
            }
            let index = chosen.flatMap { picked in groups.firstIndex { $0.id == picked.id } }
            center.open(DropdownCenter.Request(
                id: id,
                labels: ["All groups"] + groups.map(\.clubName),
                selected: index.map { $0 + 1 } ?? 0
            ) { picked in
                selection = picked == 0 ? nil : groups[picked - 1].id
            })
        } label: {
            HStack(spacing: 6) {
                GroupMarks(groups: chosen.map { [$0] } ?? Array(groups.prefix(3)), size: 24, rim: Token.background)
                Text(chosen?.clubName ?? "All groups")
                    .font(Token.sans(13, 480))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
            }
            .padding(.leading, -6)
            .padding(.trailing, -2)
        }
        .buttonStyle(.shelf(.outline, fullWidth: false, height: 34, fontSize: 13, padding: 12))
        .anchorPreference(key: DropdownAnchors.self, value: .bounds) { [id: $0] }
        .accessibilityLabel("Show activity from")
        .accessibilityValue(chosen?.clubName ?? "All groups")
        .accessibilityHint("Opens a list of groups")
    }
}
