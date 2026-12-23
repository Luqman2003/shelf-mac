import PhotosUI
import SwiftUI
import UIKit

// MARK: - Members

/// "Members · 5": everyone in the group, each with what you can do
/// about them, and for the host the invite code and what members have
/// reported.
///
/// Blocking is this Mac's own business: the member is not told, the
/// host does not know, and it rides along in the profile backup.
struct GroupMembersView: View {
    let membership: Membership
    @Binding var state: GroupState?

    @Environment(ClubStore.self) private var clubs

    @State private var invite: GroupInvite?
    @State private var copied = false
    @State private var minting = false
    @State private var removing: ClubMember?
    @State private var reporting: ClubMember?
    @State private var reports: [GroupReport] = []
    @State private var notice: String?
    @State private var error: String?

    private var isHost: Bool { state?.isHost ?? membership.isOwner }
    private var members: [ClubMember] { state?.members ?? clubs.members[membership.id] ?? [] }
    private var groupName: String { state?.club.name ?? membership.clubName }
    private var hostName: String { members.first(where: \.isOwner)?.displayName ?? "the host" }
    private var forgets: Bool { state?.forgetsLeavers ?? false }
    private var retires: Bool { state?.retiresInvites ?? false }
    private var canReport: Bool { state?.features?.reports == true }

