import SwiftUI
import UserNotifications

@main
struct ShelfApp: App {
    @UIApplicationDelegateAdaptor(MenuDelegate.self) private var menus
    @State private var libraryStore: LibraryStore
    @State private var clubs: ClubStore
    @State private var follows: Follows
    @State private var backup: ProfileBackup
    @State private var activity: ActivityStore
    @State private var places: PlaceSync
    /// Nothing on this Mac yet, as the app opened. Asked once: what iCloud
    /// brings back while Welcome is open must not end it.
    private let isNewHere: Bool

    init() {
        let libraryStore   = LibraryStore()
        Gutenberg.addForNewReader(to: libraryStore)
        let servers        = libraryStore.sources
        Task.detached(priority: .utility) { DiscoverCache.tidy(keeping: servers) }
        let clubs          = ClubStore()
        let backup         = ProfileBackup(store: libraryStore, clubs: clubs, library: CloudProfile.library)
        let activity       = ActivityStore(clubs: clubs)
        let follows        = Follows(store: libraryStore)
        let places         = PlaceSync(store: libraryStore)

        self._libraryStore = State(initialValue: libraryStore)
        self._clubs        = State(initialValue: clubs)
        self._backup       = State(initialValue: backup)
        self._activity     = State(initialValue: activity)
        self._follows      = State(initialValue: follows)
        self._places       = State(initialValue: places)

        // clubs closures
        clubs.yourRating = { ref in
            guard Profile.sharesRatings else { return nil }
            return libraryStore.rating(forSourceRef: ref)
        }
        clubs.yourProgress = {
            ref in ProfileTitle.forSourceRef(ref, in: libraryStore)?.progress
        }
        clubs.yourChapter = {
            ref in ProfileTitle.forSourceRef(ref, in: libraryStore)?.chapterPlace
        }
        clubs.membershipsChanged = {
            MainActor.assumeIsolated { backup.schedule() }
        }
        clubs.mutesChanged = {
            MainActor.assumeIsolated { backup.schedule() }
        }

        // libraryStore closures
        libraryStore.ratingsChanged = {
            MainActor.assumeIsolated {
                clubs.syncRatings()
                backup.schedule()
            }
        }
        ProfilePhoto.shared.changed = {
            MainActor.assumeIsolated { backup.schedule() }
        }
        libraryStore.sourcesChanged = {
            MainActor.assumeIsolated { backup.schedule() }
        }
        libraryStore.booksChanged = {
            MainActor.assumeIsolated { backup.scheduleLibrary() }
        }
        backup.placesTaken = { places.took($0) }
        libraryStore.placeChanged = { ids in
            MainActor.assumeIsolated { places.moved(ids) }
        }
        libraryStore.backlogChanged = {
            MainActor.assumeIsolated {
                backup.schedule()
            }
        }

        // Quitting closes no reader and changes no scene phase first.
        NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification, object: nil, queue: nil
        ) { _ in
            MainActor.assumeIsolated {
                libraryStore.flushPosition()
                libraryStore.finishWriting()
                LastRequests.wait(for: places.sendQuitting(to: libraryStore.sources))
            }
        }

        // activityStore initialization
        ActivityStore.current = activity
        activity.keepLooking()
        backup.keepLooking()

