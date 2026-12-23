import SwiftUI

// Asking to read from someone else's Shelf server, and answering such
// a request, as the design draws both sides. Nothing about it lives only
// in a popup: the person asking has a card at the top of Discover, a row
// in Sources and the waiting screen; the host has a card at the top of
// Discover, a pill in Sources and the People page.
//
// A request carries the name it asked with and nothing else: never the
// device or its model.

/// A request this Mac made that the host let in during this run of
/// the app: Discover says "You're in" once, and the waiting screen shows
/// its finished state, before both go back to ordinary.
struct AdmittedRequest: Identifiable, Hashable {
    let id: String
    let source: CatalogSource
    let askedAt: Date
    let admittedAt: Date
    var seen = false
}

extension CatalogSource {
    /// Who the design says you are waiting for. The server's name, or
    /// for one still named by its address, the first part of it:
    /// "box", not "box.tailnet.ts.net".
    var hostLabel: String {
        guard let host = rootURL.host, name == host else { return name }
        return host.split(separator: ".").first.map(String.init) ?? name
    }
}

// MARK: - Pieces

/// Someone else, as a circle: their initials on a color that follows
/// from their name, until people have photos of their own on a server.
struct PersonDot: View {
    let name: String
    var size: CGFloat = 40

    var body: some View {
        ColourDot(index: Identity.fallback(for: name), initials: ColourDot.initials(name), size: size)
    }
}

/// The small status pill: "Pending", "2 people waiting to join",
/// "Waiting for box". 12-point Manrope 480, 6 by 10 padding,
/// round, on the accent at 10% with accent words; green once connected,
/// pink when it went wrong.
struct StatusPill: View {
    enum Tone { case accent, success, danger }

    let text: String
    var tone: Tone = .accent

    init(_ text: String, tone: Tone = .accent) {
        self.text = text
        self.tone = tone
    }

    var body: some View {
        Text(text)
            .font(Token.sans(12, 480))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .background(background, in: Capsule())
    }

    private var foreground: Color {
        switch tone {
        case .accent: Token.accent
        case .success: Token.success
        case .danger: Token.danger
        }
    }

    private var background: Color {
        switch tone {
        case .accent: Token.accentWash
        case .success: Token.successBackground
        case .danger: Token.dangerWash
        }
    }
}

/// The three steps as a bar: done in the accent, the one under way in
/// a lighter accent, the rest pale.
struct JoinProgressBar: View {
    /// 1, 2 or 3: the step under way, or 3 when all are done.
    let step: Int
    var done = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1 ... 3, id: \.self) { part in
                Capsule()
                    .fill(fill(part))
                    .frame(height: 4)
            }
        }
        .accessibilityHidden(true)
    }

    private func fill(_ part: Int) -> Color {
        if done || part < step { return Token.accentFill }
        if part == step { return Token.accentFill.opacity(0.4) }
        return Token.border
    }
}

/// The three steps as a list: Request sent, the host reviews it, books
/// show up in Discover. A done step is a filled accent circle with a
/// check and an accent line down to the next; the current one an accent
/// ring with a dot; one still to come a grey ring and grey words.
struct JoinTracker: View {
    let host: String
    let askedAt: Date
    var admittedAt: Date?

    private enum StepState { case done, current, upcoming }

    var body: some View {
        let admitted = admittedAt != nil
        VStack(alignment: .leading, spacing: 0) {
            step("Request sent", detail: Self.time(askedAt), state: .done, last: false)
            step(
                admitted ? "\(host) let you in" : "\(host) reviews it",
                detail: admittedAt.map(Self.time) ?? "Waiting for them",
                state: admitted ? .done : .current,
                last: false
            )
            step(
                "Books show up in Discover",
                detail: admitted ? "Ready to browse" : nil,
                state: admitted ? .done : .upcoming,
                last: true
            )
        }
    }

