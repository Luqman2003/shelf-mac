import PhotosUI
import SwiftUI
import UIKit

// The steps for joining and starting a group, as the Final draws them:
// whole pages with no sidebar, a round back button and "Join a group ·
// 1 of 2" in the header, one question per screen, and the one button under
// it.

/// Settings › Groups' "Pick a name when I join". Asked anyway of
/// someone with no name yet, or they would join as "Reader".
@MainActor private func asksName(_ pickName: Bool, _ clubs: ClubStore) -> Bool {
    pickName || Profile.name(in: clubs).isEmpty
}

/// The name "Use my profile" joins with. Shown before joining too, so
/// someone with no name yet isn't offered a blank one.
@MainActor private func profileName(_ clubs: ClubStore, unset: String) -> String {
    let name = Profile.name(in: clubs)
    return name.isEmpty ? unset : name
}

/// "How should the group see you?": your profile as it is, or a name and
/// photo for this group alone, which the next step asks for.
private struct IdentityChoice: View {
    @Binding var different: Bool
    let profileName: String
    let profileColor: Int
    /// Whether the group's server keeps photos; nothing here may promise
    /// one otherwise.
    let photos: Bool

    var body: some View {
        VStack(spacing: 12) {
            option(
                isOn: !different,
                title: "Use my profile",
                detail: photos && ProfilePhoto.shared.image != nil
                    ? "\(profileName), with your profile photo." : "\(profileName), as on your profile."
            ) {
                ColourDot(index: profileColor, initials: ColourDot.initials(profileName), size: 40, isYou: photos)
                    .selectionRing(!different, gap: 2)
            } select: { different = false }
            option(
                isOn: different,
                title: "Use something different",
                detail: photos ? "A name and photo just for this group." : "A name just for this group."
            ) {
                Image(systemName: "person.badge.plus")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(different ? Token.onAccent : Token.accent)
                    .frame(width: 40, height: 40)
                    .background(different ? Token.accentFill : Token.accentWash, in: Circle())
            } select: { different = true }
        }
    }

    private func option<Mark: View>(
        isOn: Bool, title: String, detail: String,
        @ViewBuilder mark: () -> Mark, select: @escaping () -> Void
    ) -> some View {
        ChoiceCard(isOn: isOn, choose: select) {
            HStack(spacing: 14) {
                mark()
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .textStyle(.headline)
                        .foregroundStyle(Token.text)
                    Text(detail)
                        .font(Token.sans(13, 340))
                        .foregroundStyle(Token.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 14)
        }
    }
}

/// "Your group profile": the name and photo one group sees, laid out
/// like first launch's "Make it yours".
private struct GroupProfileStep: View {
    let step: String
    let group: String
    let button: String
    @Binding var name: String
    @Binding var photo: UIImage?
    let photos: Bool
    let busy: Bool
    let error: String?
    let next: () -> Void

    @State private var picking = false
    @State private var picked: PhotosPickerItem?

    var body: some View {
        FlowStep(step: step, button: button, enabled: !name.trimmed.isEmpty, busy: busy, spacing: 0, next: next) {
            StepTitle(
                title: "Your group profile",
                message: photos
                    ? "A name and photo just for this group. Your usual profile stays the same everywhere else."
                    : "A name just for this group. Your usual profile stays the same everywhere else.",
                centered: true,
                spacing: 10
            )
            .padding(.top, 24)

            if photos {
                VStack(spacing: 8) {
                    CameraAvatar(label: photo == nil ? "No photo yet" : "Your photo for this group") { picking = true } face: {
                        PhotoCircle(image: photo, size: 96) {
                            Image(systemName: "person")
                                .font(.system(size: 34, weight: .light))
                                .foregroundStyle(Token.textMuted)
                                .frame(width: 96, height: 96)
                                .background(Token.fill, in: Circle())
                        }
                    }
                    HeaderPill(photo == nil ? "Choose photo" : "Change photo") { picking = true }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 30)
            }

            LabeledField(label: "Name") {
                TextField("Name", text: $name, prompt: .prompt("Name for this group"))
                    .focusedOnAppear()
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
            }
            .padding(.top, 28)

            if let error {
                Notice(text: error)
                    .padding(.top, 20)
            }
        } foot: {
            TipCard(
                icon: "eye", title: "Only \(group) sees this",
                message: photos ? "Your other groups still see your usual name and photo." : "Your other groups still see your usual name."
            )
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .photosPicker(isPresented: $picking, selection: $picked, matching: .images)
        .movesAndScales($picked) { photo = $0 }
    }
}

/// What nobody may post, agreed to before joining or starting a group.
/// App Review looks for this in an app where people write to each other.
private struct PostingRules: View {
    @Binding var agreed: Bool
    /// The host is told what falls to them, a member who to tell.
    var hosting = false