        // Before launch finishes, so the tap that opened the app is heard.
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        // Settles a theme saved before the redesign onto the nearest
        // one before anything draws.
        _ = Theme.current
        #if DEBUG
        LaunchOptions.openTab.map { UserDefaults.standard.set($0.rawValue, forKey: RootTab.key) }
        LaunchOptions.addSampleBooks(to: libraryStore)
        #endif
        isNewHere = Gutenberg.isUntouched(sources: libraryStore.sources, works: libraryStore.works)
        AppUpdater.shared.start()
        // Fonts added in Settings › Reader, so their tiles draw in them.
        CustomFonts.registerAll()
        Self.styleNavigationBars()
    }

    /// SwiftUI has no say over the navigation bar's type, so it is set
    /// once here, as the design sets a screen's header: the large title
    /// in Manrope 540 at 32, drawn tight, and the accent for buttons. At
    /// the top of a screen the bar is clear, so the canvas runs up under
    /// the clock; once something scrolls beneath it, it takes the
    /// canvas's colour and a hairline. The colours are dynamic, so a
    /// theme change needs no second pass.
    private static func styleNavigationBars() {
        let ink = UIColor(Token.text)
        let large: [NSAttributedString.Key: Any] = [.font: Token.uiFont(32, weight: 540), .foregroundColor: ink, .kern: -0.9]
        let inline: [NSAttributedString.Key: Any] = [.font: Token.uiFont(17, weight: 540), .foregroundColor: ink, .kern: -0.14]
        let button: [NSAttributedString.Key: Any] = [.font: Token.uiFont(16, weight: 480)]

        func styled(_ appearance: UINavigationBarAppearance) -> UINavigationBarAppearance {
            appearance.largeTitleTextAttributes = large
            appearance.titleTextAttributes = inline
            let plain = UIBarButtonItemAppearance(style: .plain)
            plain.normal.titleTextAttributes = button
            appearance.buttonAppearance = plain
            // The design's back button is a round one with no word in it.
            let back = UIBarButtonItemAppearance(style: .plain)
            back.normal.titleTextAttributes = [.foregroundColor: UIColor.clear, .font: Token.uiFont(1)]
            back.highlighted.titleTextAttributes = [.foregroundColor: UIColor.clear, .font: Token.uiFont(1)]
            appearance.backButtonAppearance = back
            let done = UIBarButtonItemAppearance(style: .done)
            done.normal.titleTextAttributes = [.font: Token.uiFont(16, weight: 540)]
            appearance.doneButtonAppearance = done
            return appearance
        }

        let scrolled = UINavigationBarAppearance()
        scrolled.configureWithOpaqueBackground()
        scrolled.backgroundColor = UIColor(Token.background)
        scrolled.shadowColor = UIColor(Token.border)
        let atTop = UINavigationBarAppearance()
        atTop.configureWithTransparentBackground()

        let bar = UINavigationBar.appearance()
        bar.standardAppearance = styled(scrolled)
        bar.compactAppearance = styled(scrolled)
        bar.scrollEdgeAppearance = styled(atTop)
        bar.compactScrollEdgeAppearance = styled(atTop)

        // Segmented controls that SwiftUI hands to UIKit: Manrope too.
        UISegmentedControl.appearance().setTitleTextAttributes([.font: Token.uiFont(14)], for: .normal)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: Token.uiFont(14, weight: 540)], for: .selected)
    }

    var body: some Scene {
        WindowGroup {
            RootView(isNewHere: isNewHere)
                .environment(libraryStore)
                .environment(clubs)
                .environment(follows)
                .environment(backup)
                .environment(activity)
                .environment(places)
                .mainWindow()
        }
        .windowResizability(.contentMinSize)
        .commands { ShelfCommands() }
    }
}

/// Sees to what SwiftUI's own commands cannot: a File menu without New
/// Window (several scenes are allowed only so that closing the window does
/// not quit) and what is for documents, and no Find of the system's, which
/// would answer ⌘F before ours.
private final class MenuDelegate: UIResponder, UIApplicationDelegate {
    /// One window has no use for window tabs, whose items AppKit adds to
    /// the View menu. Catalyst has no switch of its own for them.
    func application(_ application: UIApplication, willFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        (NSClassFromString("NSWindow") as? NSObject.Type)?.setValue(false, forKey: "allowsAutomaticWindowTabbing")
        return true
    }

    override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with: builder)
        builder.remove(menu: .find)
        FileMenu.fill(builder)
    }
}

/// The tabs, picked in the sidebar. Reader is not a tab: it is opened from a
/// book, which is where reading starts.
struct RootView: View {
    let isNewHere: Bool

    @Environment(LibraryStore.self) private var libraryStore
    @Environment(Follows.self) private var follows
    @Environment(ProfileBackup.self) private var backup
    @Environment(ClubStore.self) private var clubs
    @Environment(ActivityStore.self) private var activity
    @Environment(PlaceSync.self) private var places
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    /// Kept, so the window reopens on the tab it was closed on.
    @AppStorage(RootTab.key) private var selection = RootTab.library
    /// Settings' way through, kept here: a new theme or accent rebuilds
    /// everything below, and the page you chose it on should still be
    /// open afterwards.
    @State private var settingsPath: [SettingsRoute] = []
    /// When Settings was last left, for another tab or the Home Screen.
    /// Back within two minutes, it is where you left it; later, it opens
    /// on its own first page again.
    @State private var settingsLeftAt: Date?
    /// Mirror `Theme.current` and `Accent.current`. Watching the
    /// defaults keys is what makes a change redraw the app: every colour
    /// is resolved anew.
    @AppStorage("theme") private var theme = Theme.auto.rawValue
    @AppStorage("accent") private var accent = Accent.defaultID
    /// The theme the views below were built in, held while a reader is
    /// open. A page picked in the reader can change the app's theme, and
    /// the rebuild that follows a new theme would throw the reader away
    /// with everything else: it waits until the reader has closed.
    @State private var heldTheme: String?
    @AppStorage("social") private var social = true
    @AppStorage("onboarded") private var onboarded = false
    /// First launch over a Mac that has met the app, to look at it:
    /// `-showOnboarding YES` in the launch arguments, in debug builds.
    /// Like the real one, it keeps the choice of how you read when you
    /// continue, and your name and colour only when you start reading.
    @State private var onboardingAsked = Self.onboardingArgument