    private func step(_ title: String, detail: String?, state: StepState, last: Bool) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                mark(state)
                if !last {
                    Rectangle()
                        .fill(state == .done ? Token.accentFill : Token.border)
                        .frame(width: 2)
                        .frame(minHeight: 22)
                }
            }
            .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .textStyle(.headline)
                    .foregroundStyle(state == .upcoming ? Token.textMuted : Token.text)
                if let detail {
                    Text(detail)
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                }
            }
            .padding(.top, 1)
            .padding(.bottom, last ? 0 : 16)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(state == .done ? "Done" : state == .current ? "Now" : "Still to come")
    }

    @ViewBuilder
    private func mark(_ state: StepState) -> some View {
        switch state {
        case .done:
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Token.onAccent)
                .frame(width: 22, height: 22)
                .background(Token.accentFill, in: Circle())
        case .current:
            Circle()
                .fill(Token.accentFill)
                .frame(width: 8, height: 8)
                .frame(width: 22, height: 22)
                .overlay { Circle().strokeBorder(Token.accentFill, lineWidth: 2) }
        case .upcoming:
            Circle()
                .strokeBorder(Token.rule, lineWidth: 2)
                .frame(width: 22, height: 22)
        }
    }

    /// "9:38 AM", or "Yesterday, 9:38 AM" for an older one.
    static func time(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        return date.formatted(.relative(presentation: .named)).capitalizedFirst
            + ", " + date.formatted(date: .omitted, time: .shortened)
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// The server, as a card: its icon on the accent tint, its name and
/// address, and where the request stands.
private struct JoinServerCard: View {
    let source: CatalogSource
    let pill: StatusPill

    var body: some View {
        HStack(spacing: 14) {
            Glyph(name: "icon-server", size: 20)
                .foregroundStyle(Token.accent)
                .frame(width: 40, height: 40)
                .background(Token.accentWash, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(source.name)
                    .textStyle(.headline)
                    .foregroundStyle(Token.text)
                    .lineLimit(1)
                Text(source.rootURL.host ?? source.rootURL.absoluteString)
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            pill
        }
        .padding(16)
        .overlay {
            RoundedRectangle(cornerRadius: Token.Radius.md)
                .strokeBorder(Token.border, lineWidth: Token.hairline)
        }
    }
}

// MARK: - The waiting screen

/// After Connect on a server that needs letting in: where the request
/// is, and what the host sees. Turns into "You're in" when they say yes.
struct JoinRequestPage: View {
    let requestID: String

    @Environment(LibraryStore.self) private var store
    @Environment(ClubStore.self) private var clubs
    @Environment(\.dismiss) private var dismiss
    @State private var browsing: CatalogSource?

    var body: some View {
        Group {
            if let request = store.accessRequests.first(where: { $0.id == requestID }) {
                waiting(request)
            } else if let admitted = store.admitted.first(where: { $0.id == requestID }) {
                approved(admitted)
            } else {
                ShelfPage(title: "Request") {
                    EmptyHint(title: "No request here", message: "It was canceled on this Mac.")
                }
            }
        }
        .navigationDestination(item: $browsing) { source in
            FeedView(source: source, url: source.rootURL, title: source.name)
        }
        // Checks back every few seconds, so a yes shows while you look.
        .task {
            while !Task.isCancelled {
                if store.accessRequests.contains(where: { $0.id == requestID && $0.status == .waiting }) {
                    _ = await AccessClient.checkWaiting(in: store)
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
        .onAppear { store.markAdmittedSeen(requestID) }
    }

    @ViewBuilder
    private func waiting(_ request: AccessRequest) -> some View {
        let host = request.source.hostLabel
        ShelfPage(title: request.status == .waiting ? "Waiting for \(host)" : "Not let in", spacing: 24) {
            JoinServerCard(
                source: request.source,
                pill: request.status == .waiting
                    ? StatusPill("Pending")
                    : StatusPill(request.status == .denied ? "Declined" : "Expired", tone: .danger)
            )

            switch request.status {
            case .waiting:
                JoinTracker(host: host, askedAt: request.askedAt)
                HStack(alignment: .top, spacing: 10) {
                    YouDot(index: Profile.color(in: clubs), name: Profile.name(in: clubs), size: 24)
                    Text("\(host) only sees your account name, \(request.source.username ?? "you"). Nothing from your other servers.")
                        .textStyle(.footnote)
                        .foregroundStyle(Token.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .background(Token.fill, in: RoundedRectangle(cornerRadius: Token.Radius.md))

                VStack(spacing: 4) {
                    Button("Back to Discover") { dismiss() }
                        .buttonStyle(.shelf(.primary))
                    TextLink("Cancel request", color: Token.danger) {
                        store.removeAccessRequest(request)
                        dismiss()
                    }
                }
            case .denied, .expired:
                Text(request.status == .denied
                     ? "\(host) said no this time. You can ask again later."
                     : "Nobody answered and the request expired. Forget it and ask again.")
                    .textStyle(.body)
                    .foregroundStyle(Token.text)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Forget request") {
                    store.removeAccessRequest(request)
                    dismiss()
                }
                .buttonStyle(.shelf(.danger))
            }
        }
    }

    private func approved(_ admitted: AdmittedRequest) -> some View {
        let host = admitted.source.hostLabel
        let source = store.sources.first { $0.id == admitted.source.id } ?? admitted.source
        return ShelfPage(title: "You’re in", spacing: 24) {
            JoinServerCard(source: source, pill: StatusPill("Connected", tone: .success))
            JoinTracker(host: host, askedAt: admitted.askedAt, admittedAt: admitted.admittedAt)
            VStack(spacing: 12) {
                Button("Browse \(host)’s library") { browsing = source }
                    .buttonStyle(.shelf(.primary))
                Button("Back to Discover") { dismiss() }
                    .buttonStyle(.shelf(.secondary))
            }
        }
    }
}

// MARK: - Discover, for the person asking

/// At the top of Discover while a request is open: a tinted card that
/// opens the waiting screen. When the host says yes it reads "You're
/// in" once, then goes.
struct JoinStatusCard: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        if let request = store.accessRequests.first(where: { $0.status == .waiting }) {
            card(
                id: request.id,
                icon: "clock",
                title: "Waiting for \(request.source.hostLabel)",
                detail: "\(request.source.name) · asked \(request.askedAt.formatted(.relative(presentation: .named)))",
                step: 2,
                done: false,
                stepLine: "Step 2 of 3 · \(request.source.hostLabel) reviews it"
            )
        } else if let admitted = store.admitted.last(where: { !$0.seen }) {
            card(
                id: admitted.id,
                icon: "checkmark",
                title: "You’re in",
                detail: "\(admitted.source.hostLabel) let you in to \(admitted.source.name)",
                step: 3,
                done: true,
                stepLine: "Step 3 of 3 · Books show up in Discover"
            )
            .onDisappear { store.markAdmittedSeen(admitted.id) }
        }
    }

    private func card(id: String, icon: String, title: String, detail: String, step: Int, done: Bool, stepLine: String) -> some View {
        NavigationLink {
            JoinRequestPage(requestID: id)
        } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Token.onAccent)
                    .frame(width: 40, height: 40)
                    .background(Token.accentFill, in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .textStyle(.headline)
                        .foregroundStyle(Token.text)
                    Text(detail)
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .lineLimit(1)
                    JoinProgressBar(step: step, done: done)
                        .padding(.top, 8)
                    Text(stepLine)
                        .font(Token.sans(12, 340))
                        .foregroundStyle(Token.textMuted)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Token.textMuted)
                    .padding(.top, 12)
            }
            .padding(16)
            .background(Token.activeFill, in: RoundedRectangle(cornerRadius: Token.Radius.md))
            .contentShape(RoundedRectangle(cornerRadius: Token.Radius.md))
        }
        .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.Radius.md)))
    }
}