    var body: some View {
        Agreement(
            icon: "hand.raised",
            title: "Posting rules",
            paragraphs: [
                "No harassment, hate or threats. No sexual content, no intimate images of anyone, real or AI-made, and nothing illegal.",
                hosting
                    ? "Members’ reports come to you. Deal with them quickly, and remove anyone who breaks the rules. That deletes what they posted too."
                    : "Report anything that breaks these. The host can remove whoever posted it. If that doesn’t help, write to us under Settings › Help & Feedback.",
            ],
            agree: "I agree to the posting rules",
            isOn: $agreed
        )
    }
}

/// The six letters of an invite code, a box each, typed into one field
/// underneath that nobody sees.
private struct CodeBoxes: View {
    @Binding var code: String
    /// What was typed, left alone: rewriting a field's text while
    /// someone types loses keys, so only `code` is cleaned.
    @State private var typed = ""
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            // No placeholder: the empty slots say where the code goes.
            TextField("", text: $typed)
                .textFieldStyle(.plain)
                .focusEffectDisabled()
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .textContentType(.oneTimeCode)
                .focused($focused)
                .foregroundStyle(.clear)
                .tint(.clear)
                .onAppear { typed = code }
                .onChange(of: typed) { _, new in code = Self.clean(new) }
                .onChange(of: code) { _, new in
                    // Filled in from elsewhere, such as a pasted message.
                    if Self.clean(typed) != new { typed = new }
                }
                .accessibilityLabel("Invite code")