    private static var onboardingArgument: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "showOnboarding")
        #else
        false
        #endif
    }
    /// When the servers and groups were last asked for news because the
    /// app came to the front. A Mac window does that all day long.
    @State private var askedAt = Date()
    /// What the banners have to say, the newest last. A problem nobody
    /// has closed yet does not hold up what comes after it.
    @State private var banners: [BannerMessage] = []
    @State private var pairingRequest: PairingRequest?
    /// Who was last announced as asking to join each server, so the
    /// banner says so once and not on every return to the app.
    @State private var announcedAsking: [UUID: Set<String>] = [:]

    /// The identity of what is in the tabs. A new theme or accent makes a
    /// new one: every view is rebuilt, so no color resolved against the old
    /// palette survives.
    private var look: String { "\(heldTheme ?? theme)-\(accent)" }

    /// The system's own tab bar stays hidden: `Sidebar` picks the tab. What
    /// is left of the `TabView` keeps each tab as it was while another one
    /// is open.
    private var tabs: some View {
        TabView(selection: $selection) {
            tab(.library) { LibraryView() }
            tab(.discover) { DiscoverView() }
            if social { tab(.groups) { ClubsView() } }
            tab(.settings) { SettingsView(path: $settingsPath) }
            tab(.profile) { ProfileView() }
        }
    }

    private func tab(_ tab: RootTab, @ViewBuilder content: () -> some View) -> some TabContent<RootTab> {
        Tab(tab.title, systemImage: tab.systemImage, value: tab) {
            content()
                .id(look)
                .toolbarVisibility(.hidden, for: .tabBar)
        }
    }

    /// Once, on a Mac with nothing on it yet. Someone who already has books
    /// or a source has met the app before.
    private var showsOnboarding: Bool {
        onboardingAsked || (!onboarded && isNewHere)
    }

    private var onboarding: some View {
        OnboardingView {
            onboarded = true
            onboardingAsked = false
            // The name and colour just chosen, which nothing else
            // would send until the profile next changes.
            backup.schedule()
        }
        .menuLayer()
    }

    var body: some View {
        // Onboarding stands in for the tabs. As a cover over them it would
        // slide in after Library had already shown.
        ZStack {
            if showsOnboarding {
                onboarding.transition(.opacity)
            } else {
                SidebarLayout(selection: $selection, showsGroups: social, look: look) { tabs }
            }
        }
            .animation(.easeOut(duration: 0.25), value: showsOnboarding)
            .onChange(of: social, initial: true) { _, isOn in
                if !isOn, selection == .groups { selection = .library }
            }
            .addsBooks(selection: $selection)
            .menuCommand(.checkForUpdates) { AppUpdater.shared.check() }
            .onChange(of: AppUpdater.shared.stage) { _, stage in sayAboutUpdate(stage) }
            .rootMenuCommands(selection: $selection, settingsPath: $settingsPath, showsGroups: social)
            .screenBackground()
            .tint(colorScheme == .dark ? .white : .black)
            .font(Token.ui(16))
            .foregroundStyle(Token.text)
            .hearsEscape()
            .onChange(of: ReaderPresence.shared.isOpen) { _, open in heldTheme = open ? theme : nil }
            .preferredColorScheme(Theme(rawValue: theme)?.scheme)
            .titleBar(ReaderPresence.shared.isOpen ? ReaderPresence.shared.pageScheme : Theme(rawValue: theme)?.scheme)
            .onReceive(NotificationCenter.default.publisher(for: .showDiscover)) { _ in selection = .discover }
            // "Servers" from a group that cannot find a book: Discover is
            // where they live, and it opens them on the same notice.
            .onReceive(NotificationCenter.default.publisher(for: .showSources)) { _ in
                DiscoverView.opensSources = true
                selection = .discover
            }
            .onReceive(NotificationCenter.default.publisher(for: .secretNotSaved)) { _ in
                announce(BannerMessage(
                    ok: false,
                    title: "Couldn’t save your sign-in",
                    message: "The Keychain on this Mac refused it. When you next open Shelf, you’ll need to sign in or join again."
                ))
            }
            .onChange(of: libraryStore.saveFailed, initial: true) { _, failed in
                guard failed else { return }
                announce(BannerMessage(
                    ok: false,
                    title: "Couldn’t save your library",
                    message: "This Mac may be out of space. Make room before you quit Shelf, or your latest changes will be lost."
                ))
            }
            // The server's setup page has a link holding one of these, which
            // connects this Mac without typing an address and a password.
            // A file is a book, which `addsBooks` opens.
            .onOpenURL { url in if !url.isFileURL { readPairing(url) } }
            // Books downloaded before the server stamped them, or added
            // through a path that skipped the read, get their edition filled
            // in here rather than staying unlabelled until something opens
            // them.
            .task { await libraryStore.backfillSourceRefs() }
            .task { await libraryStore.identifyFiles() }
            // Chapters the server wrote while nobody was watching — the rest
            // of a long follow, or the nightly sync — onto the shelf.
            .task { await follows.refreshShelf() }
            .task { await checkAccess() }
            // For the unread badge on the Groups tab, and the bells.
            .task {
                guard social else { return }
                // First, or a group would be sent your stars from before
                // you changed them on another device.
                await backup.lookAgain()
                await clubs.refreshAll()
                await activity.askIfNeeded()
                await activity.refresh()
            }
            // A notification was clicked: Groups opens Activity, and it opens
            // what the notification was about. Checked at once as well, for
            // the click that opened this window.
            .onChange(of: activity.requested, initial: true) { _, id in
                if id != nil, social { selection = .groups }
            }
            // Looked for again whenever the sources change: a fresh install
            // has none until you sign in, and that is when a backup can
            // come back.
            .task(id: libraryStore.sources.map(\.id)) { await backup.start() }
            .onChange(of: selection) { old, new in
                if old == .settings { settingsLeftAt = Date() }
                if new == .settings { returnToSettings() }
            }
            .onFrontChange { isFront in
                if isFront { askForNews() }
                Task { await places.send() }
            }
            // A Mac window can be active from the start, with no change to say so.
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .background, selection == .settings { settingsLeftAt = Date() }
                if phase == .active, selection == .settings { returnToSettings() }
                if phase == .active {
                    // Dynamic follows the accent; a custom accent set on
                    // another screen lands here too.
                    AppIconChoice.apply()
                    askForNews()
                    Task { await places.send() }
                }
                // The window was closed, which closes no reader first.
                if phase == .background {
                    libraryStore.flushPosition()
                    libraryStore.finishWriting()
                    Task { await places.send() }
                    Task { await backup.sendLibrary() }
                }
            }
            // A banner, not an alert. A link can arrive while the reader is
            // open, and an alert presented under a fullScreenCover is
            // invisible but still swallows every click — the app looks frozen.
            // At the bottom, where no page has its title or its buttons.
            .overlay(alignment: .bottom) {
                VStack(spacing: Token.Space.xs) {
                    ForEach(banners.suffix(3)) { banner in
                        Banner(banner) { dismiss(banner) }
                    }
                }
                .padding(.bottom, Token.Space.md)
            }
            .dialogOverlay(item: Binding(
                get: { libraryStore.unreadableFile.map(UnreadableLibrary.init) },
                set: { if $0 == nil { libraryStore.dismissUnreadableFile() } }
            )) { library in
                DialogText(title: "Shelf couldn’t open your library", message: UnreadableLibrary.message)
                DialogButtons(cancel: "OK", confirm: "Show in Finder") {
                    UIApplication.shared.open(library.file.deletingLastPathComponent())
                }
            }
            .dialogOverlay(item: $pairingRequest) { request in
                DialogText(title: request.title, message: request.message)
                DialogButtons(confirm: request.confirm) { Task { await pair(request) } }
            }
    }

    /// Add the catalog a `shelf://add-source?url=…&u=…&p=…` link names.
    ///
    /// The feed is fetched before anything is saved, for the same reason
    /// the Add a source sheet does it: a source that cannot be reached
    /// is worse than no source, because it looks like the app is broken
    /// rather than the address being wrong.
    /// Both sides of asking for a login, on launch and on return: a
    /// server this Mac asked to join may have said yes, and a server
    /// this Mac runs may have someone asking.
    private func checkAccess() async {
        for source in await AccessClient.checkWaiting(in: libraryStore) {
            announce(BannerMessage(
                ok: true,
                title: "You're in",
                message: "\(source.name) let you in as \(source.username ?? "you")."
            ))
        }
        for source in libraryStore.sources {
            let client = AccountsClient(source: source)
            guard let me = await client.me(), me.isAdmin, (me.waiting ?? 0) > 0,
                  let asking = try? await client.waiting()
            else { continue }
            let names = Set(asking.map(\.name))
            let fresh = names.subtracting(announcedAsking[source.id] ?? [])
            announcedAsking[source.id] = names
            guard !fresh.isEmpty else { continue }
            let who = fresh.count == 1 ? fresh.first! : "\(fresh.count) people"
            announce(BannerMessage(
                ok: true,
                title: "\(who) asked to join \(source.name)",
                message: "Let them in from the card at the top of Discover, or from Servers › Edit › People.",
                open: { selection = .discover }
            ))
        }
    }

    /// What another device, a server or a group has new, on coming back.
    private func askForNews() {
        Task { await backup.lookAgain() }
        guard Date().timeIntervalSince(askedAt) > 60 else { return }
        askedAt = Date()
        Task { await follows.refreshShelf() }
        Task { await checkAccess() }
        guard social else { return }
        Task {
            await backup.lookAgain()
            await clubs.refreshAll()
            await activity.refresh()
        }
    }

    /// Settings keeps your place for two minutes, then starts over.
    private func returnToSettings() {
        defer { settingsLeftAt = nil }
        guard let left = settingsLeftAt, Date().timeIntervalSince(left) > 120, !settingsPath.isEmpty else { return }
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { settingsPath = [] }
    }

    private static let updateCheckFailed = "Couldn’t check for updates"

    /// The answers to Check for Updates that the sidebar has no place for.
    private func sayAboutUpdate(_ stage: UpdateStage) {
        // Asked again, so the last answer is out of date.
        if stage == .checking { banners.removeAll { $0.title == Self.updateCheckFailed } }
        guard AppUpdater.shared.isAsked, !AppUpdater.shared.hasNotice else { return }
        switch stage {
        case .current:
            announce(BannerMessage(ok: true, title: "Shelf is up to date", message: "You have the newest version, \(AppInfo.version)."))
        case .failed:
            announce(BannerMessage(ok: false, title: Self.updateCheckFailed, message: "Check your internet connection, then try again."))
        case .misplaced:
            announce(BannerMessage(ok: false, title: "Shelf can’t update itself here", message: "Quit Shelf, drag it into your Applications folder, and open it from there."))
        default: return
        }
        AppUpdater.shared.isAsked = false
    }

    /// Shows a banner, under any already up. The same news is not shown
    /// twice.
    private func announce(_ message: BannerMessage) {
        guard !banners.contains(where: { $0.title == message.title && $0.message == message.message }) else { return }
        withAnimation(.easeOut(duration: 0.2)) { banners.append(message) }
    }

    private func dismiss(_ banner: BannerMessage) {
        withAnimation(.easeIn(duration: 0.2)) { banners.removeAll { $0.id == banner.id } }
    }

    /// Any web page can open a `shelf://` link, and a server that is
    /// added with a login is sent your profile to back up. So a link
    /// only ever asks.
    private func readPairing(_ url: URL) {
        // A second link must not swap the address under a finger that is
        // about to say yes to the first.
        guard pairingRequest == nil else { return }
        guard url.scheme?.lowercased() == "shelf", url.host == "add-source",
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else {
            announce(BannerMessage(ok: false, title: "This link doesn’t work", message: "Ask whoever sent it for a new one."))
            return
        }

        let items = parts.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value?.trimmingCharacters(in: .whitespaces)
        }

        guard let raw = value("url"), let root = URL(string: raw),
              ["http", "https"].contains(root.scheme?.lowercased()), root.host != nil
        else {
            announce(BannerMessage(ok: false, title: "This link doesn’t work", message: "Ask whoever sent it for a new one."))
            return
        }

        let username = value("u").flatMap { $0.isEmpty ? nil : $0 }
        let password = value("p").flatMap { $0.isEmpty ? nil : $0 }
        let existing = libraryStore.sources.first { $0.rootURL == root }

        if let existing, username == nil || (username == existing.username && password == nil) {
            selection = .discover
            announce(BannerMessage(
                ok: true,
                title: "Already added",
                message: "\(existing.name) is already one of your servers."
            ))
            return
        }
        pairingRequest = PairingRequest(root: root, username: username, password: password, existing: existing)
    }

    private func pair(_ request: PairingRequest) async {
        let root = request.root, username = request.username, password = request.password

        // Same server, different login: this Mac was set up with
        // somebody else's — most likely the admin's, from before there
        // were accounts. The code is for this person, so it becomes
        // their login here. Checked before it is saved, so a stale code
        // cannot sign a working Mac out.
        if let existing = request.existing, let username {
            await switchLogin(existing, username: username, password: password)
            return
        }

        var source = CatalogSource(name: "Catalog", rootURL: root, username: username)
        do {
            let feed = try await OPDSClient(source: source, trying: password).feed()
            if !feed.title.isEmpty { source.name = feed.title }
            libraryStore.addSource(source, password: password)
            selection = .discover
            announce(BannerMessage(
                ok: true,
                title: "Added \(source.name)",
                message: "Its books are in Discover."
            ))
        } catch {
            announce(BannerMessage(
                ok: false,
                title: "Couldn’t add this server",
                message: error.localizedDescription
            ))
        }
    }
}