    var body: some View {
        ShelfPage(title: "Members · \(members.count)", spacing: 20) {
            if let error {
                Notice(text: error)
            }
            if let notice {
                Notice(text: notice, systemImage: "checkmark.circle")
            }
            if isHost {
                inviteRow
            }
            if !reports.isEmpty {
                reportsSection
            }

            VStack(spacing: 0) {
                ForEach(members) { person in row(person) }
            }

            // The host is told when they remove someone (the dialog
            // says it); members are told here, once.
            if !isHost {
                Text(forgets
                     ? "If someone leaves or is removed, their comments in this group are removed too."
                     : "If someone leaves or is removed, their comments stay, shown as from someone who left.")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { invite = clubs.invite(for: membership.id) }
        .task { await loadReports() }
        .menuCommand(.refresh) { Task { await refresh() } }
        .shelfDialog(item: $removing) { person in
            DialogText(
                title: "Remove \(person.displayName) from \(groupName)?",
                message: (forgets
                    ? "All of \(person.displayName)’s comments in this group will be permanently deleted."
                    : "Their comments stay, shown as from someone who left.")
                    + (retires
                    ? " They’ll need a new invite code to rejoin."
                    : " Their old invite code still works until it runs out.")
            )
            DialogButtons(confirm: "Remove", destructive: true) { Task { await remove(person) } }
        }
        .shelfDialog(item: $reporting) { person in
            ReportDialog(name: person.displayName, host: hostName) { note in
                Task { await report(person, note: note) }
            }
        }
    }

    // MARK: The code

    /// The code people join with. The server keeps only a hash of it,
    /// so it can be shown again only on the device that made it.
    private var inviteRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Invite code")
            HStack(spacing: 14) {
                if let invite, !invite.isExpired {
                    Text(invite.code)
                        .font(Token.sans(19, 540))
                        .tracking(4)
                        .foregroundStyle(Token.text)
                        .textSelection(.enabled)
                        .accessibilityLabel(invite.code.map(String.init).joined(separator: " "))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HeaderPill(copied ? "Copied" : "Copy code", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        UIPasteboard.general.string = invite.code
                        copied = true
                    }
                    // Joining needs the server's address as well as the
                    // code, which a copied code alone does not carry.
                    ShareLink(item: invite.message(group: groupName, host: membership.host)) {
                        RoundGlyph(systemImage: "square.and.arrow.up", size: 36).contentShape(Circle())
                    }
                    .buttonStyle(.drawn(in: Circle()))
                    .help("Share the invite")
                    .accessibilityLabel("Share the invite")
                } else {
                    Text(invite == nil ? "Make one to invite people." : "The last code has expired.")
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HeaderPill(minting ? "Making…" : "Make code") { Task { await mint() } }
                        .disabled(minting)
                }
            }
        }
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) { Hairline() }
    }

    // MARK: Reports

    private var reportsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel("Reports · \(reports.count)")
                .padding(.bottom, 4)
            ForEach(reports) { report in
                HStack(alignment: .top, spacing: 14) {
                    ColourDot(face(of: report.member), size: 32)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(report.member.displayName)
                            .textStyle(.headline)
                            .foregroundStyle(Token.text)
                        Text("Reported by \(report.reportedBy) · \(Date(timeIntervalSince1970: report.createdAt / 1000).formatted(.relative(presentation: .named)))")
                            .textStyle(.subhead)
                            .foregroundStyle(Token.textMuted)
                        if !report.note.isEmpty {
                            Text(report.note)
                                .textStyle(.body)
                                .foregroundStyle(Token.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let words = report.comment?.body, !words.isEmpty {
                            Text("“\(words)”")
                                .font(Token.serifFont(15))
                                .foregroundStyle(Token.textMuted)
                                .lineLimit(4)
                        }
                        HeaderPill("Dismiss") { Task { await dismissReport(report) } }
                            .padding(.vertical, -4)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 14)
                .overlay(alignment: .bottom) { Hairline() }
            }
        }
    }

    /// A report names its member without their photo; the list has it.
    private func face(of person: GroupReport.Person) -> Face {
        if let member = members.first(where: { $0.memberID == person.id }) {
            return clubs.face(member, in: membership, initials: false)
        }
        return Face(index: person.color ?? Identity.fallback(for: person.displayName))
    }

    // MARK: Rows

    private func row(_ person: ClubMember) -> some View {
        HStack(spacing: 14) {
            ColourDot(clubs.face(person, in: membership, initials: false), size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(person.isYou ? "\(person.displayName) (you)" : person.displayName)
                    .textStyle(.headline)
                    .foregroundStyle(Token.text)
                    .lineLimit(1)
                Text(detail(person))
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .lineLimit(1)
                    .help(detail(person))
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !person.isYou, let id = person.memberID {
                DropdownMenuButton(title: "More for \(person.displayName)", actions: actions(for: person, id: id))
            }
        }
        .frame(minHeight: 64)
        .overlay(alignment: .bottom) { Hairline() }
        .accessibilityElement(children: .contain)
    }

    /// "Host", or "Member · reading Pride and Prejudice", with how this
    /// Mac shows their comments when that is not as usual. That comes
    /// before the book, so a long title cannot cut it off.
    private func detail(_ person: ClubMember) -> String {
        var parts = [person.isOwner ? "Host" : "Member"]
        if let id = person.memberID {
            if clubs.only[membership.id] == id {
                parts.append("Only theirs shown")
            } else if clubs.isBlocked(id, in: membership.id) {
                parts.append("Blocked")
            }
            if let book = (state?.books ?? []).first(where: { $0.readers.contains { $0.memberId == id } }) {
                parts.append("reading \(book.title)")
            }
        }
        return parts.joined(separator: " · ")
    }

    private func actions(for person: ClubMember, id: String) -> [DropdownAction] {
        let blocked = clubs.isBlocked(id, in: membership.id)
        let alone = clubs.only[membership.id] == id
        var list = [
            DropdownAction(label: alone ? "Show everyone’s comments" : "Show their comments only") {
                clubs.setOnly(alone ? nil : id, in: membership.id)
            },
            DropdownAction(label: blocked ? "Unblock" : "Block", destructive: !blocked) {
                clubs.setBlocked(!blocked, memberID: id, in: membership.id)
            },
        ]
        // A report goes to the host, so the host has no one to tell,
        // and there is no telling the host about themselves.
        if canReport, !isHost, !person.isOwner {
            list.append(DropdownAction(label: "Report", destructive: true) { reporting = person })
        }
        if isHost {
            list.append(DropdownAction(label: "Remove from group", destructive: true) { removing = person })
        }
        return list
    }

    // MARK: Doing things

    private func refresh() async {
        do {
            state = try await clubs.refresh(membership)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        await loadReports()
    }

    private func mint() async {
        minting = true
        defer { minting = false }
        do {
            let new = try await ClubClient(host: membership.host).invite(clubID: membership.clubID, token: membership.token)
            clubs.remember(new, for: membership.id)
            invite = new
            copied = false
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func remove(_ person: ClubMember) async {
        guard let id = person.memberID else { return }
        do {
            try await ClubClient(host: membership.host).removeMember(clubID: membership.clubID, memberID: id, token: membership.token)
            if retires {
                // The server took every code with them; showing the old
                // one would hand out a code that no longer works.
                clubs.forgetInvite(for: membership.id)
                invite = nil
                copied = false
            }
            state = try await clubs.refresh(membership)
            reports.removeAll { $0.member.id == id }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func report(_ person: ClubMember, note: String) async {
        guard let id = person.memberID else { return }
        do {
            try await ClubClient(host: membership.host).report(clubID: membership.clubID, token: membership.token, memberID: id, note: note)
            notice = "Sent to \(hostName). Only they can see it."
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func loadReports() async {
        guard isHost, canReport else { return }
        reports = (try? await ClubClient(host: membership.host).reports(clubID: membership.clubID, token: membership.token)) ?? []
    }

    private func dismissReport(_ report: GroupReport) async {
        do {
            try await ClubClient(host: membership.host).dismissReport(report.id, token: membership.token)
            reports.removeAll { $0.id == report.id }
            // The badge on the group's Members button counts these.
            if let new = try? await clubs.refresh(membership) { state = new }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

extension GroupInvite {
    var isExpired: Bool { expiry.map { $0 < .now } ?? false }

    /// What Share sends: the group, the host's server and the code,
    /// which is everything the join screen asks for.
    func message(group: String, host: URL) -> String {
        "Join \(group) on Shelf.\nHost’s server: \(host.typedAddress)\nInvite code: \(code)"
    }
}

/// "Report Sam?": what to tell the host, and why. The host reads it
/// under Members and decides; nothing happens on its own.
struct ReportDialog: View {
    let name: String
    let host: String
    let send: (String) -> Void

    enum Reason: String, CaseIterable {
        case spoilers = "Spoilers"
        case unkind = "Unkind or hurtful"
        case spam = "Spam or ads"
        case other = "Something else"
    }

    @State private var reason: Reason?
    @State private var note = ""

    var body: some View {
        DialogText(
            title: "Report \(name)?",
            message: "Only \(host) sees this, and decides what to do. \(name) won’t know who reported them."
        )
        VStack(spacing: 0) {
            ForEach(Reason.allCases, id: \.self) { option in
                Button { reason = option } label: {
                    HStack(spacing: 12) {
                        RadioMark(on: reason == option)
                        Text(option.rawValue)
                            .textStyle(.body)
                            .foregroundStyle(Token.text)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: Token.touchTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.row)
                .accessibilityAddTraits(reason == option ? [.isSelected] : [])
            }
        }
        TextField("Note", text: $note, prompt: .prompt("Add a note (optional)"), axis: .vertical)
            .textFieldStyle(.plain)
            .lineLimit(1...4)
            .font(Token.sans(16, 340))
            .foregroundStyle(Token.text)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .fieldBackground()
            .cardHoldsInput(reason != nil || !note.isEmpty)
        DialogButtons(confirm: "Report", destructive: true, enabled: reason != nil) {
            guard let reason else { return }
            let words = note.trimmingCharacters(in: .whitespacesAndNewlines)
            send(words.isEmpty ? reason.rawValue : "\(reason.rawValue): \(words)")
        }
    }
}

// MARK: - Settings

/// "Group settings": for the host, the group's name, code and rules;
/// for everyone, how you appear in it. Leaving, or for the host
/// disbanding, sits at the foot.
struct GroupSettingsView: View {
    let membership: Membership
    @Binding var state: GroupState?

    @Environment(ClubStore.self) private var clubs
    @Environment(LibraryStore.self) private var library

    @State private var invite: GroupInvite?
    @State private var minting = false
    @State private var renamingGroup = false
    @State private var renamingYou = false
    @State private var pickingPhoto = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var pickingGroupPhoto = false
    @State private var pickedGroupPhoto: PhotosPickerItem?
    @State private var leaving: Membership?
    @State private var error: String?
    @State private var saving = false

    private var isHost: Bool { state?.isHost ?? membership.isOwner }
    private var groupName: String { state?.club.name ?? membership.clubName }
    private var memberCount: Int { state?.members.count ?? clubs.members[membership.id]?.count ?? 0 }
    private var forgets: Bool { state?.forgetsLeavers ?? false }
    private var yourName: String { state?.you?.displayName ?? membership.displayName }
    private var yourColour: Int { state?.you?.color ?? Identity.fallback(for: yourName) }
    private var renamesLeft: Int { state?.you?.renamesLeft ?? 0 }

    /// The server by the name this Mac knows it by, else its address.
    private var server: String {
        library.sources.first { $0.origin.flatMap(URL.init(string:))?.host == membership.host.host }?.name
            ?? membership.host.host ?? membership.host.absoluteString
    }

    var body: some View {
        ShelfPage(title: "Group settings", spacing: 28) {
            identity

            if let error {
                Notice(text: error)
            }

            if isHost, let club = state?.club {
                PageSection(title: "Group") {
                    SettingRow(title: "Name", value: club.name) {
                        renamingGroup = true
                    }
                    if takesPhotos {
                        PhotoRow(face: current.face, actions: groupPhotoActions)
                    }
                    inviteRow
                    ToggleRow(
                        title: "Show who suggested",
                        detail: "Off keeps suggestions anonymous",
                        isOn: Binding(
                            get: { club.showSuggester ?? true },
                            set: { value in save { try await $0.updateGroup(clubID: membership.clubID, token: membership.token, showSuggester: value) } }
                        )
                    )
                    DropdownRow(
                        title: "Books at once",
                        selection: Binding(
                            get: { club.booksAtOnce ?? 2 },
                            set: { value in save { try await $0.updateGroup(clubID: membership.clubID, token: membership.token, booksAtOnce: value) } }
                        ),
                        options: [(0, "Unlimited"), (1, "1"), (2, "2"), (3, "3"), (4, "4"), (5, "5")]
                    )
                    DropdownRow(
                        title: "Suggestions expire",
                        selection: Binding(
                            get: { club.suggestDays ?? 7 },
                            set: { value in save { try await $0.updateGroup(clubID: membership.clubID, token: membership.token, suggestDays: value) } }
                        ),
                        options: [(3, "3 days"), (7, "7 days"), (14, "14 days"), (30, "30 days"), (0, "Never")]
                    )
                }
            }

            if let you = state?.you {
                PageSection(title: "You") {
                    if takesPhotos {
                        PhotoRow(face: clubs.yourFace(in: membership, initials: true), actions: yourPhotoActions)
                    } else {
                        // An older server can't show the others a photo,
                        // so this is the one on this Mac.
                        SettingRow(title: "Photo", detail: "Only you see it here") {
                            pickingPhoto = true
                        } trailing: {
                            ColourDot(index: yourColour, initials: ColourDot.initials(yourName), size: 24, isYou: true)
                        }
                    }
                    SettingRow(
                        title: "Name",
                        detail: renamesLeft > 0 ? "\(renamesLeft) of 3 name changes left" : "No name changes left",
                        value: you.displayName
                    ) {
                        renamingYou = true
                    }
                    .disabled(renamesLeft <= 0)
                    ToggleRow(
                        title: "Read along automatically",
                        detail: "Join new group books without asking",
                        isOn: Binding(
                            get: { you.autoJoin },
                            set: { value in save { try await $0.updateMe(clubID: membership.clubID, token: membership.token, autoJoin: value) } }
                        )
                    )
                }
            }

            VStack(spacing: 10) {
                if isHost {
                    Button("Disband group") { leaving = membership }
                        .buttonStyle(.shelf(.danger))
                    Text("Deletes the group and all of its comments for everyone.")
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .multilineTextAlignment(.center)
                } else {
                    Button("Leave group") { leaving = membership }
                        .buttonStyle(.shelf(.danger))
                    Text(forgets
                         ? "Your comments in this group are removed for everyone."
                         : "Your comments stay, shown as from someone who left.")
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .disabled(saving)
        }
        .onAppear { invite = clubs.invite(for: membership.id) }
        .photosPicker(isPresented: $pickingPhoto, selection: $pickedPhoto, matching: .images)
        .movesAndScales($pickedPhoto) { image in
            if takesPhotos { setYourPhoto(image, usesProfile: false) } else { ProfilePhoto.shared.set(image) }
        }
        .photosPicker(isPresented: $pickingGroupPhoto, selection: $pickedGroupPhoto, matching: .images)
        .movesAndScales($pickedGroupPhoto) { image in setGroupPhoto(image) }
        .shelfDialog(isPresented: $renamingGroup) {
            NameDialog(
                title: "Rename the group?", message: "Everyone in \(groupName) sees the new name.",
                name: groupName, prompt: "Group name", confirm: "Rename"
            ) { name in
                save { try await $0.updateGroup(clubID: membership.clubID, token: membership.token, name: Self.fitted(name)) }
            }
        }
        .shelfDialog(isPresented: $renamingYou) {
            NameDialog(
                title: "Change your name here?",
                message: renamesLeft == 1
                    ? "This uses your last name change in \(groupName)."
                    : "This uses 1 of your \(renamesLeft) name changes left in \(groupName).",
                name: yourName, prompt: "Your name in this group", confirm: "Change"
            ) { name in
                save { try await $0.updateMe(clubID: membership.clubID, token: membership.token, displayName: Self.fitted(name)) }
            }
        }
        .leaveDialog($leaving) { error = $0 }
    }

    // MARK: Photos

    private var takesPhotos: Bool { state?.features?.photos == true }
    /// The membership as the store has it, with the newest photo.
    private var current: Membership { clubs.memberships.first { $0.id == membership.id } ?? membership }

    private var groupPhotoActions: [DropdownAction] {
        var list = [DropdownAction(label: "Choose a photo") { pickingGroupPhoto = true }]
        if current.photo != nil {
            list.append(DropdownAction(label: "Remove photo", destructive: true) { setGroupPhoto(nil) })
        }
        return list
    }

    /// A photo is never sent to a group without being chosen for it, so
    /// the one on your profile is an offer here, not a default.
    private var yourPhotoActions: [DropdownAction] {
        var list: [DropdownAction] = []
        if let image = ProfilePhoto.shared.image, current.usesProfile != true || state?.you?.photo == nil {
            list.append(DropdownAction(label: "Use my profile photo") { setYourPhoto(image, usesProfile: true) })
        }
        list.append(DropdownAction(label: "Choose a photo") { pickingPhoto = true })
        if state?.you?.photo != nil {
            list.append(DropdownAction(label: "Remove photo", destructive: true) { setYourPhoto(nil, usesProfile: false) })
        }
        return list
    }

    private func setYourPhoto(_ image: UIImage?, usesProfile: Bool) {
        send {
            let new = try await clubs.setYourPhoto(image, in: membership)
            clubs.setUsesProfile(usesProfile, in: membership.id)
            return new
        }
    }

    private func setGroupPhoto(_ image: UIImage?) {
        send { try await clubs.setGroupPhoto(image, in: membership) }
    }

    private func send(_ call: @escaping () async throws -> GroupState) {
        saving = true
        Task {
            do {
                state = try await call()
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
            saving = false
        }
    }

    private var identity: some View {
        VStack(spacing: 10) {
            ColourDot(current.face, size: 64)
            Text(groupName)
                .font(Token.sans(21, 540))
                .tracking(-0.14)
                .foregroundStyle(Token.text)
                .multilineTextAlignment(.center)
            Text("\(memberCount == 1 ? "1 member" : "\(memberCount) members") · on \(server)")
                .textStyle(.subhead)
                .foregroundStyle(Token.textMuted)
        }
        .frame(maxWidth: .infinity)
    }

    /// The code, when this Mac made it, and "New code", which retires
    /// every earlier one.
    private var inviteRow: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Invite code")
                    .textStyle(.body)
                    .foregroundStyle(Token.text)
                Text(inviteLine)
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HeaderPill(minting ? "Making…" : "New code") { Task { await mint() } }
                .disabled(minting)
                .accessibilityHint("Earlier codes stop working")
        }
        .padding(.vertical, 6)
        .frame(minHeight: 64)
        .overlay(alignment: .bottom) { Hairline() }
    }

    /// "LNT4K9 · expires in 6 days".
    private var inviteLine: String {
        guard let invite else { return "Make one to invite people" }
        guard let expiry = invite.expiry else { return invite.code }
        if invite.isExpired { return "\(invite.code) · expired" }
        let days = Int((expiry.timeIntervalSinceNow / 86_400).rounded(.up))
        return "\(invite.code) · \(days <= 1 ? "expires today" : "expires in \(days) days")"
    }

    /// As long as the server takes a name.
    private static func fitted(_ name: String) -> String { String(name.prefix(40)) }

    private func mint() async {
        minting = true
        defer { minting = false }
        do {
            let new = try await ClubClient(host: membership.host).invite(clubID: membership.clubID, token: membership.token, replace: true)
            clubs.remember(new, for: membership.id)
            invite = new
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save(_ call: @escaping (ClubClient) async throws -> GroupState) {
        saving = true
        Task {
            do {
                let new = try await call(ClubClient(host: membership.host))
                state = new
                clubs.apply(new, to: membership.id)
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
            saving = false
        }
    }
}

extension View {
    /// Asks before leaving a group, or for its host, before disbanding
    /// it. The Groups list sees the membership go and pops back to
    /// itself, past whatever was open.
    func leaveDialog(_ leaving: Binding<Membership?>, failed: @escaping (String) -> Void) -> some View {
        modifier(LeaveDialog(leaving: leaving, failed: failed))
    }
}

private struct LeaveDialog: ViewModifier {
    @Binding var leaving: Membership?
    let failed: (String) -> Void
    @Environment(ClubStore.self) private var clubs

    func body(content: Content) -> some View {
        content.shelfDialog(item: $leaving) { membership in
            let members = clubs.members[membership.id]?.count ?? 0
            let forgets = clubs.features[membership.id]?.leaversForgotten == true
            if membership.isOwner {
                DialogText(
                    title: "Disband \(membership.clubName)?",
                    message: "The group and every comment in it are deleted for \(members <= 1 ? "you" : "all \(members) members"). This can’t be undone."
                )
            } else {
                DialogText(
                    title: "Leave \(membership.clubName)?",
                    message: forgets
                        ? "Your comments in this group are removed for everyone. Your books stay in your library."
                        : "Your comments stay, shown as from someone who left. Your books stay in your library."
                )
            }
            DialogButtons(confirm: membership.isOwner ? "Disband" : "Leave", destructive: true) {
                Task {
                    do { try await clubs.quit(membership) } catch { failed(error.localizedDescription) }
                }
            }
        }
    }
}

/// "Photo", with the small circle as it is now; clicking it lists what
/// can be done with it.
private struct PhotoRow: View {
    let face: Face
    let actions: [DropdownAction]

    var body: some View {
        DropdownMenuButton(title: "Photo", actions: actions, isRow: true) {
            HStack(spacing: 14) {
                Text("Photo")
                    .textStyle(.body)
                    .foregroundStyle(Token.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ColourDot(face, size: 24)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Token.textMuted)
            }
            .frame(minHeight: 56)
            .overlay(alignment: .bottom) { Hairline() }
        }
    }
}

/// A settings row that opens something: a name, an optional line under
/// it, the value at the end and a chevron.
private struct SettingRow<Trailing: View>: View {
    let title: String
    var detail: String?
    var value: String?
    let action: () -> Void
    @ViewBuilder var trailing: Trailing

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .textStyle(.body)
                        .foregroundStyle(Token.text)
                    if let detail {
                        Text(detail)
                            .textStyle(.subhead)
                            .foregroundStyle(Token.textMuted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing
                if let value {
                    Text(value)
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .lineLimit(1)
                        .help(value)
                }
                if isEnabled {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Token.textMuted)
                }
            }
            .padding(.vertical, detail == nil ? 0 : 8)
            .frame(minHeight: detail == nil ? 56 : 64)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { Hairline() }
        }
        .buttonStyle(.row)
    }
}

extension SettingRow where Trailing == EmptyView {
    init(title: String, detail: String? = nil, value: String? = nil, action: @escaping () -> Void) {
        self.init(title: title, detail: detail, value: value, action: action) { EmptyView() }
    }
}

// MARK: - Suggest

/// "Suggest a book": a book from your shelf for the group's. Only one
/// whose edition is known can go: that is what lets everyone open the
/// same text and see comments in the same places.
struct ProposeBookSheet: View {
    let membership: Membership
    /// Refs already on the group's shelf, shown as such.
    let inGroup: Set<String>
    /// Set when the group already reads as many books as it allows.
    var full: Int?

    @Environment(LibraryStore.self) private var library
    @Environment(ClubStore.self) private var clubs
    @FocusState private var isSearching: Bool

    @State private var query = ""
    @State private var filter = Filter.all
    @State private var sending: Work.ID?
    @State private var suggested: Set<String> = []
    /// The last suggestion nobody can get from a source.
    @State private var fileToSend: String?
    @State private var error: String?

    enum Filter: String, CaseIterable {
        case all = "All", unread = "Unread", reading = "Reading"
    }

    /// One row per title: a series shows once, by its latest chapter.
    private var candidates: [Work] {
        var seen = Set<String>()
        return library.recent.filter { work in
            guard let ref = work.sourceRef else { return false }
            guard seen.insert(work.seriesTitle ?? ref).inserted else { return false }
            switch filter {
            case .all: break
            case .unread: guard progress(of: work) == 0 else { return false }
            case .reading: guard progress(of: work) > 0, progress(of: work) < 0.99 else { return false }
            }
            guard !query.isEmpty else { return true }
            return (work.seriesTitle ?? work.title).localizedCaseInsensitiveContains(query)
                || (work.author ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        SheetPage(title: "Suggest a book") {
            SearchField(prompt: "Search your library", text: $query, focus: $isSearching, maxWidth: .infinity)
                .onAppear { isSearching = true }

            HStack(spacing: 8) {
                ForEach(Filter.allCases, id: \.self) { option in
                    Pill(title: option.rawValue, selected: filter == option) { filter = option }
                }
            }

            if let full {
                Notice(text: "Your group already has \(full == 1 ? "a book" : "\(full) books") open. Finish \(full == 1 ? "it" : "one") to make room.")
            }
            if let error {
                Notice(text: error)
            }
            if fileToSend != nil {
                Notice(text: "Shelf won’t send your file to the group. Anyone who already has the same file can read along.")
            }

            LazyVStack(spacing: 0) {
                if candidates.isEmpty {
                    Text(emptyText)
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(candidates) { row($0) }
            }
            // The card keeps its height while the list is narrowed.
            .frame(minHeight: 340, alignment: .top)
        }
        .frame(maxHeight: 560)
    }

    private var emptyText: String {
        if !query.isEmpty { return "Nothing in your library matches." }
        switch filter {
        case .unread: return "No unread books to suggest."
        case .reading: return "No books you’re reading can be suggested."
        case .all: return "No books to suggest yet. Add one from Discover or from your Mac."
        }
    }

    private func row(_ work: Work) -> some View {
        let ref = work.sourceRef ?? ""
        let title = work.seriesTitle ?? work.title
        return HStack(spacing: 14) {
            CoverTile(title: title, kindLabel: work.kind.label, author: work.author, artworkURL: work.displayCoverURL, seed: coverSeed(title))
                .frame(width: 36, height: 54)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .textStyle(.headline)
                    .foregroundStyle(Token.text)
                    .lineLimit(2)
                if let author = work.author, !author.isEmpty {
                    Text(author)
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .lineLimit(1)
                }
                Text(status(work))
                    .font(Token.sans(12, 340))
                    .foregroundStyle(Token.text)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if sending == work.id {
                ProgressView()
            } else if suggested.contains(ref) {
                Text("Suggested")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
            } else if inGroup.contains(ref) {
                Text("In group")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
            } else {
                HeaderPill("Suggest") { Task { await suggest(work) } }
                    .disabled(sending != nil || full != nil)
            }
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Hairline() }
    }

    /// A series is one row standing for all its chapters, and finishing
    /// the first of them is not finishing it.
    private func progress(of work: Work) -> Double {
        work.sourceRef.flatMap { ProfileTitle.forSourceRef($0, in: library) }?.progress ?? work.progress
    }

    /// "Reading 42% · home-nas".
    private func status(_ work: Work) -> String {
        let progress = progress(of: work)
        let state = progress >= 0.99 ? "Finished"
            : progress > 0 ? "Reading \(Int((progress * 100).rounded()))%"
            : "Unread"
        guard let url = work.acquisitionURL ?? work.streamTemplate.flatMap(URL.init(string:)),
              let source = library.source(matching: url)
        else { return work.acquisitionURL == nil && work.fileURL != nil ? "\(state) · Your file" : state }
        return "\(state) · \(source.name)"
    }

    private func suggest(_ work: Work) async {
        sending = work.id
        defer { sending = nil }
        do {
            _ = try await ClubClient(host: membership.host).suggest(clubID: membership.clubID, token: membership.token, work: work)
            if let ref = work.sourceRef {
                suggested.insert(ref)
                fileToSend = SourceRef.isFingerprint(ref) && work.acquisitionURL == nil ? work.title : nil
            }
            error = nil
            _ = try? await clubs.refresh(membership)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
