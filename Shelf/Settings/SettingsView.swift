import SwiftUI

/// The Settings tab, as the design's Final page draws it: one ruled list,
/// each row opening a page of its own.
///
/// The way through is kept by `RootView`, not in here. Picking a theme or
/// an accent rebuilds every view, so that no colour resolved against the
/// old palette survives; a path kept in here would be rebuilt with them
/// and drop you back on this list mid-choice.
struct SettingsView: View {
    @Binding var path: [SettingsRoute]

    var body: some View {
        NavigationStack(path: $path) {
            ShelfPage(title: "Settings", root: true, spacing: 24) {
                VStack(spacing: 0) {
                    ForEach(SettingsRoute.home, id: \.self) { route in
                        NavigationLink(value: route) {
                            RowLabel(title: route.title, icon: route.icon)
                        }
                        .buttonStyle(.row)
                    }
                }
                .overlay(alignment: .top) { Hairline() }

                Text("Shelf \(AppInfo.version)")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .frame(maxWidth: .infinity)
            }
            .navigationDestination(for: SettingsRoute.self) { $0.destination }
        }
    }
}

/// The pages under Settings.
enum SettingsRoute: Hashable {
    case appearance, profile, groups, notifications, reader, collections, sources, help, about
    #if !APP_STORE
    case extensions
    #endif
    /// One of your groups, from Settings › Groups.
    case group(Membership.ID)

    static let home: [SettingsRoute] = {
        var routes: [SettingsRoute] = [.appearance, .profile, .groups, .notifications, .reader, .collections, .sources]
        #if !APP_STORE
        routes.append(.extensions)
        #endif
        return routes + [.help, .about]
    }()

    var title: String {
        switch self {
        case .appearance: "Appearance"
        case .profile: "Profile"
        case .groups: "Groups"
        case .notifications: "Notifications"
        case .reader: "Reader"
        case .collections: "Collections"
        case .sources: "Servers"
        #if !APP_STORE
        case .extensions: "Extensions"
        #endif
        case .help: "Help & Feedback"
        case .about: "About"
        case .group: "Group"
        }
    }

    var icon: String {
        switch self {
        // The design handoff's line icons (design/handoff/icons/settings).
        case .appearance: "icon-appearance"
        case .profile: "icon-profile"
        case .groups, .group: "icon-groups"
        case .notifications: "icon-notifications"
        case .reader: "icon-reader"
        case .collections: "icon-collections"
        case .sources: "icon-server"
        #if !APP_STORE
        case .extensions: "icon-extensions"
        #endif
        case .help: "icon-help"
        case .about: "icon-about"
        }
    }

    @MainActor @ViewBuilder
    var destination: some View {
        switch self {
        case .appearance: AppearanceSettings()
        case .profile: ProfileSettings()
        case .groups: GroupsSettings()
        case .notifications: NotificationSettings()
        case .reader: ReaderSettingsView()
        case .collections: CollectionSettings()
        case .sources: SourcesView(embedded: true)
        #if !APP_STORE
        case .extensions: ExtensionsSettings()
        #endif
        case .help: HelpView()
        case .about: AboutView()
        case let .group(id): GroupSettingsRoute(id: id)
        }
    }
}

/// A group's own settings, found by its membership: gone (you left it)
/// means there is nothing to show, and the page says so.
private struct GroupSettingsRoute: View {
    let id: Membership.ID
    @Environment(ClubStore.self) private var clubs
    /// The group as its server last described it, fetched on the way in.
    @State private var state: GroupState?

    var body: some View {
        if let membership = clubs.memberships.first(where: { $0.id == id }) {
            GroupSettingsView(membership: membership, state: $state)
                .task { state = try? await clubs.refresh(membership) }
        } else {
            ShelfPage(title: "Group") {
                EmptyHint(title: "Not in this group", message: "You left it, or it was removed from this Mac.")
            }
        }
    }
}

#if !APP_STORE
/// Extensions belong to a manga server. With one, its list; with
/// several, a choice of server; with none, what they are and where they
/// come from.
private struct ExtensionsSettings: View {
    @Environment(LibraryStore.self) private var store
    @State private var servers: [CatalogSource]?

    var body: some View {
        Group {
            if let servers, servers.count == 1 {
                ExtensionsView(source: servers[0])
            } else {
                ShelfPage(title: "Extensions") {
                    if let servers {
                        if servers.isEmpty {
                            EmptyHint(
                                title: "No manga server yet",
                                message: "Extensions need a Shelf server that’s set up for manga. None of your servers is."
                            )
                        } else {
                            PageSection(title: "Servers") {
                                ForEach(servers) { source in
                                    LinkRow(title: source.name, icon: "cylinder") { ExtensionsView(source: source) }
                                }
                            }
                        }
                    } else {
                        LoadingLine(text: "Looking for manga servers…")
                    }
                }
            }
        }
        .task(id: store.sources.map(\.id)) {
            var found: [CatalogSource] = []
            for source in store.sources {
                if await DiscoverClient(source: source, shim: .manga).isAvailable() { found.append(source) }
            }
            servers = found
        }
    }
}
#endif