/// Discover before there is any source but one has been asked for: the
/// way it is going, and what can be done meanwhile.
struct FirstSourceWaiting<Upload: View>: View {
    let request: AccessRequest
    let connectAnother: () -> Void
    @ViewBuilder var upload: Upload

    var body: some View {
        let host = request.source.hostLabel
        VStack(alignment: .leading, spacing: 24) {
            Text("You can add books from your Mac while you wait.")
                .textStyle(.callout)
                .foregroundStyle(Token.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    RoundGlyph(systemImage: "clock", style: .filled, size: 48)
                    Spacer()
                    StatusPill("Pending")
                }
                Text("Waiting for \(host)")
                    .textStyle(.section)
                    .foregroundStyle(Token.text)
                Text("Asked \(JoinTracker.time(request.askedAt).lowercasedTime). \(host)’s books show up here once they let you in.")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                JoinProgressBar(step: 2)
                    .padding(.vertical, 6)
                NavigationLink {
                    JoinRequestPage(requestID: request.id)
                } label: {
                    Text("View request")
                }
                .buttonStyle(.shelf(.secondary))
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay {
                RoundedRectangle(cornerRadius: Token.Radius.md)
                    .strokeBorder(Token.border, lineWidth: Token.hairline)
            }

            VStack(alignment: .leading, spacing: 12) {
                SectionLabel("While you wait")
                upload
            }

            TextLink("Connect a different server", action: connectAnother)
                .frame(maxWidth: .infinity)
        }
    }
}

