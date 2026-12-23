import SwiftUI

/// Settings › Groups: reading with others or alone, your groups, and how
/// group comments behave while you read.
///
/// Off, the Groups tab leaves the bar and nothing you joined is left:
/// turning it back on finds every group where it was.
struct GroupsSettings: View {
    @Environment(ClubStore.self) private var clubs

    @AppStorage("social") private var social = true
    @AppStorage("reader.showComments") private var showComments = true
    @AppStorage("library.groupBadges") private var groupBadges = true
    @AppStorage("groups.autoJoin") private var autoJoin = false
    @AppStorage("groups.pickName") private var pickName = true

    @State private var autoJoinProblem: String?

    var body: some View {
        ShelfPage(title: "Groups", spacing: 28) {
            masterSwitch

            if social {
                if !clubs.memberships.isEmpty {
                    PageSection(title: "Your groups") {
                        ForEach(clubs.memberships) { membership in
                            NavigationLink(value: SettingsRoute.group(membership.id)) {
                                groupRow(membership)
                            }
                            .buttonStyle(.row)
                        }
                    }
                }
                // No "Hide comments ahead of me", which the design draws:
                // a comment is only ever shown on its own page, so there
                // is nothing ahead of you to hide, and Activity leaves
                // out what is further on than you have read.
                PageSection(title: "While reading") {
                    ToggleRow(title: "Show group comments", detail: "Right in the text while you read", isOn: $showComments)
                }
                PageSection(title: "All groups") {
                    ToggleRow(title: "Group badges on covers", detail: "Show which groups are reading a book", isOn: $groupBadges)
                    ToggleRow(title: "Read along automatically", detail: "Join new group books without asking", isOn: $autoJoin)
                    ToggleRow(title: "Pick a name when I join", detail: "Choose a name just for that group", isOn: $pickName)
                }
            } else {
                VStack(alignment: .leading, spacing: 28) {
                    Text("Read books with friends. Leave comments in the text and suggest what to read next.")
                    Text("This adds a Groups tab. Your library stays the same.")
                }
                .textStyle(.callout)
                .foregroundStyle(Token.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: autoJoin) { _, on in
            Task { await applyAutoJoin(on) }
        }
        .messageDialog("Not changed everywhere", message: $autoJoinProblem)
    }

    /// Everything else on the page follows from this one, so it is a card
    /// with a bigger switch rather than one more row.
    private var masterSwitch: some View {
        Toggle(isOn: $social.animation(.snappy)) {
            HStack(spacing: 14) {
                Glyph(name: "icon-groups", size: 22)
                    .foregroundStyle(social ? Token.onAccent : Token.text)
                    .frame(width: 44, height: 44)
                    .background(social ? Token.accentFill : Token.background, in: Circle())
                    .overlay { if !social { Circle().strokeBorder(Token.border, lineWidth: 1) } }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Read with groups")
                        .font(Token.sans(18, 540))
                        .foregroundStyle(Token.text)
                    Text(social ? "On · Groups tab is in your bar" : "Off · you’re reading solo")
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .toggleStyle(ShelfSwitchStyle(large: true))
        .padding(16)
        .background(social ? Token.accentFill.opacity(0.08) : Token.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
        // The style only takes taps inside the padding.
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.snappy) { social.toggle() } }
    }

    private func groupRow(_ membership: Membership) -> some View {
        HStack(spacing: 14) {
            ColourDot(membership.face, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(membership.clubName)
                    .textStyle(.headline)
                    .foregroundStyle(Token.text)
                    .lineLimit(1)
                Text(summary(membership))
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Token.textMuted)
        }
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) { Hairline() }
    }

    /// "5 members · reading 3 books", or "you host" in place of the books
    /// for a group you started. Counts the group has not sent yet are
    /// left out rather than shown as nought.
    private func summary(_ membership: Membership) -> String {
        if membership.needsRejoining { return "Join again to read along" }
        var parts: [String] = []
        if let members = clubs.memberCounts[membership.id] {
            parts.append(members == 1 ? "1 member" : "\(members) members")
        }
        if membership.isOwner {
            parts.append("you host")
        } else if let books = clubs.books[membership.id]?.filter({ $0.status == "open" }).count {
            parts.append(books == 1 ? "reading 1 book" : "reading \(books) books")
        }
        return parts.isEmpty ? membership.displayName : parts.joined(separator: " · ")
    }

    /// The same choice in every group: each server keeps its own.
    private func applyAutoJoin(_ on: Bool) async {
        var stuck: [String] = []
        for membership in clubs.memberships where !membership.token.isEmpty {
            do {
                let state = try await ClubClient(host: membership.host)
                    .updateMe(clubID: membership.clubID, token: membership.token, autoJoin: on)
                clubs.apply(state, to: membership.id)
            } catch {
                stuck.append(membership.clubName)
            }
        }
        if !stuck.isEmpty {
            autoJoinProblem = "Couldn’t reach \(ListFormatter.localizedString(byJoining: stuck)), so this didn’t change there. Try again later."
        }
    }
}
