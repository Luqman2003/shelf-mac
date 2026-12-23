import SwiftUI

/// The Groups tab: the groups this Mac belongs to, or, before the
/// first, what a group is and the two ways into one.
///
/// A group lives on one member's own server. There is no service in
/// the middle, so joining one means pointing at that person's machine
/// and trusting them with what that implies, which the join screen
/// says out loud rather than burying.
struct ClubsView: View {
    @Environment(ClubStore.self) private var clubs
    @Environment(ActivityStore.self) private var activity
    @Environment(LibraryStore.self) private var library

    @State private var joining = false
    @State private var showingActivity = false
    @State private var starting = false
    /// A group just joined or started, opened once its flow is gone.
    @State private var justJoined: Membership.ID?
    /// The open group, if any. Its members and settings screens push
    /// on top; emptying this pops them all, which is how leaving or
    /// disbanding from settings lands back on the list.
    @State private var path: [GroupRoute] = []

    /// The menu of one of the tiles.
    @State private var menu: OpenMenu<Membership>?
    @State private var leaving: Membership?
    @State private var error: String?

    struct GroupRoute: Hashable {
        let id: Membership.ID
        /// Straight to Group settings, from its tile's menu.
        var settings = false
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if clubs.memberships.isEmpty {
                    empty
                } else {
                    list
                }
            }
            .navigationDestination(for: GroupRoute.self) { route in
                if let membership = clubs.memberships.first(where: { $0.id == route.id }) {
                    if route.settings {
                        GroupSettingsPage(membership: membership)
                    } else {
                        GroupView(membership: membership)
                    }
                }
            }
            .navigationDestination(isPresented: $showingActivity) { ActivityView() }
            // Coming back to the list is when badges should be right.
            .task { await refresh() }
            .menuCommand(.refresh) { Task { await refresh() } }
            // A notification was clicked: Activity takes it from here.
            .onChange(of: activity.requested, initial: true) { _, id in
                if id != nil, !clubs.memberships.isEmpty { showingActivity = true }
            }
            .onChange(of: clubs.memberships.map(\.id)) { _, ids in
                path.removeAll { !ids.contains($0.id) }
            }
        }
        // The join and start steps are whole screens with no sidebar,
        // as the design draws them.
        .cover(isPresented: $joining, onDismiss: openJoined) { JoinGroupFlow { justJoined = $0 }.menuLayer() }
        .cover(isPresented: $starting, onDismiss: openJoined) { StartGroupFlow { justJoined = $0 }.menuLayer() }
        .anchoredMenu($menu, width: 262) { membership in
            GroupTileMenu(
                membership: membership,
                settings: { path = [GroupRoute(id: membership.id, settings: true)] },
                leave: { leaving = membership }
            )
        }
        .leaveDialog($leaving) { error = $0 }
    }

    private func refresh() async {
        await clubs.refreshAll()
        await activity.refresh()
    }

    private func openJoined() {
        if let justJoined { path = [GroupRoute(id: justJoined)] }
        justJoined = nil
    }

    // MARK: No groups yet

    private var empty: some View {
        ShelfPage(title: "Groups", root: true, spacing: 24, width: Token.Width.page) {
            VStack(spacing: 16) {
                VStack(spacing: 8) {
                    Glyph(name: "icon-groups", size: 32)
                        .foregroundStyle(Token.accent)
                        .frame(width: 72, height: 72)
                        .background(Token.accentWash, in: Circle())
                        .accessibilityHidden(true)
                    Text("No groups yet")
                        .font(Token.sans(30, 540))
                        .tracking(-0.9)
                        .foregroundStyle(Token.text)
                        .accessibilityAddTraits(.isHeader)
                }

                Text("Read the same book with friends, at your own pace, and leave comments for each other.")
                    .font(Token.sans(15, 340))
                    .tracking(-0.14)
                    .lineSpacing(2.5)
                    .foregroundStyle(Token.textMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 12) {
                    Button("Join with a code") { joining = true }
                        .buttonStyle(.shelf(.primary))
                    Button("Start a group") { starting = true }
                        .buttonStyle(.shelf(.secondary))
                }
                .padding(.top, 16)
                .padding(.horizontal, 16)
            }
            .frame(maxWidth: Token.Width.flow)
            .frame(maxWidth: .infinity)
            // Far enough down to read as centred, the 24 above included.
            .padding(.top, 72)
        }
    }

    // MARK: Your groups

    private var list: some View {
        ShelfPage(title: "Groups", root: true, spacing: 24, width: Token.Width.page) {
            HStack(spacing: 8) {
                Button { showingActivity = true } label: {
                    BellGlyph(unread: activity.unreadCount > 0)
                }
                .buttonStyle(.drawn(in: Circle()))
                .help("Activity")
                HeaderPill("Join") { joining = true }
                HeaderPill("Start", prominent: true) { starting = true }
            }
            // Whole words on the buttons: the title has room to spare.
            .fixedSize(horizontal: true, vertical: false)
        } content: {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel("Your groups")
                Spacer()
                Text(clubs.memberships.count == 1 ? "1 group" : "\(clubs.memberships.count) groups")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
            }

            if let error {
                Notice(text: error)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 220), spacing: 20, alignment: .top)],
                alignment: .leading, spacing: 20
            ) {
                ForEach(clubs.memberships) { tileButton($0) }
            }
        }
    }

    private func tileButton(_ membership: Membership) -> some View {
        Button { path = [GroupRoute(id: membership.id)] } label: { tile(membership) }
            .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: 14)))
            .revealOnHover {
                MenuAnchorButton(title: "Options for \(membership.clubName)") {
                    menu = OpenMenu(membership, under: $0)
                } label: { MoreOnCover() }
                    .padding(Token.Space.xs)
            }
            .onRightClick { menu = OpenMenu(membership, at: $0) }
            .help(membership.clubName)
            .accessibilityAction(named: "Options") { menu = OpenMenu(membership, at: .zero) }
    }

    private func tile(_ membership: Membership) -> some View {
        let people = clubs.members[membership.id] ?? []
        let unread = (clubs.books[membership.id] ?? []).filter { $0.status == "open" }.reduce(0) { $0 + ($1.unread ?? 0) }
        return VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { GroupTileArt(membership: membership) }
                .overlay {
                    LinearGradient(
                        stops: [.init(color: .clear, location: 0.45), .init(color: .black.opacity(0.62), location: 1)],
                        startPoint: .top, endPoint: .bottom
                    )
                }
                .overlay(alignment: .bottomLeading) { reading(in: membership) }
                .overlay(alignment: .topLeading) {
                    if unread > 0 { newComments(unread) }
                }
                .clipShape(.rect(cornerRadius: 14))
                .coverLift(radius: 14)

            VStack(alignment: .leading, spacing: 4) {
                Text(membership.clubName)
                    .textStyle(.headline)
                    .foregroundStyle(Token.text)
                    .lineLimit(1)
                if membership.needsRejoining {
                    Text("Join again to use this group on this Mac")
                        .textStyle(.subhead)
                        .foregroundStyle(Token.danger)
                        .multilineTextAlignment(.leading)
                } else if !people.isEmpty {
                    HStack(spacing: 6) {
                        MemberDots(faces: people.map { clubs.face($0, in: membership, initials: false) }, limit: 3)
                        Text(people.count == 1 ? "1 member" : "\(people.count) members")
                            .textStyle(.subhead)
                            .foregroundStyle(Token.textMuted)
                            .lineLimit(1)
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func newComments(_ count: Int) -> some View {
        HStack(spacing: 4) {
            Glyph(name: "icon-comment", size: 13)
            Text(count == 1 ? "1 new comment" : "\(count) new comments")
                .font(Token.sans(12, 480))
                .lineLimit(1)
        }
        // The same in every theme: it sits on the photo.
        .foregroundStyle(.black)
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(.white, in: Capsule())
        .padding(8)
    }

    /// The book the group is on: yours if you are reading one with it.
    private func reading(in membership: Membership) -> some View {
        let open = (clubs.books[membership.id] ?? []).filter { $0.status == "open" }
        let book = open.first(where: \.youRead) ?? open.first
        return Group {
            if let book {
                let title = ProfileTitle.forSourceRef(book.sourceRef, in: library)
                HStack(alignment: .bottom, spacing: 8) {
                    CoverTile(
                        title: book.title,
                        kindLabel: "Book",
                        artworkURL: title?.artwork.displayCoverURL ?? book.coverURL.flatMap(URL.init(string:)),
                        seed: coverSeed(book.title)
                    )
                    .frame(width: 38, height: 57)
                    .clipShape(.rect(cornerRadius: 4))
                    .shadow(color: .black.opacity(0.3), radius: 5, y: 3)
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Reading")
                            .font(Token.sans(11, 400))
                            .foregroundStyle(.white.opacity(0.85))
                        Text(book.title)
                            .font(Token.sans(12, 540))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                .padding(10)
            }
        }
    }
}

/// A group's photo filling its tile, or its colour and initials.
private struct GroupTileArt: View {
    let membership: Membership

    var body: some View {
        FacePhoto(ref: membership.face.photo) {
            Identity.color(membership.face.index)
                .overlay {
                    Text(ColourDot.initials(membership.clubName))
                        .font(Token.sans(44, 540))
                        .tracking(-1)
                        .foregroundStyle(.white.opacity(0.92))
                        // Clear of the book along the foot of the tile.
                        .padding(.bottom, 36)
                }
        }
    }
}

/// Group settings opened from the list, where the group has not been
/// fetched yet.
private struct GroupSettingsPage: View {
    let membership: Membership
    @Environment(ClubStore.self) private var clubs
    @State private var state: GroupState?

    var body: some View {
        GroupSettingsView(membership: membership, state: $state)
            .task { state = try? await clubs.refresh(membership) }
    }
}
