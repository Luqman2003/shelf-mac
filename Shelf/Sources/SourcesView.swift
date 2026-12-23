import SwiftUI

/// The canvas's "Modules" tab, narrowed to what books actually need:
/// the OPDS catalogs the user has added. Nothing here downloads code.
struct SourcesView: View {
    @Environment(LibraryStore.self) private var store
    @State private var adding = false
    #if !APP_STORE
    /// Sources whose server has a manga fetcher behind it, so its
    /// Tachiyomi extensions can be managed from here. Asked rather
    /// than guessed: a URL says nothing about what is behind it.
    @State private var manageable: Set<UUID> = []
    #endif
    /// How many people are asking to join each server this Mac is signed
    /// in to as an admin.
    @State private var waiting: [UUID: Int] = [:]

    /// Pushed from Discover or Settings, inside their navigation
    /// stack, rather than standing as a tab with one of its own.
    var embedded = false

    @State private var editing: CatalogSource?
    /// The request whose waiting screen View opened.
    @State private var viewing: AccessRequest?
    /// Which sources answered just now. Missing means not asked yet.
    @State private var online: [UUID: Bool] = [:]

    #if !APP_STORE
    /// Installed extensions and waiting updates, per source with a manga
    /// fetcher.
    @State private var extensionCounts: [UUID: (installed: Int, updates: Int)] = [:]
    #endif

    var body: some View {
        if embedded {
            content
        } else {
            NavigationStack { content }
                .tint(Token.accent)
        }
    }

    /// "Online · 1,180 books, 12 series", with its dot.
    private func status(_ source: CatalogSource, manga: Bool) -> some View {
        let state = online[source.id]
        let held = store.held(from: source)
        var parts: [String] = []
        if !manga, held.books > 0 || held.series == 0 { parts.append("\(held.books.formatted()) \(held.books == 1 ? "book" : "books")") }
        if manga || held.series > 0 { parts.append("\(held.series.formatted()) series") }
        return HStack(spacing: 8) {
            Circle()
                .fill(state == true ? Token.online : Token.textMuted)
                .frame(width: 7, height: 7)
            Text((state == nil ? "Checking" : state == true ? "Online" : "Offline") + " · \(parts.joined(separator: ", "))")
                .textStyle(.subhead)
                .foregroundStyle(Token.text)
        }
    }

    /// Where it is: the address without the scheme.
    private func place(_ source: CatalogSource) -> String {
        let url = source.rootURL
        let host = url.host() ?? url.absoluteString
        let port = url.port.map { ":\($0)" } ?? ""
        let path = url.path == "/" ? "" : url.path
        return "OPDS · " + host + port + path
    }

