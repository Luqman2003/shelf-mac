import SwiftUI
import CoreImage.CIFilterBuiltins
import UniformTypeIdentifiers

/// Talks to the account routes on a Shelf server's club service.
///
/// Signed in with the source's own login, the same one the catalog uses.
/// The server decides what that login may do: anyone can ask who they
/// are, only the admin can see or change the list.
struct AccountsClient {
    let source: CatalogSource
    var session = URLSession.app

    struct Account: Codable, Identifiable, Hashable {
        let name: String
        let role: String
        let builtin: Bool
        /// Only on `me()`, and only for an admin: how many are asking.
        var waiting: Int?
        var id: String { name }
        var isAdmin: Bool { role == "admin" }
    }

    /// A login and its password, which the server returns exactly once.
    struct Issued: Codable {
        let account: Account
        let password: String
    }

    private struct Me: Codable { let name: String; let role: String; let builtin: Bool; let waiting: Int? }

    /// Someone who asked for a login from their own device.
    struct Waiting: Codable, Identifiable, Hashable {
        let id: String
        let name: String
        let createdAt: Double
        var askedAt: Date { Date(timeIntervalSince1970: createdAt / 1000) }
    }
    private struct WaitingList: Codable { let requests: [Waiting] }
    private struct List: Codable { let accounts: [Account] }
    private struct Failure: Codable { let error: String }

    func request(_ method: String, _ path: String, body: [String: Any]? = nil) throws -> URLRequest {
        guard let url = URL(string: path, relativeTo: source.rootURL) else { throw AccountsError.badURL }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        if let header = source.authorizationHeader {
            request.setValue(header, forHTTPHeaderField: "authorization")
        }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        return request
    }

    func send<T: Decodable>(_ request: URLRequest, as: T.Type) async throws -> T {
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ..< 300).contains(status) else {
            let message = (try? JSONDecoder().decode(Failure.self, from: data))?.error
            throw AccountsError.server(status, message)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// Who this source is signed in as. Nil on a server too old to have
    /// accounts, which is a server where only the admin login exists.
    func me() async -> Account? {
        guard let request = try? request("GET", "club/accounts/me"),
              let me = try? await send(request, as: Me.self)
        else { return nil }
        return Account(name: me.name, role: me.role, builtin: me.builtin, waiting: me.waiting)
    }

    func list() async throws -> [Account] {
        try await send(request("GET", "club/accounts"), as: List.self).accounts
    }

    func waiting() async throws -> [Waiting] {
        try await send(request("GET", "club/accounts/requests"), as: WaitingList.self).requests
    }

    func approve(_ id: String) async throws {
        struct Approved: Codable { let account: Account }
        _ = try await send(request("POST", "club/accounts/requests/\(id)/approve"), as: Approved.self)
    }

    func deny(_ id: String) async throws {
        struct OK: Codable { let ok: Bool }
        _ = try await send(request("DELETE", "club/accounts/requests/\(id)"), as: OK.self)
    }

    func create(name: String) async throws -> Issued {
        try await send(request("POST", "club/accounts", body: ["name": name]), as: Issued.self)
    }

    func resetPassword(_ name: String) async throws -> Issued {
        try await send(request("POST", "club/accounts/\(name)/password"), as: Issued.self)
    }

    func remove(_ name: String) async throws {
        struct OK: Codable { let ok: Bool }
        _ = try await send(request("DELETE", "club/accounts/\(name)"), as: OK.self)
    }

    func deleteMine() async throws {
        struct OK: Codable { let ok: Bool }
        do {
            _ = try await send(request("DELETE", "club/accounts/me"), as: OK.self)
        } catch AccountsError.server(403, _), AccountsError.server(404, _) {
            // A server from before this took "me" for someone's name, and
            // its answers ("only an admin…") would point the wrong way.
            throw AccountsError.cannotDeleteMine
        }
    }
}

enum AccountsError: LocalizedError {
    case badURL
    case cannotDeleteMine
    case server(Int, String?)

    var errorDescription: String? {
        switch self {
        case .badURL: "Check the server address and try again."
        case .cannotDeleteMine: "This server can’t delete logins from the app yet. Ask its admin to delete yours."
        case .server(401, _): "Your login didn’t work. Your password may have changed."
        case .server(403, _): "Only the server's admin can manage accounts."
        case .server(404, nil): "Update Shelf Server to use logins."
        case let .server(_, message?): message.prefix(1).uppercased() + message.dropFirst() + "."
        case let .server(status, nil): "That didn’t work. Try again in a minute. (Error \(status))"
        }
    }
}

/// People on one Shelf server, for its admin: who is waiting to join,
/// with Decline and Let in, and who can read already, each with a ⋯ to
/// reset their password or remove them. Reached from Edit source's
/// People rows and from the request card at the top of Discover.
///
/// Each person's library stays on their own device, and the server's books
/// are shared by everyone. The server also keeps each login's profile
/// backup and reading places (`PlaceSync`). A join request carries only the name it asked
/// with: never the device it came from.
struct PeoplePage: View {
    let source: CatalogSource