private extension String {
    /// "9:38 AM" → "today at 9:38 AM"; anything else as it is.
    var lowercasedTime: String {
        first?.isNumber == true ? "today at " + self : prefix(1).lowercased() + dropFirst()
    }
}

// MARK: - Discover, for the host

/// The newest person asking to join a server this Mac runs, as a
/// tinted card at the top of Discover: who, which server and when, and
/// Decline or Let in right there. See all opens the People page.
struct HostRequestCard: View {
    let source: CatalogSource
    let waiting: [AccountsClient.Waiting]
    let changed: () async -> Void

    @State private var busy = false
    @State private var error: String?

    var body: some View {
        if let newest = waiting.max(by: { $0.createdAt < $1.createdAt }) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    PersonDot(name: newest.name, size: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(newest.name) wants to join \(source.name)")
                            .textStyle(.headline)
                            .foregroundStyle(Token.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Asked \(newest.askedAt.formatted(.relative(presentation: .named)))")
                            .textStyle(.subhead)
                            .foregroundStyle(Token.textMuted)
                        Text("They’d get read-only access.")
                            .textStyle(.subhead)
                            .foregroundStyle(Token.textMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let error {
                    Text(error)
                        .textStyle(.footnote)
                        .foregroundStyle(Token.danger)
                }
                HStack(spacing: 8) {
                    NavigationLink {
                        PeoplePage(source: source)
                    } label: {
                        Text("See all · \(waiting.count)")
                            .font(Token.sans(14, 480))
                            .underline()
                            .foregroundStyle(Token.accent)
                            .frame(minHeight: Token.touchTarget)
                    }
                    .buttonStyle(.icon)
                    Spacer(minLength: 8)
                    Button("Decline") { decide(newest, approve: false) }
                        .buttonStyle(.shelf(.secondary, fullWidth: false, height: 36, fontSize: 14, padding: 16))
                    Button("Let in") { decide(newest, approve: true) }
                        .buttonStyle(.shelf(.primary, fullWidth: false, height: 36, fontSize: 14, padding: 16))
                }
                .disabled(busy)
            }
            .padding(16)
            .background(Token.activeFill, in: RoundedRectangle(cornerRadius: Token.Radius.md))
        }
    }

    private func decide(_ waiting: AccountsClient.Waiting, approve: Bool) {
        busy = true
        Task {
            defer { busy = false }
            let client = AccountsClient(source: source)
            do {
                if approve {
                    try await client.approve(waiting.id)
                } else {
                    try await client.deny(waiting.id)
                }
                error = nil
                await changed()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// Who is asking to join the servers this Mac runs, for Discover's
/// card: asked on the way in and every half minute while it is open.
@MainActor @Observable
final class HostRequests {
    struct Asking: Identifiable {
        let source: CatalogSource
        let waiting: [AccountsClient.Waiting]
        var id: UUID { source.id }
    }

    private(set) var asking: [Asking] = []

    func refresh(_ sources: [CatalogSource]) async {
        var found: [Asking] = []
        for source in sources {
            let client = AccountsClient(source: source)
            guard let me = await client.me(), me.isAdmin, (me.waiting ?? 0) > 0,
                  let waiting = try? await client.waiting(), !waiting.isEmpty
            else { continue }
            found.append(Asking(source: source, waiting: waiting))
        }
        asking = found
    }
}
