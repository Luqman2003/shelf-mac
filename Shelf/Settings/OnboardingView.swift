import PhotosUI
import SwiftUI

/// First launch: Welcome, then the two steps.
///
/// Welcome: the app icon, what Shelf is, and the three things it does,
/// with Get started under them.
///
/// Shelf · 1 of 2, How do you want to read?: on your own, or with others
/// too, as two cards. Neither is chosen until you choose, and Continue
/// waits for it. The choice is the same `social` switch as Settings'
/// "Read with groups", so it can be changed later.
///
/// Shelf · 2 of 2, Make it yours: your photo and the name your groups
/// see. The photo stays on this Mac (`ProfilePhoto`) until you join or
/// start a group with your profile; without one, groups know you by a
/// colour with your initials, dealt here once and changed in Settings ›
/// Profile. The name can be left empty.
///
/// On a new Mac the profile's iCloud copy arrives while these
/// steps are open (`ProfileBackup.start` runs at launch). The step then
/// greets them back with their own name and colour, rather than dealing
/// a new colour that would be saved over the old one.
struct OnboardingView: View {
    let finish: () -> Void

    @AppStorage("social") private var social = true
    @AppStorage(Profile.nameKey) private var savedName = ""
    @AppStorage(Profile.colorKey) private var savedColor: Int?

    private enum Step: Int { case welcome, pick, profile }

    @State private var step = Step.welcome
    /// Which way the steps are sliding: forward from the trailing edge,
    /// back from the leading one.
    @State private var forward = true
    /// With others or not; nil until one is chosen.
    @State private var withOthers: Bool?
    @State private var name = ""
    /// Dealt once: the colour your groups see until you pick another
    /// in Settings › Profile.
    @State private var colour = Identity.all.indices.randomElement() ?? 0
    @State private var pickingPhoto = false
    @State private var pickedPhoto: PhotosPickerItem?

    var body: some View {
        ZStack {
            switch step {
            case .welcome:
                welcome.transition(slide)
            case .pick:
                pickStep.transition(slide)
            case .profile:
                profileStep.transition(slide)
            }
        }
        .animation(.snappy, value: step)
        .onAppear(perform: takeRestored)
        .onChange(of: savedName) { takeRestored() }
        .onChange(of: savedColor) { takeRestored() }
        .photosPicker(isPresented: $pickingPhoto, selection: $pickedPhoto, matching: .images)
        // Move and scale before it is used.
        .movesAndScales($pickedPhoto) { ProfilePhoto.shared.set($0) }
    }