extension RootView {
    fileprivate func switchLogin(_ existing: CatalogSource, username: String, password: String?) async {
        let trial = CatalogSource(name: existing.name, rootURL: existing.rootURL, username: username)
        do {
            _ = try await OPDSClient(source: trial, trying: password).feed()
            libraryStore.signIn(existing, username: username, password: password)
            selection = .discover
            announce(BannerMessage(
                ok: true,
                title: "Signed in as \(username)",
                message: "\(existing.name) now uses your own login on this Mac."
            ))
        } catch {
            announce(BannerMessage(
                ok: false,
                title: "Couldn’t sign in",
                message: error.localizedDescription
            ))
        }
    }
}

/// What a pairing link asks for, held until you have said yes.
private struct PairingRequest: Identifiable {
    let id = UUID()
    let root: URL
    let username: String?
    let password: String?
    let existing: CatalogSource?

    var title: String {
        existing == nil ? "Add this server?" : "Change your login?"
    }

    var confirm: String { existing == nil ? "Add" : "Change" }

    var message: String {
        if let existing, let username {
            let change = existing.username == username
                ? "with a new password" : existing.username.map { "instead of \($0)" } ?? "from now on"
            return "A link wants this Mac to use \(existing.name) as \(username) \(change)."
        }
        let address = root.typedAddress
        guard let username else {
            return "A link wants to add \(address). Only add it if you know whose it is."
        }
        return "A link wants to add \(address) and sign in as \(username). Only add a server you trust: if it runs Shelf, your profile is backed up to it."
    }
}