            Group {
                if code.count > 6 {
                    // An older server's code, shown as its host sees it.
                    Text(ClubClient.issued(code))
                        .font(Token.sans(24, 540))
                        .tracking(2)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 40)
                } else {
                    HStack(spacing: 0) {
                        ForEach(0..<6, id: \.self) { index in slot(index) }
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .fieldBackground()
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
    }

    /// Pasted with a dash or a space, or in lower case, it is still the
    /// same code. Twelve for a code from a server older than six-letter
    /// codes.
    static func clean(_ text: String) -> String {
        String(text.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(12))
    }

    private func slot(_ index: Int) -> some View {
        let letters = Array(code)
        return ZStack(alignment: .bottom) {
            Text(index < letters.count ? String(letters[index]) : " ")
                .font(Token.sans(30, 540))
                .foregroundStyle(Token.text)
                .frame(width: 40, height: 44)
            if index >= letters.count {
                // Where the next letter goes, in the accent while typing.
                Capsule()
                    .fill(focused && index == letters.count ? Token.accentFill : Token.rule)
                    .frame(width: 18, height: 2)
                    .padding(.bottom, 6)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// "box.tailnet.ts.net" as readily as a full address, assuming https.
    var serverURL: URL? {
        var text = trimmed
        guard !text.isEmpty, !text.contains(" ") else { return nil }
        if !text.contains("://") { text = "https://\(text)" }
        if !text.hasSuffix("/") { text += "/" }
        guard let url = URL(string: text), url.host != nil else { return nil }
        return url
    }
}

extension URL {
    /// A server's address as someone types it into the join form, which
    /// assumes https: "box.tailnet.ts.net", or "http://192.168.1.20:3100"
    /// in full. The port and any path stay; the closing slash goes.
    var typedAddress: String {
        guard let host else { return absoluteString }
        var text = host
        if let port { text += ":\(port)" }
        text += path.hasSuffix("/") ? String(path.dropLast()) : path
        return scheme == "https" ? text : "\(scheme ?? "http")://\(text)"
    }
}

// MARK: - Join

/// Join a group · 1 of 2: the host's server and the code, with what the
/// host can see. 2 of 2: the group the code is for, and how you appear.
struct JoinGroupFlow: View {
    /// Called with the new membership once the flow is done, so the
    /// list can open it.
    var joined: (Membership.ID) -> Void = { _ in }

    @Environment(ClubStore.self) private var clubs
    @Environment(\.dismiss) private var dismiss
    @AppStorage("groups.pickName") private var pickName = true

    @State private var host = ""
    @State private var code = ""
    @State private var understood = false
    @State private var agreed = false
    @State private var preview: InvitePreview?
    @State private var onYou = false
    @State private var onProfile = false
    @State private var different = false
    @State private var name = ""
    @State private var photo: UIImage?
    @State private var busy = false
    @State private var error: String?

    private var ready: Bool {
        host.serverURL != nil && (code.count == 6 || code.count == 12) && understood
    }

    var body: some View {
        NavigationStack {
            FlowStep(step: "Join a group · 1 of 2", button: "Continue", enabled: ready, busy: busy, next: lookUp) {
                StepTitle(
                    title: "Enter your invite code",
                    message: "Ask the host for the six-character code and the server address."
                )
                LabeledField(label: "Host’s server") {
                    TextField("Host’s server", text: $host, prompt: .prompt("box.tailnet.ts.net"))
                        .focusedOnAppear()
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: host) { _, new in absorb(new) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Invite code")
                    CodeBoxes(code: $code)
                }
                if let error {
                    Notice(text: error)
                }
                hostCanSee
            }
            .navigationDestination(isPresented: $onYou) { youStep }
        }
    }

    /// Said before someone joins, not after. A group name hides you
    /// from the other members, not from the host, whose machine you
    /// are talking to.
    private var hostCanSee: some View {
        Agreement(
            icon: "info.circle",
            title: "What the host can see",
            paragraphs: [
                "The group runs on the host’s server. Members see your name, photo, comments and progress. The host can also see your network address and roughly when you read.",
                "Don’t know the host? A VPN hides your network address, but they can still tell it’s the same person each time.",
            ],
            agree: "I understand what the host can see",
            isOn: $understood
        )
    }

    private var groupName: String { preview?.club.name ?? "this group" }
    private var joinButton: String { preview.map { "Join \($0.club.name)" } ?? "Join group" }
    private var photos: Bool { preview?.photos == true }

    private var youStep: some View {
        FlowStep(
            step: "Join a group · 2 of 2",
            button: different ? "Continue" : joinButton,
            enabled: agreed,
            busy: busy,
            spacing: 20,
            next: { if different { onProfile = true } else { join() } }
        ) {
            if let preview {
                VStack(spacing: 10) {
                    ColourDot(
                        index: preview.club.color ?? Identity.fallback(for: preview.club.name),
                        initials: ColourDot.initials(preview.club.name),
                        size: 64
                    )
                    Text(preview.club.name)
                        .font(Token.sans(21, 540))
                        .tracking(-0.14)
                        .foregroundStyle(Token.text)
                        .multilineTextAlignment(.center)
                    Text(previewLine(preview))
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
                .padding(.bottom, 16)
                .overlay(alignment: .bottom) { Hairline() }
            }
            if asksName(pickName, clubs) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("How should the group see you?")
                        .textStyle(.title)
                        .foregroundStyle(Token.text)
                    Text("Only people in \(groupName) see this.")
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                }
                IdentityChoice(
                    different: $different, profileName: profileName(clubs, unset: "Reader"),
                    profileColor: Profile.color(in: clubs), photos: photos
                )
            } else {
                Text("The group will see you as \(Profile.name(in: clubs))\(photos && ProfilePhoto.shared.image != nil ? ", with your profile photo" : "").")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            PostingRules(agreed: $agreed)
            if let error {
                Notice(text: error)
            }
        }
        .navigationDestination(isPresented: $onProfile) {
            GroupProfileStep(
                step: "Join a group · 2 of 2", group: groupName, button: joinButton,
                name: $name, photo: $photo, photos: photos, busy: busy, error: error, next: join
            )
        }
    }

    /// "Hosted by Maya · 5 members".
    private func previewLine(_ preview: InvitePreview) -> String {
        let count = preview.members == 1 ? "1 member" : "\(preview.members) members"
        guard let host = preview.host else { return count }
        return "Hosted by \(host) · \(count)"
    }

    /// The host's Share message pasted whole into the server field: the
    /// address goes there and the code into the boxes.
    private func absorb(_ text: String) {
        guard text.contains("\n") || text.lowercased().contains("code") else { return }
        // A Share message, or one whose lines were run together:
        // "Host’s server: box.tailnet.ts.net Invite code: K7Q2M9".
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        if let label = words.firstIndex(where: { $0.lowercased().hasSuffix("server:") }), label + 1 < words.count {
            host = words[label + 1]
        } else if let address = words.first(where: { $0.hasPrefix("http://") || $0.hasPrefix("https://") }) {
            host = address
        }
        if let marker = words.lastIndex(where: { $0.lowercased().hasPrefix("code") }), marker + 1 < words.count {
            code = words[marker + 1]
        }
    }

    /// Looks the code up first, so the next step can say which group it
    /// is for. A server that cannot answer that goes straight on.
    private func lookUp() {
        guard !busy, let url = host.serverURL else { return }
        busy = true
        error = nil
        Task {
            do {
                preview = try await ClubClient(host: url).preview(code: code)
                onYou = true
            } catch {
                self.error = friendly(error)
            }
            busy = false
        }
    }

    private func join() {
        guard !busy, let url = host.serverURL else { return }
        let displayName = different ? name.trimmed : profileName(clubs, unset: "Reader")
        busy = true
        error = nil
        Task {
            do {
                let result = try await ClubClient(host: url).join(code: code, displayName: displayName, color: Profile.color(in: clubs))
                if !different { Profile.adoptIfUnset(displayName) }
                let id = clubs.join(
                    host: url, club: result.club, displayName: displayName, token: result.token,
                    color: preview?.club.color, usesProfile: !different
                )
                clubs.sendFirstPhotos(yours: different ? photo : ProfilePhoto.shared.image, to: id)
                joined(id)
                dismiss()
                return
            } catch {
                self.error = friendly(error)
                // A code the server turned down is fixed on the first
                // step, where the code is. A server older than the
                // look-up lets a wrong code this far, so this is where
                // it is found out.
                if Self.codeErrors.contains(error.localizedDescription) {
                    onProfile = false
                    onYou = false
                }
            }
            busy = false
        }
    }

    private static let codeErrors: Set<String> = ["no such invite", "invite expired", "invite used up"]

    /// The server's words for a bad code, said for a person.
    private func friendly(_ error: Error) -> String {
        switch error.localizedDescription {
        case "no such invite": "That code isn’t right for this server. Check both with the host."
        case "invite expired": "That code has expired. Ask the host for a new one."
        case "invite used up": "That code has been used up. Ask the host for a new one."
        case "too many attempts, try later": "Too many wrong codes. Wait ten minutes, then try again."
        default: error.localizedDescription
        }
    }
}

// MARK: - Start

/// Start a group · 1 of 3: your server, and a login for it unless this
/// Mac has one. 2 of 3: its name and colour. 3 of 3: how you appear,
/// unless "Pick a name when I join" is off.
/// Then the invite screen.
struct StartGroupFlow: View {
    /// Called with the new membership once the flow is done, so the
    /// list can open it.
    var joined: (Membership.ID) -> Void = { _ in }

    @Environment(\.openURL) private var openURL
    @Environment(ClubStore.self) private var clubs
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @AppStorage("groups.pickName") private var pickName = true

    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var name = ""
    @State private var pickedColor: Int?
    @State private var agreed = false
    @State private var different = false
    @State private var yourName = ""
    @State private var yourPhoto: UIImage?
    @State private var groupPhoto: UIImage?
    @State private var pickingGroupPhoto = false
    @State private var pickedGroupPhoto: PhotosPickerItem?
    /// Whether the server keeps photos. "Add photo" waits for the answer.
    @State private var photos = false
    @State private var path: [Step] = []
    @State private var created: Membership.ID?
    @State private var invite: GroupInvite?
    @State private var busy = false
    @State private var error: String?
    @State private var copied = false

    enum Step: Hashable { case name, you, profile, invite }

    private var host: URL? { server.serverURL }
    private var steps: Int { asksName(pickName, clubs) ? 3 : 2 }

    /// A source on that server this Mac is signed in to. Its login
    /// makes the group, so nothing more needs asking.
    private var signedIn: CatalogSource? {
        guard let host else { return nil }
        return library.sources.first { source in
            source.authorizationHeader != nil
                && source.serves(host)
        }
    }

    private var groupColor: Int { pickedColor ?? Identity.fallback(for: name.trimmed.isEmpty ? "group" : name.trimmed) }

    var body: some View {
        NavigationStack(path: $path) {
            FlowStep(
                step: "Start a group · 1 of \(steps)",
                button: "Continue",
                enabled: host != nil && (signedIn != nil || (!username.trimmed.isEmpty && !password.isEmpty))
            ) { path.append(.name) } content: {
                StepTitle(
                    title: "Connect your server",
                    message: "The group runs on your server. Members will see its address."
                )
                LabeledField(label: "Your server") {
                    TextField("Your server", text: $server, prompt: .prompt("box.tailnet.ts.net"))
                        .focusedOnAppear()
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                if let signedIn {
                    Text("Signed in to \(signedIn.name)\(signedIn.username.map { " as \($0)" } ?? "").")
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionLabel("Server admin")
                        Text("The admin login from when you set up the server. Shelf uses it once and doesn’t save it.")
                            .textStyle(.subhead)
                            .foregroundStyle(Token.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    LabeledField(label: "Username") {
                        TextField("Username", text: $username, prompt: .prompt("admin"))
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    LabeledField(label: "Password") {
                        SecureField("Password", text: $password, prompt: .prompt("Password"))
                            .textContentType(.password)
                    }
                    TextLink("No server yet? Set one up") { openURL(AppInfo.setupURL) }
                        .frame(maxWidth: .infinity)
                }
            }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .name: nameStep
                case .you: youStep
                case .profile:
                    GroupProfileStep(
                        step: "Start a group · 3 of 3", group: name.trimmed, button: "Create group",
                        name: $yourName, photo: $yourPhoto, photos: photos, busy: busy, error: error, next: create
                    )
                case .invite: inviteStep
                }
            }
        }
        .onAppear {
            // The server this Mac already knows, when it has a login
            // for one: most people start a group on their own.
            if server.isEmpty, let source = library.sources.first(where: { $0.authorizationHeader != nil }),
               let origin = source.origin {
                server = origin.replacingOccurrences(of: "https://", with: "")
            }
        }
    }

    private var nameStep: some View {
        FlowStep(
            step: "Start a group · 2 of \(steps)",
            button: steps == 3 ? "Continue" : "Create group",
            enabled: !name.trimmed.isEmpty && (steps == 3 || agreed),
            busy: busy
        ) {
            if steps == 3 { path.append(.you) } else { create() }
        } content: {
            StepTitle(title: "Name your group")
            VStack(spacing: 12) {
                groupCircle(84)
                if photos {
                    HeaderPill(groupPhoto == nil ? "Add photo" : "Change photo", systemImage: "camera") { pickingGroupPhoto = true }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            LabeledField(label: "Group name") {
                TextField("Group name", text: $name, prompt: .prompt("e.g. LN Readers"))
                    .focusedOnAppear()
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
            }
            if steps == 2 {
                PostingRules(agreed: $agreed, hosting: true)
                if let error {
                    Notice(text: error)
                }
            }
        }
        .task {
            guard let host else { return }
            photos = await ClubClient(host: host).keepsPhotos()
            // Another server may have been typed since one was picked.
            if !photos { groupPhoto = nil; yourPhoto = nil }
        }
        .photosPicker(isPresented: $pickingGroupPhoto, selection: $pickedGroupPhoto, matching: .images)
        .movesAndScales($pickedGroupPhoto) { groupPhoto = $0 }
    }

    private func groupCircle(_ size: CGFloat) -> some View {
        PhotoCircle(image: groupPhoto, size: size) {
            ColourDot(index: groupColor, initials: name.trimmed.isEmpty ? nil : ColourDot.initials(name.trimmed), size: size)
        }
    }

    private var youStep: some View {
        FlowStep(
            step: "Start a group · 3 of 3",
            button: different ? "Continue" : "Create group",
            enabled: agreed,
            busy: busy
        ) { if different { path.append(.profile) } else { create() } } content: {
            StepTitle(title: "How should the group see you?", message: "Members see this next to your comments.")
            IdentityChoice(
                different: $different, profileName: profileName(clubs, unset: "Host"),
                profileColor: Profile.color(in: clubs), photos: photos
            )
            PostingRules(agreed: $agreed, hosting: true)
            if let error {
                Notice(text: error)
            }
        }
    }

    private var inviteStep: some View {
        FlowStep(step: "", showsBack: false, button: "Go to group") {
            if let created { joined(created) }
            dismiss()
        } content: {
            VStack(spacing: 16) {
                groupCircle(72)
                Text("\(name.trimmed) is ready")
                    .font(Token.sans(30, 540))
                    .tracking(-0.9)
                    .foregroundStyle(Token.text)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(invite == nil
                     ? "To invite friends, make a code in group settings."
                     : "Share this code with friends. They enter it in Groups › Join.")
                    .font(Token.sans(15, 340))
                    .tracking(-0.14)
                    .lineSpacing(2.5)
                    .foregroundStyle(Token.textMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)

            if let invite {
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        ForEach(Array(invite.code.enumerated()), id: \.offset) { _, letter in
                            Text(String(letter))
                                .font(Token.sans(24, 540))
                                .foregroundStyle(Token.text)
                                .frame(width: 44, height: 56)
                                .background(Token.activeFill, in: RoundedRectangle(cornerRadius: Token.fieldRadius))
                                .overlay {
                                    RoundedRectangle(cornerRadius: Token.fieldRadius)
                                        .strokeBorder(Token.rule, lineWidth: Token.hairline)
                                }
                        }
                    }
                    .minimumScaleFactor(0.6)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Invite code \(invite.code.map(String.init).joined(separator: " "))")

                    if let host {
                        Text("Host’s server: \(host.typedAddress)")
                            .textStyle(.subhead)
                            .foregroundStyle(Token.textMuted)
                    }
                }
                .frame(maxWidth: .infinity)

                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = invite.code
                        copied = true
                    } label: {
                        Label(copied ? "Copied" : "Copy code", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.shelf(.secondary))
                    if let host {
                        ShareLink(item: invite.message(group: name.trimmed, host: host)) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.shelf(.secondary))
                    }
                }

                Text("Codes expire after 7 days. Make a new one any time in group settings.")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
        .navigationBarBackButtonHidden()
    }

    private func create() {
        // Return pressed twice asks again before the button is turned off.
        guard !busy, let host else { return }
        let authorization = signedIn?.authorizationHeader
            ?? "Basic " + Data("\(username.trimmed):\(password)".utf8).base64EncodedString()
        let displayName = different ? yourName.trimmed : profileName(clubs, unset: "Host")
        busy = true
        error = nil
        Task {
            do {
                let client = ClubClient(host: host)
                let result = try await client.createClub(
                    name: name.trimmed,
                    sourceRef: nil,
                    displayName: displayName,
                    color: groupColor,
                    memberColor: Profile.color(in: clubs),
                    authorization: authorization
                )
                // The password was for this one request; nothing keeps it.
                password = ""
                if !different { Profile.adoptIfUnset(displayName) }
                // The maker is the owner, and only an owner can mint
                // invites. Recorded wrong, nobody could be asked in.
                let id = clubs.join(host: host, club: result.club, displayName: displayName, token: result.token, isOwner: true, color: groupColor, usesProfile: !different)
                created = id
                clubs.sendFirstPhotos(yours: different ? yourPhoto : ProfilePhoto.shared.image, group: groupPhoto, to: id)
                if let code = try? await client.invite(clubID: result.club.id, token: result.token) {
                    clubs.remember(code, for: id)
                    invite = code
                }
                path.append(.invite)
                // Still busy: Return can reach this step while it slides
                // away, and would make a second group.
                return
            } catch ClubError.server(let message) where message.contains("sign in") {
                error = signedIn == nil
                    ? "That admin login didn’t work on \(host.host ?? "that server"). Go back and check it."
                    : "\(signedIn?.name ?? "The server") didn’t accept this Mac’s login. Sign in again under Servers."
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}