    private var slide: AnyTransition {
        .asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading),
            removal: .move(edge: forward ? .leading : .trailing)
        )
    }

    private func go(_ next: Step) {
        forward = next.rawValue > step.rawValue
        step = next
    }

    /// Nothing is saved under these keys until Start reading, so anything
    /// there now came back from iCloud.
    private var cameBack: Bool { !savedName.isEmpty || savedColor != nil }

    private func takeRestored() {
        if name.isEmpty, !savedName.isEmpty { name = savedName }
        if let savedColor, Identity.all.indices.contains(savedColor) { colour = savedColor }
    }

    // MARK: Welcome

    /// In the middle of the window, or scrolling when it is too short.
    private var welcome: some View {
        GeometryReader { window in
            ScrollView {
                VStack(spacing: 0) {
                    // The real app icon's artwork (C5, purple, light), with
                    // the corners an app icon has.
                    Image("IconPreview-purple-light")
                        .resizable()
                        .frame(width: 80, height: 80)
                        .clipShape(RoundedRectangle(cornerRadius: 80 * 0.2237, style: .continuous))
                        .shadow(color: .black.opacity(Theme.current == .eReader ? 0 : 0.14), radius: 14, y: 8)
                        .accessibilityHidden(true)

                    Text("Welcome to Shelf")
                        .font(Token.sans(30, 540))
                        .tracking(-0.9)
                        .foregroundStyle(Token.text)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 20)
                    Text("Read your own books, alone or with friends.")
                        .textStyle(.callout)
                        .foregroundStyle(Token.textMuted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)

                    VStack(spacing: 10) {
                        welcomeStep(1, title: "Start reading right away", detail: "Free classics are waiting in Discover. Add your own books any time.")
                        welcomeStep(2, title: "Read your way", detail: "Choose the theme, font and layout.")
                        welcomeStep(3, title: "Read with friends", detail: "Join a group and leave comments in the text.")
                    }
                    .padding(.top, Token.Space.lg)

                    Button("Get started") { go(.pick) }
                        .buttonStyle(.shelf(.primary))
                        .returnShortcut()
                        .padding(.top, Token.Space.lg)
                }
                .frame(maxWidth: Token.Width.flow)
                .padding(.horizontal, Token.pageGutter)
                // All of it fits in the smallest window.
                .padding(.vertical, Token.Space.md)
                .frame(maxWidth: .infinity, minHeight: window.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .shelfScreen()
    }

    private func welcomeStep(_ number: Int, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(Token.sans(13, 540))
                .foregroundStyle(Token.onAccentWash)
                .frame(width: 28, height: 28)
                .background(Token.accentWash, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .textStyle(.headline)
                    .foregroundStyle(Token.text)
                Text(detail)
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .panel()
        .accessibilityElement(children: .combine)
    }

    // MARK: Shelf · 1 of 2

    private var pickStep: some View {
        FlowStep(
            step: "Shelf · 1 of 2",
            back: { go(.welcome) },
            button: "Continue",
            enabled: withOthers != nil,
            spacing: 0
        ) {
            if let withOthers { social = withOthers }
            go(.profile)
        } content: {
            StepTitle(
                title: "How do you want to read?",
                message: "No account needed. You can change this later in Settings.",
                centered: true
            )
            .padding(.top, 24)

            VStack(spacing: 12) {
                option(
                    false,
                    icon: "icon-profile",
                    title: "On my own",
                    detail: "Just you and your books."
                )
                option(
                    true,
                    icon: "icon-groups",
                    title: "With others",
                    detail: "Join a group, read at your own pace and share comments."
                )
            }
            .padding(.top, 28)
        }
    }

    private func option(_ others: Bool, icon: String, title: String, detail: String) -> some View {
        let isOn = withOthers == others
        return ChoiceCard(isOn: isOn) { withOthers = others } content: {
            HStack(alignment: .top, spacing: 14) {
                Glyph(name: icon, size: 20)
                    .foregroundStyle(isOn ? Token.onAccent : Token.accent)
                    .frame(width: 40, height: 40)
                    .background(isOn ? Token.accentFill : Token.accentWash, in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .textStyle(.title)
                        .foregroundStyle(Token.text)
                    Text(detail)
                        .textStyle(.subhead)
                        .foregroundStyle(isOn ? Token.text : Token.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 16)
        }
    }

    // MARK: Shelf · 2 of 2

    private var profileStep: some View {
        FlowStep(
            step: "Shelf · 2 of 2",
            back: { go(.pick) },
            button: "Start reading",
            spacing: 0,
            next: start
        ) {
            StepTitle(
                title: cameBack ? "Welcome back" : "Make it yours",
                message: cameBack
                    ? "Your name came back from iCloud. Add a photo or change it if you like."
                    : social
                    ? "Add a name and photo so friends know it’s you."
                    : "Add a name and photo if you like.",
                centered: true,
                spacing: 10
            )
            .padding(.top, 24)

            VStack(spacing: 8) {
                ProfileAvatar(index: colour, name: typedName) { pickingPhoto = true }
                HeaderPill(ProfilePhoto.shared.image == nil ? "Choose photo" : "Change photo") { pickingPhoto = true }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 30)

            LabeledField(label: "Name") {
                TextField("Name", text: $name, prompt: .prompt("Your name"))
                    .focusedOnAppear()
                    .submitLabel(.done)
                    .textContentType(.name)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
            }
            .padding(.top, 28)
        } foot: {
            TipCard(
                icon: "icon-confetti", title: "Change the look any time",
                message: "Themes, fonts and layout are in Settings."
            )
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .onAppear {
            if name.isEmpty { name = savedName }
        }
    }

    private var typedName: String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
    }

    private func start() {
        if !typedName.isEmpty { savedName = typedName }
        savedColor = colour
        finish()
    }
}