/// The library that would not open at launch. See `LibraryStore.unreadableFile`.
private struct UnreadableLibrary: Identifiable {
    let file: URL
    var id: URL { file }

    static let message = "The old one was kept, and you’re starting with an empty one. Your book files are still on this Mac. For help getting your library back, write to \(AppInfo.feedbackEmail)."
}

/// One thing to say at the bottom of the window. Good news leaves on its
/// own. A problem waits to be clicked away: it may have arrived behind
/// a sheet or an open book.
private struct BannerMessage: Identifiable {
    let id = UUID()
    let ok: Bool
    let title: String
    let message: String
    /// Where clicking it goes, when it is about something to see.
    var open: (() -> Void)?
}

private struct Banner: View {
    let result: BannerMessage
    let dismiss: () -> Void

    init(_ result: BannerMessage, dismiss: @escaping () -> Void) {
        self.result = result
        self.dismiss = dismiss
    }

    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: result.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(result.ok ? Token.success : Token.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text(result.title)
                    .font(Token.ui(14, .semibold))
                    .foregroundStyle(Token.text)
                Text(result.message)
                    .font(Token.ui(12))
                    .foregroundStyle(Token.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let open = result.open {
                HeaderPill("Show") {
                    open()
                    dismiss()
                }
            }
            CloseButton(action: dismiss)
                .padding(-4)
        }
        .padding(14)
        .floatingCard(radius: Token.cardRadius)
        .frame(maxWidth: Token.Width.flow)
        .padding(.horizontal, Token.pageGutter)
        .onHover { isHovered = $0 }
        // Good news leaves on its own, but not from under the pointer. A
        // problem stays until it is closed.
        .task(id: isHovered) {
            guard result.ok, !isHovered, (try? await Task.sleep(for: .seconds(4))) != nil else { return }
            dismiss()
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