    /// One source, as the design lists it: the round glyph level with the
    /// name, then its address, whether it answers and, for a server you
    /// run, who is waiting to join; Edit at the middle of the row. A manga
    /// source has its extensions in a card underneath.
    private func sourceRow(_ source: CatalogSource, manga: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sourceLine(source, manga: manga)
            #if !APP_STORE
            if manga { extensionsPanel(source) }
            #endif
        }
        .padding(.vertical, 16)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func sourceLine(_ source: CatalogSource, manga: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                RowIcon(systemImage: manga ? "photo" : "book")
                VStack(alignment: .leading, spacing: 4) {
                    Text(source.name)
                        .font(Token.sans(17, 540))
                        .tracking(-0.14)
                        .foregroundStyle(Token.text)
                    Text(place(source))
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .lineLimit(2)
                    status(source, manga: manga)
                        .padding(.top, 4)
                    if let count = waiting[source.id], count > 0 {
                        NavigationLink {
                            PeoplePage(source: source)
                        } label: {
                            StatusPill(count == 1 ? "1 person waiting to join" : "\(count) people waiting to join")
                        }
                        .buttonStyle(.drawn(in: Capsule()))
                        .padding(.top, 6)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HeaderPill("Edit") { editing = source }
                .accessibilityLabel("Edit \(source.name)")
        }
    }

    #if !APP_STORE
    /// The card under a source: a round glyph, what it opens and a line
    /// about it, and a chevron.
    private func sourceCard<Destination: View, Detail: View>(
        systemImage: String,
        title: String,
        @ViewBuilder detail: () -> Detail,
        @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Token.onAccent)
                    .frame(width: 24, height: 24)
                    .background(Token.accentFill, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(Token.sans(15, 540))
                        .tracking(-0.14)
                        .foregroundStyle(Token.text)
                    detail()
                        .font(Token.sans(13, 340))
                        .foregroundStyle(Token.textMuted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Token.textMuted)
            }
            .padding(12)
            .background(Token.accentFill.opacity(0.06), in: RoundedRectangle(cornerRadius: Token.Radius.md))
            .contentShape(Rectangle())
        }
        .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.Radius.md)))
    }

    /// Under a manga source: its extensions, and any updates waiting.
    private func extensionsPanel(_ source: CatalogSource) -> some View {
        sourceCard(systemImage: "powerplug", title: "Extensions") {
            if let counts = extensionCounts[source.id] {
                Text("\(counts.installed) installed")
                    + Text(counts.updates > 0 ? " · " : "")
                    + Text(counts.updates == 0 ? "" : counts.updates == 1 ? "1 update" : "\(counts.updates) updates").foregroundStyle(Token.danger)
            } else {
                Text("Install and update manga sources")
            }
        } destination: {
            ExtensionsView(source: source)
        }
    }
    #endif

    private var content: some View {
        ShelfPage(title: "Servers") {
            RoundButton(systemImage: "plus", label: "Add a server") { adding = true }
        } content: {
            if store.sources.isEmpty && store.accessRequests.isEmpty {
                EmptyHint(
                    title: "No servers yet",
                    message: "Connect a server to read its books here. Works with Shelf Server, Calibre-Web, Kavita and any OPDS feed.",
                    actionTitle: "Connect a server"
                ) { adding = true }
            }

            if !store.sources.isEmpty || !store.accessRequests.isEmpty {
                PageSection(title: "Books · \(store.sources.count + store.accessRequests.count)") {
                    ForEach(store.sources) { source in
                        sourceRow(source)
                    }
                    // A server asked to join shows straight away, with
                    // where the request stands and View in place of Edit.
                    ForEach(store.accessRequests) { request in
                        accessRow(request)
                    }
                }
            }

            #if !APP_STORE
            let manga = store.sources.filter { manageable.contains($0.id) }
            if !manga.isEmpty {
                PageSection(title: "Manga · \(manga.count)") {
                    ForEach(manga) { source in
                        sourceRow(source, manga: true)
                    }
                }
            }
            #endif

            if store.sources.allSatisfy({ Gutenberg.serves($0.rootURL) }) {
                PageSection(footer: "Keep your books on a computer at home, and share them with people you invite.") {
                    Link(destination: AppInfo.setupURL) {
                        RowLabel(title: "Set up a server of your own", icon: "server.rack")
                    }
                    .buttonStyle(.row)
                }
            }

            Text("Shelf can’t open books with DRM.")
                .textStyle(.footnote)
                .foregroundStyle(Token.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .navigationDestination(item: $editing) { source in
            EditSourcePage(source: source, online: online[source.id])
                // A fresh page for each source, never one source's fields
                // left over in another's.
                .id(source.id)
        }
        .navigationDestination(item: $viewing) { request in
            JoinRequestPage(requestID: request.id)
        }
        .task { await probe() }
        .task { await refreshAbilities() }
        // While this screen is open, check back on any request every
        // few seconds, so a yes shows up while the person is looking.
        .task {
            while !Task.isCancelled {
                if store.accessRequests.contains(where: { $0.status == .waiting }) {
                    let admitted = await AccessClient.checkWaiting(in: store)
                    if !admitted.isEmpty { await refreshAbilities() }
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
        .shelfSheet(isPresented: $adding) { ConnectSourceSheet() }
    }

    /// Whether each source answers, for the dot on its card.
    private func probe() async {
        for source in store.sources {
            let ok = (try? await OPDSClient(source: source).feed()) != nil
            online[source.id] = ok
        }
    }
}

/// The design's Edit source page: what the source is called and where,
/// how this Mac signs in to it, and the way to remove it. On a Shelf
/// server, who else is let in (Accounts) and a login for another device.
struct EditSourcePage: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    /// The server as it was when the page opened.
    let opened: CatalogSource
    let online: Bool?

    init(source: CatalogSource, online: Bool?) {
        opened = source
        self.online = online
    }

    /// Who the server says this Mac is, asked again when the login changes.
    /// Nil for catalogs that are not Shelf servers.
    @State private var account: AccountsClient.Account?
    @State private var name = ""
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var confirmingRemove = false
    @State private var confirmingDelete = false
    @State private var deleting = false
    @State private var deleteProblem: String?
    @State private var showingLogin = false
    @State private var error: String?
    /// How many people besides the server's own login can read from it.
    @State private var canRead: Int?

    /// The server as it is now: a sign-in link can change the login while
    /// the page is open.
    private var source: CatalogSource { store.sources.first { $0.id == opened.id } ?? opened }

    private var isAdmin: Bool { account?.isAdmin == true }

    /// "Online · OPDS · 1,180 books", what the design puts under the
    /// name: whether it answers, and what of it is on the shelf.
    private var headline: String {
        let held = store.held(from: source)
        var parts = [online == nil ? "Checking" : online == true ? "Online" : "Offline", "OPDS"]
        if held.books > 0 { parts.append("\(held.books.formatted()) \(held.books == 1 ? "book" : "books")") }
        if held.series > 0 { parts.append("\(held.series.formatted()) series") }
        return parts.joined(separator: " · ")
    }

    private var changed: Bool {
        name != source.name
            || address != source.rootURL.absoluteString
            || username != (source.username ?? "")
            || !password.isEmpty
    }

    var body: some View {
        ShelfPage(title: "Edit server", spacing: 28) {
            HStack(spacing: 16) {
                Image(systemName: "book")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(Token.text)
                VStack(alignment: .leading, spacing: 4) {
                    Text(source.name)
                        .font(Token.sans(21, 540))
                        .tracking(-0.14)
                        .foregroundStyle(Token.text)
                    HStack(spacing: 8) {
                        Circle()
                            .fill(online == true ? Token.online : Token.textMuted)
                            .frame(width: 7, height: 7)
                        Text(headline)
                            .textStyle(.subhead)
                            .foregroundStyle(Token.textMuted)
                    }
                }
            }

            PageSection(title: "Server") {
                field("Name", text: $name, prompt: "My library")
                field("Address", text: $address, prompt: "https://…")
                // The Sources list no longer carries a Folders card under
                // each source; the catalog's own folders are here instead.
                LinkRow(title: "Browse folders") {
                    FeedView(source: source, url: source.rootURL, title: source.name)
                }
            }

            if isAdmin {
                PageSection(title: "People") {
                    peopleRow("Waiting to join", count: account?.waiting ?? 0)
                    peopleRow("Can read", count: canRead)
                    Text("People from your groups can ask to read from \(source.name). They can only read.")
                        .textStyle(.footnote)
                        .foregroundStyle(Token.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                }
            }

            PageSection(title: "Sign in") {
                field("Username", text: $username, prompt: "None")
                HStack(spacing: 14) {
                    Text("Password")
                        .textStyle(.body)
                        .foregroundStyle(Token.text)
                    SecureField("Password", text: $password, prompt: .prompt(Credentials.password(for: source.credentialKey) == nil ? "None" : "••••••••"))
                        .font(Token.sans(14, 340))
                        .foregroundStyle(Token.textMuted)
                        .multilineTextAlignment(.trailing)
                        .textContentType(.password)
                }
                .frame(minHeight: 56)
                .overlay(alignment: .bottom) { Hairline() }
            }

            if account != nil {
                PageSection(title: "On this server") {
                    if ownLogin != nil {
                        ActionRow(title: "Sign in another device") { showingLogin = true }
                    }
                    if let account, !account.builtin {
                        ActionRow(title: deleting ? "Deleting…" : "Delete my login", chevron: false) { confirmingDelete = true }
                            .disabled(deleting)
                    }
                }
            }

            VStack(spacing: 12) {
                if let error {
                    Text(error)
                        .textStyle(.subhead)
                        .foregroundStyle(Token.danger)
                }
                Button("Save changes") { save() }
                    .buttonStyle(.shelf)
                    .disabled(!changed)
                Button("Remove server") { confirmingRemove = true }
                    .buttonStyle(.shelf(.danger))
                Text("Books you downloaded from it stay in your library.")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .multilineTextAlignment(.center)
            }
        }
        .confirmDialog(
            "Remove \(source.name)?",
            message: "Books you downloaded from it stay in your library. Its saved password is deleted from this Mac. You can add the server again later.",
            confirm: "Remove",
            isPresented: $confirmingRemove
        ) {
            store.removeSource(source)
            dismiss()
        }
        .confirmDialog(
            "Delete your login?",
            message: "This permanently deletes the login “\(account?.name ?? "")” with your profile backup and reading places on \(source.name), and removes the server from this Mac. Downloaded books stay. You’ll still be in your groups, so leave those separately.",
            confirm: "Delete",
            isPresented: $confirmingDelete
        ) { deleteLogin() }
        // Not the line over Save changes, which can be out of sight from
        // this row.
        .messageDialog("Login not deleted", message: $deleteProblem)
        .shelfSheet(isPresented: $showingLogin) {
            if let ownLogin { PairingCodeSheet(source: source, issued: ownLogin, ownLogin: true) }
        }
        .onAppear {
            name = source.name
            address = source.rootURL.absoluteString
            username = source.username ?? ""
        }
        .onChange(of: source.username) { old, new in
            if username == old ?? "" { username = new ?? "" }
        }
        .task(id: source.username) { await askWhoThisIs() }
    }

    private func askWhoThisIs() async {
        account = nil
        confirmingDelete = false
        let client = AccountsClient(source: source)
        let me = await client.me()
        guard !Task.isCancelled else { return }
        account = me
        guard isAdmin, let accounts = try? await client.list() else { return }
        canRead = accounts.filter { !$0.builtin }.count
    }

    /// A PEOPLE row: its name, its number in the small accent pill, and
    /// a chevron. Both rows open the People page.
    private func peopleRow(_ title: String, count: Int?) -> some View {
        NavigationLink {
            PeoplePage(source: source)
        } label: {
            HStack(spacing: 10) {
                Text(title)
                    .textStyle(.body)
                    .foregroundStyle(Token.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let count {
                    StatusPill("\(count)")
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Token.textMuted)
            }
            .frame(minHeight: 56)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { Hairline() }
        }
        .buttonStyle(.row)
    }

    private func deleteLogin() {
        let source = source
        deleting = true
        Task {
            do {
                try await AccountsClient(source: source).deleteMine()
                store.removeSource(source)
                dismiss()
            } catch {
                deleteProblem = error.localizedDescription
            }
            deleting = false
        }
    }

    /// A row whose value is typed in place, at its end.
    private func field(_ label: String, text: Binding<String>, prompt: String) -> some View {
        HStack(spacing: 14) {
            Text(label)
                .textStyle(.body)
                .foregroundStyle(Token.text)
            TextField(label, text: text, prompt: .prompt(prompt))
                .font(Token.sans(14, 340))
                .foregroundStyle(Token.textMuted)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
        .frame(minHeight: 56)
        .overlay(alignment: .bottom) { Hairline() }
    }

    /// The login this Mac has here, to hand to another device.
    private var ownLogin: AccountsClient.Issued? {
        guard let account, let password = Credentials.password(for: source.credentialKey) else { return nil }
        return AccountsClient.Issued(account: account, password: password)
    }

    private func save() {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespaces)), url.scheme != nil, url.host() != nil else {
            error = "Enter the full address, like https://books.example.com/opds."
            return
        }
        var updated = source
        updated.name = name.trimmingCharacters(in: .whitespaces).isEmpty ? source.name : name
        updated.rootURL = url
        updated.username = username.isEmpty ? nil : username
        store.updateSource(updated, password: password.isEmpty ? nil : password)
        dismiss()
    }
}

extension SourcesView {
    /// Who this Mac is on each source, which decides whether Accounts
    /// is offered, and whether there is a manga fetcher behind it, which
    /// decides the same for Extensions. Asked rather than inferred: a URL
    /// says nothing about either.
    private func refreshAbilities() async {
        #if !APP_STORE
        var found: Set<UUID> = []
        #endif
        var asking: [UUID: Int] = [:]
        for source in store.sources {
            #if !APP_STORE
            let shim = DiscoverClient(source: source, shim: .manga)
            if await shim.isAvailable() {
                found.insert(source.id)
                if let all = try? await shim.extensions() {
                    extensionCounts[source.id] = (all.filter(\.isInstalled).count, all.filter(\.hasUpdate).count)
                }
            }
            #endif
            if let me = await AccountsClient(source: source).me(), me.isAdmin {
                asking[source.id] = me.waiting ?? 0
            }
        }
        #if !APP_STORE
        manageable = found
        #endif
        waiting = asking
    }
}

extension SourcesView {
    /// A server this Mac has asked to join, until it is let in: a
    /// tinted book glyph, its name and address, a pill for where the
    /// request stands, and View, which opens the waiting screen.
    @ViewBuilder
    private func accessRow(_ request: AccessRequest) -> some View {
        let forget = DropdownAction(label: "Forget this request", systemImage: "trash", destructive: true) {
            store.removeAccessRequest(request)
        }
        HStack(alignment: .center, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                Glyph(name: "book", size: 17, symbolSize: 15)
                    .foregroundStyle(Token.accent)
                    .frame(width: 32, height: 32)
                    .background(Token.accentWash, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(request.source.name)
                        .font(Token.sans(17, 540))
                        .tracking(-0.14)
                        .foregroundStyle(Token.text)
                    Text(place(request.source))
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .lineLimit(2)
                    Group {
                        switch request.status {
                        case .waiting:
                            StatusPill("Waiting for \(request.source.hostLabel)")
                        case .denied:
                            StatusPill("Declined", tone: .danger)
                        case .expired:
                            StatusPill("Request expired", tone: .danger)
                        }
                    }
                    .padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if request.status == .waiting {
                HeaderPill("View") { viewing = request }
                    .accessibilityLabel("View request to \(request.source.name)")
                DropdownMenuButton(title: "Options for \(request.source.name)", actions: [forget])
            } else {
                HeaderPill("Forget") { store.removeAccessRequest(request) }
            }
        }
        .padding(.vertical, 16)
        .overlay(alignment: .bottom) { Hairline() }
        .rightClickMenu([forget])
    }
}

/// The design's Connect a source sheet: an address, a login if the
/// catalog wants one, and Connect. Verifies the feed parses before
/// saving it, so a typo or a 401 is caught here rather than on Discover.
///
/// A Shelf server can also be asked for a login instead: whoever runs it
/// lets you in from their device, and the source appears when they do.
struct ConnectSourceSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.closeCard) private var closeCard
    @Environment(\.openURL) private var openURL

    @State private var urlText = ""
    @State private var username = ""
    @State private var password = ""
    @State private var checking = false
    @State private var error: String?
    @State private var foundTitle: String?
    @State private var mode = Mode.login

    /// Signing in with a login you were given, or asking the server's
    /// admin for one. Asking is a Shelf server thing; another OPDS
    /// catalog answers 404 and the sheet says so.
    enum Mode: Hashable { case login, ask }

    private var trimmedName: String {
        username.trimmingCharacters(in: .whitespaces).lowercased()
    }

    private var canSubmit: Bool {
        guard parsedURL != nil, !checking else { return false }
        return mode == .login || !trimmedName.isEmpty
    }

    private var parsedURL: URL? {
        var text = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        return URL(string: text)
    }

    var body: some View {
        SheetPage(title: mode == .ask ? "Ask for a login" : "Connect a server") {
            Text(mode == .ask
                 ? "Works with Shelf Server. Whoever runs it sees your name and decides whether to let you in."
                 : "Works with Shelf Server, Calibre-Web, Kavita, Komga and any OPDS feed.")
                .textStyle(.subhead)
                .foregroundStyle(Token.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            LabeledField(label: "Address") {
                TextField("Address", text: $urlText, prompt: .prompt("https://books.example.com/opds"))
                    .focusedOnAppear()
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            switch mode {
            case .login:
                HStack(alignment: .top, spacing: 16) {
                    LabeledField(label: "Username") {
                        TextField("Username", text: $username, prompt: .prompt("Optional"))
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    LabeledField(label: "Password") {
                        SecureField("Password", text: $password, prompt: .prompt("Optional"))
                            .textContentType(.password)
                    }
                }
            case .ask:
                LabeledField(label: "Your name") {
                    TextField("Your name", text: $username, prompt: .prompt("Like sam"))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }

            if let foundTitle {
                Label("Reached “\(foundTitle)”", systemImage: "checkmark")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.text)
            }
            if let error {
                Text(error)
                    .textStyle(.subhead)
                    .foregroundStyle(Token.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } foot: {
            Button(checking ? "Checking…" : mode == .ask ? "Ask to join" : "Connect", action: submit)
            .buttonStyle(.shelf)
            .disabled(!canSubmit)
            .returnShortcut()

            Text(mode == .ask ? "You won’t need a password." : "Your login is kept in your Keychain.")
                .textStyle(.subhead)
                .foregroundStyle(Token.textMuted)
                .multilineTextAlignment(.center)
            TextLink(mode == .ask ? "I have a login" : "No login? Ask for one") {
                withAnimation(.snappy) {
                    mode = mode == .ask ? .login : .ask
                    error = nil
                }
            }
            TextLink("No server yet? Set one up") { openURL(AppInfo.setupURL) }
        }
        // Return in a field goes to the field, not to the button's shortcut.
        .onSubmit(submit)
        .cardHoldsInput(!(urlText + username + password).isEmpty)
    }

    private func submit() {
        guard canSubmit else { return }
        checking = true
        Task {
            switch mode {
            case .login: await verifyAndSave()
            case .ask: await askForAccess()
            }
        }
    }

    private func askForAccess() async {
        guard let url = parsedURL, !trimmedName.isEmpty else { return }
        error = nil

        let password = AccessClient.newPassword()
        do {
            let asked = try await AccessClient(rootURL: url).ask(name: trimmedName, password: password)
            let source = CatalogSource(
                name: url.host ?? "Catalog",
                rootURL: url,
                username: asked.name
            )
            store.addAccessRequest(
                AccessRequest(id: asked.id, source: source, status: .waiting, askedAt: Date()),
                password: password
            )
            closeCard()
        } catch {
            self.error = error.localizedDescription
            checking = false
        }
    }

    private func verifyAndSave() async {
        guard let url = parsedURL else { return }
        error = nil
        foundTitle = nil

        // Kept only if the feed actually parses.
        let candidate = CatalogSource(
            name: url.host ?? "Catalog",
            rootURL: url,
            username: username.isEmpty ? nil : username
        )
        let password = password.isEmpty ? nil : password

        do {
            let feed = try await OPDSClient(source: candidate, trying: password).feed()
            foundTitle = feed.title
            var saved = candidate
            if !feed.title.isEmpty { saved.name = feed.title }
            store.addSource(saved, password: password)
            try? await Task.sleep(for: .milliseconds(500))
            closeCard()
        } catch {
            self.error = error.localizedDescription
            checking = false
        }
    }
}

extension LibraryStore {
    /// What the shelf holds from a source: its books, and its manga
    /// counted as the shelf shows them, chapters folded into series.
    fileprivate func held(from source: CatalogSource) -> (books: Int, series: Int) {
        var books = 0
        var series = Set<String>()
        for work in works {
            guard let url = work.acquisitionURL ?? work.coverURL ?? work.streamTemplate.flatMap(URL.init(string:)),
                  self.source(matching: url)?.id == source.id
            else { continue }
            if work.kind == .comic {
                series.insert(work.seriesKey ?? work.id.uuidString)
            } else {
                books += 1
            }
        }
        return (books, series.count)
    }
}