    @State private var accounts: [AccountsClient.Account] = []
    @State private var requests: [AccountsClient.Waiting] = []
    @State private var loading = true
    @State private var error: String?
    @State private var newName = ""
    @State private var busy = false
    @State private var issued: AccountsClient.Issued?
    @State private var removing: AccountsClient.Account?
    @State private var resetting: AccountsClient.Account?

    private var client: AccountsClient { AccountsClient(source: source) }

    /// Everyone but the server's own admin login.
    private var readers: [AccountsClient.Account] { accounts.filter { !$0.builtin } }

    var body: some View {
        ShelfPage(title: "People", spacing: 28) {
            Text(source.name)
                .textStyle(.callout)
                .foregroundStyle(Token.textMuted)
                .padding(.top, -20)

            PageSection(
                title: "Waiting · \(requests.count)",
                footer: requests.isEmpty ? "Nobody is waiting. People from your groups can ask to read from \(source.name)." : nil
            ) {
                ForEach(requests) { waiting in
                    requestRow(waiting)
                }
            }

            PageSection(
                title: "Can read · \(readers.count)",
                footer: "They can only read. Each person’s library stays on their own device."
            ) {
                if loading && accounts.isEmpty {
                    LoadingLine(text: "Asking \(source.name)…")
                }
                ForEach(readers) { account in
                    row(account)
                }
            }

            PageSection(
                title: "Add someone",
                footer: "You’ll get a code for their phone’s Camera, and a link for a Mac. It signs them in with their own login."
            ) {
                HStack(spacing: 10) {
                    TextField("Name", text: $newName, prompt: .prompt("Name, like sam"))
                        .font(Token.sans(16, 340))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .submitLabel(.done)
                        .onSubmit(create)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .fieldBackground()
                    HeaderPill(busy ? "Adding…" : "Add", prominent: true, action: create)
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                }
            }

            if let error {
                Text(error)
                    .textStyle(.subhead)
                    .foregroundStyle(Token.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .menuCommand(.refresh) { Task { await load() } }
        .shelfSheet(item: $issued) { PairingCodeSheet(source: source, issued: $0) }
        .shelfDialog(item: $removing) { account in
            VStack(spacing: 16) {
                PersonDot(name: account.name, size: 56)
                DialogText(
                    title: "Remove \(account.name) from \(source.name)?",
                    message: "Books from \(source.name) disappear from their Discover. They can ask to join again later."
                )
            }
            DialogButtons(confirm: "Remove", destructive: true) { remove(account) }
        }
        // Resetting looked harmless and was not: the old password stops
        // working at once, so whichever device holds it is signed out.
        .shelfDialog(item: $resetting) { account in
            DialogText(
                title: "Reset \(account.name)'s password?",
                message: "Every device signed in as \(account.name) is signed out until it uses the new code or link. Only do this if the password is lost or someone else has it."
            )
            DialogButtons(confirm: "Reset", destructive: true) { reset(account) }
        }
    }

    private func row(_ account: AccountsClient.Account) -> some View {
        HStack(spacing: 14) {
            PersonDot(name: account.name, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(account.name)
                    .textStyle(.headline)
                    .foregroundStyle(Token.text)
                Text(account.isAdmin ? "Admin" : "Can read")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            DropdownMenuButton(
                title: "Options for \(account.name)",
                actions: [
                    DropdownAction(label: "Reset password…", systemImage: "key") { resetting = account },
                    DropdownAction(label: "Remove", systemImage: "person.crop.circle.badge.minus", destructive: true) { removing = account },
                ]
            )
        }
        .frame(minHeight: 64)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func requestRow(_ waiting: AccountsClient.Waiting) -> some View {
        HStack(spacing: 14) {
            PersonDot(name: waiting.name, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(waiting.name)
                    .textStyle(.headline)
                    .foregroundStyle(Token.text)
                Text(waiting.askedAt.formatted(.relative(presentation: .named)))
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Decline") { decide(waiting, approve: false) }
                .buttonStyle(.shelf(.secondary, fullWidth: false, height: 32, fontSize: 13, padding: 12))
            Button("Let in") { decide(waiting, approve: true) }
                .buttonStyle(.shelf(.primary, fullWidth: false, height: 32, fontSize: 13, padding: 12))
        }
        .frame(minHeight: 64)
        .overlay(alignment: .bottom) { Hairline() }
        .disabled(busy)
    }

    private func decide(_ waiting: AccountsClient.Waiting, approve: Bool) {
        busy = true
        Task {
            defer { busy = false }
            do {
                if approve {
                    try await client.approve(waiting.id)
                } else {
                    try await client.deny(waiting.id)
                }
                error = nil
                await load()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            // A server from before requests existed has no such list.
            requests = ((try? await client.waiting()) ?? []).sorted { $0.createdAt > $1.createdAt }
            accounts = try await client.list()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func create() {
        let name = newName.trimmingCharacters(in: .whitespaces).lowercased()
        guard !name.isEmpty, !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                issued = try await client.create(name: name)
                newName = ""
                error = nil
                await load()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func reset(_ account: AccountsClient.Account) {
        Task {
            do {
                issued = try await client.resetPassword(account.name)
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func remove(_ account: AccountsClient.Account) {
        Task {
            do {
                try await client.remove(account.name)
                error = nil
                await load()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// The one time a new password is shown: as a code the other person's
/// Camera opens straight into Shelf, as a link for a Mac, and as text for
/// typing by hand.
struct PairingCodeSheet: View {
    let source: CatalogSource
    let issued: AccountsClient.Issued
    /// Your own login, shown to sign in another device of yours, rather
    /// than a fresh one handed to someone else.
    var ownLogin = false

    @State private var copied = false

    /// The same link the server's /setup page draws, so either way of
    /// pairing lands in the same place in the app.
    private var link: URL? {
        var root = source.rootURL.absoluteString
        if !root.hasSuffix("/") { root += "/" }
        var parts = URLComponents()
        parts.scheme = "shelf"
        parts.host = "add-source"
        parts.queryItems = [
            URLQueryItem(name: "url", value: root),
            URLQueryItem(name: "u", value: issued.account.name),
            URLQueryItem(name: "p", value: issued.password),
        ]
        // URLComponents leaves ":" and "/" in a query value alone, which
        // the app's own parser accepts; "+" and "&" it encodes.
        return parts.url
    }

    var body: some View {
        SheetPage(eyebrow: source.name, title: "Sign in as \(issued.account.name)") {
            Text(instructions)
                .textStyle(.subhead)
                .foregroundStyle(Token.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            if let link, let image = qrImage(link.absoluteString) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 200, height: 200)
                    .padding(16)
                    // White in every theme, or a camera cannot read it.
                    .background(.white, in: RoundedRectangle(cornerRadius: Token.cardRadius))
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Sign-in code")
            }

            VStack(spacing: 0) {
                LeaderRow(label: "Server", value: source.rootURL.host ?? source.rootURL.absoluteString)
                LeaderRow(label: "Username", value: issued.account.name)
                LeaderRow(label: "Password", value: issued.password, isCode: true)
                    .textSelection(.enabled)
            }
        } foot: {
            if let link {
                HStack(spacing: 12) {
                    Button(copied ? "Copied" : "Copy link") {
                        SecretPasteboard.copy(link.absoluteString)
                        copied = true
                    }
                    .buttonStyle(.shelf)
                    ShareLink("Share link", item: link)
                        .labelStyle(.titleOnly)
                        .buttonStyle(.shelf(.secondary))
                }
            }
            Text(ownLogin
                 ? "Anyone with this code or link is signed in as you. Show it only to your own devices."
                 : "You’ll only see this password once. If it’s lost, reset it from the account’s menu.")
                .textStyle(.footnote)
                .foregroundStyle(Token.textMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        // A new password is not shown again, so a stray click must not close it.
        .cardHoldsInput(!ownLogin)
    }

    private var instructions: String {
        let scan = ownLogin
            ? "Scan this with your other device’s Camera. It opens Shelf and signs it in to \(source.name) as \(issued.account.name)."
            : "Scan this with \(issued.account.name)’s phone Camera. It opens Shelf and signs them in to \(source.name)."
        return scan + " On a Mac, open the link instead."
    }

    private func qrImage(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?
            .transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
            let cg = CIContext().createCGImage(output, from: output.extent)
        else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Copies something that holds a password: to this Mac only, not to the
/// owner's other devices, and off the clipboard again after two minutes or
/// when Shelf quits.
@MainActor
enum SecretPasteboard {
    /// What clipboard managers look for to leave an item alone.
    private static let concealed = "org.nspasteboard.ConcealedType"

    static func copy(_ secret: String, to board: UIPasteboard = .general, clearAfter delay: Duration = .seconds(120)) {
        board.setItems([[UTType.utf8PlainText.identifier: secret, concealed: ""]], options: [.localOnly: true])
        let copied = board.changeCount
        let quitting = NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { clear(board, ifStill: copied) }
        }
        Task {
            try? await Task.sleep(for: delay)
            NotificationCenter.default.removeObserver(quitting)
            clear(board, ifStill: copied)
        }
    }

    /// Something copied since is not ours to clear.
    private static func clear(_ board: UIPasteboard, ifStill copied: Int) {
        if board.changeCount == copied { board.items = [] }
    }
}
