import PhotosUI
import SwiftUI

/// The foot of the comments panel: "Add a comment…" with the GIF and photo
/// buttons, which give way to a + and Send once you type. A reply says who
/// it answers. With every group showing, "Posting to" says, and chooses,
/// which one a new comment goes to: only that group sees it.
///
/// Return starts a new line and ⌘Return sends.
struct CommentComposer: View {
    let passage: OpenPassage
    let threads: [PassageThread]
    let groups: [Membership]
    /// The one group the list is showing, if it is one.
    let filtered: Membership?
    let palette: ReaderPalette
    @Bindable var draft: CommentDraft
    @Binding var message: CommentMessage?
    let bookID: (Membership) -> String?
    /// The thread as it is now, and the comment that was answered.
    let onSent: (ClubThread, Membership, ClubComment?) -> Void

    private enum Popup { case postTo, add, gifs }

    @Environment(ClubStore.self) private var clubs

    @State private var popup: Popup?
    /// Groups whose server turned out to have GIFs switched off.
    @State private var gifsOff: Set<Membership.ID> = []
    @State private var isPickingPhotos = false
    @State private var isPickingFiles = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var isSending = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            palette.line.frame(height: Token.hairline)
            VStack(alignment: .leading, spacing: 8) {
                contextLine
                if !draft.attachments.isEmpty { attachments }
                if let message { line(message) }
                HStack(alignment: .bottom, spacing: 10) {
                    if isActive, hasGIFs || hasMedia {
                        plusButton
                    } else {
                        yourFace.padding(.bottom, 6)
                    }
                    field
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(palette.bg)
        .overlay(alignment: .top) {
            Color.clear.frame(height: 0).overlay(alignment: .bottomLeading) { popups }
        }
        .animation(.easeOut(duration: 0.16), value: popup)
        .photosPicker(
            isPresented: $isPickingPhotos,
            selection: $picked,
            maxSelectionCount: max(1, CommentDraft.mostAttachments - draft.attachments.count),
            selectionBehavior: .ordered,
            matching: .any(of: [.images, .videos]),
            preferredItemEncoding: .compatible
        )
        .fileImporter(isPresented: $isPickingFiles, allowedContentTypes: [.image, .movie], allowsMultipleSelection: true) { result in
            switch result {
            case let .success(files): Task { await attach(files) { try await PendingAttachment.load(file: $0, limits: $1) } }
            case let .failure(error): message = .problem(error.localizedDescription)
            }
        }
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            Task { await attach(items) { try await PendingAttachment.load($0, limits: $1) } }
        }
        .onChange(of: passage.id, initial: true) {
            if passage.isWriting { isFocused = true }
        }
        .onChange(of: draft.replying?.id) { _, id in
            if id != nil { isFocused = true }
        }
    }

    // MARK: Where it goes

    /// The group of the comment it answers, else the group shown, else the
    /// one chosen to post to.
    private var target: Membership? {
        draft.replying?.group ?? filtered ?? groups.first { $0.id == draft.postTo } ?? groups.first
    }

    private var features: GroupState.Features? { target.flatMap { clubs.features[$0.id] } }

    private var hasGIFs: Bool {
        guard let target else { return false }
        return features?.gifs == true && !gifsOff.contains(target.id)
    }

    private var hasMedia: Bool { features?.media == true }

    /// Writing, or about to.
    private var isActive: Bool {
        isFocused || draft.canSend || draft.replying != nil || popup != nil
    }

    /// Who a reply answers, or which group a comment goes to.
    @ViewBuilder
    private var contextLine: some View {
        if let replying = draft.replying {
            HStack(spacing: 8) {
                let name = Text(replying.comment.author).font(Token.sans(13, 540)).foregroundStyle(palette.ink)
                let group = groups.count >= 2 ? " in \(replying.group.clubName)" : ""
                Text("Replying to \(name)\(group)")
                    .font(Token.sans(13, 340))
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { draft.replying = nil } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.muted)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.icon)
                .help("Stop replying (Esc)")
                .accessibilityLabel("Stop replying")
            }
            .padding(.horizontal, 4)
        } else if groups.count >= 2, filtered == nil, let target, isActive {
            HStack(spacing: 8) {
                Text("Posting to")
                    .font(Token.sans(13, 340))
                    .foregroundStyle(palette.muted)
                Button { toggle(.postTo) } label: {
                    HStack(spacing: 6) {
                        GroupDot(group: target, size: 18)
                        Text(target.clubName)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .font(Token.sans(13, 540))
                    .foregroundStyle(palette.accent)
                    .padding(.leading, 4)
                    .padding(.trailing, 8)
                    .frame(height: 26)
                    .background(palette.accent.opacity(popup == .postTo ? 0.16 : 0.08), in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.drawn(in: Capsule()))
                .accessibilityLabel("Posting to")
                .accessibilityValue(target.clubName)
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: Menus

    private func toggle(_ popup: Popup) { self.popup = self.popup == popup ? nil : popup }

    /// The menu open, 8 above the composer.
    @ViewBuilder
    private var popups: some View {
        if let popup {
            Group {
                switch popup {
                case .postTo:
                    GroupMenu(
                        title: "Post to", groups: groups, chosen: target?.id,
                        footnote: "Only this group will see it.", palette: palette
                    ) { id in
                        draft.postTo = id
                        self.popup = nil
                        isFocused = true
                    }
                case .add: addMenu
                case .gifs:
                    if let target { gifs(from: target) }
                }
            }
            .background {
                // Under the card and over everything else: a click anywhere
                // else closes it.
                Color.clear
                    .contentShape(Rectangle())
                    .frame(width: 6000, height: 6000)
                    .onTapGesture { self.popup = nil }
                    .accessibilityHidden(true)
            }
            .onEscape { self.popup = nil }
            .menuLayer()
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 14)
            .padding(.bottom, 8)
            .transition(.opacity)
        }
    }

    private func gifs(from group: Membership) -> some View {
        GIFPanel(group: group, palette: palette) { gif in
            draft.attachments.append(PendingAttachment(content: .gif(gif.attachment), preview: nil))
            popup = nil
            isFocused = true
        } onOff: {
            gifsOff.insert(group.id)
            popup = nil
        }
        .frame(width: 340, height: 400)
        .pageCard(palette)
    }

    private var addMenu: some View {
        MenuCard(width: 232, palette: palette) {
            if hasGIFs {
                MenuRow(title: "GIFs", palette: palette) { popup = .gifs } icon: {
                    GIFMark(isSmall: true, isFilled: false, palette: palette)
                }
            }
            if hasMedia {
                MenuRow(title: "Photos & videos", palette: palette) {
                    popup = nil
                    isPickingPhotos = true
                } icon: {
                    Image(systemName: "photo")
                }
                MenuRow(title: "Choose files…", palette: palette) {
                    popup = nil
                    isPickingFiles = true
                } icon: {
                    Image(systemName: "folder")
                }
            }
        }
    }

    // MARK: The field

    private var plusButton: some View {
        let isOpen = popup == .add
        return Button { toggle(.add) } label: {
            Image(systemName: "plus")
                .font(.system(size: 17))
                .rotationEffect(.degrees(isOpen ? 45 : 0))
                .foregroundStyle(isOpen ? palette.bg : palette.ink)
                .frame(width: 34, height: 34)
                .background(isOpen ? palette.ink : palette.fill, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.drawn(in: Circle()))
        .padding(.bottom, 5)
        .help("Add a GIF or photo")
        .accessibilityLabel(isOpen ? "Close menu" : "Add a GIF or photo")
    }

    private var field: some View {
        HStack(alignment: .bottom, spacing: 10) {
            CommentField(text: $draft.text, prompt: "Add a comment…", lines: 6, palette: palette) { Task { await send() } }
                .focused($isFocused)
                .padding(.vertical, 12)

            if isActive {
                sendButton.padding(.bottom, 5)
            } else {
                HStack(spacing: 14) {
                    if hasGIFs {
                        quickButton("GIFs", action: { popup = .gifs }) {
                            GIFMark(isSmall: false, isFilled: false, palette: palette)
                        }
                    }
                    if hasMedia {
                        quickButton("Photos and videos", action: { popup = .add }) {
                            Image(systemName: "photo").font(.system(size: 18, weight: .light))
                        }
                    }
                }
                .foregroundStyle(palette.ink)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, isActive ? 5 : 16)
        .frame(minHeight: 44)
        .background(palette.fill, in: RoundedRectangle(cornerRadius: 22))
        .contentShape(RoundedRectangle(cornerRadius: 22))
        .onTapGesture { isFocused = true }
    }

    private func quickButton(_ label: String, action: @escaping () -> Void, @ViewBuilder icon: () -> some View) -> some View {
        Button(action: action) {
            icon()
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: 6)))
        .help(label)
        .accessibilityLabel(label)
    }

    private var sendButton: some View {
        Button { Task { await send() } } label: {
            ZStack {
                if isSending {
                    ProgressView()
                        .controlSize(.small)
                        .tint(palette.onAccent)
                } else {
                    Image(systemName: "paperplane")
                        .font(.system(size: 15, weight: .semibold))
                        .offset(x: -1)
                }
            }
            .foregroundStyle(palette.onAccent)
            .frame(width: 34, height: 34)
            .background(palette.accentFill.opacity(draft.canSend ? 1 : 0.4), in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(.drawn(in: Circle()))
        .disabled(!draft.canSend || isSending)
        .help("Send (⌘↩)")
        .accessibilityLabel("Send")
    }

    private var attachments: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(draft.attachments) { item in
                    PendingTile(
                        item: item,
                        source: target.map { MediaSource(host: $0.host, token: $0.token) },
                        palette: palette
                    ) {
                        item.discard()
                        draft.attachments.removeAll { $0.id == item.id }
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 6)
        }
    }

    private func line(_ message: CommentMessage) -> some View {
        let isProblem = if case .problem = message { true } else { false }
        return Text(message.text)
            .font(Token.sans(12, 340))
            .foregroundStyle(isProblem ? Token.danger : palette.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
            .onAppear { AccessibilityNotification.Announcement(message.text).post() }
    }

    @ViewBuilder
    private var yourFace: some View {
        if let target {
            ColourDot(clubs.yourFace(in: target), size: 32)
        } else {
            ColourDot(index: Profile.color(in: clubs), size: 32, isYou: true)
        }
    }

    // MARK: Doing things

    private func send() async {
        guard let target, draft.canSend, !isSending else { return }
        // Decided now, while this is the passage on show.
        let answering = draft.replying
        let existing = threads.first { $0.group.id == target.id }?.thread
        let anchor = passage.anchor
        let words = draft.words
        isSending = true
        message = nil
        defer { isSending = false }
        do {
            var uploaded: [CommentAttachment] = []
            for item in draft.attachments { uploaded.append(try await item.upload(to: target)) }
            let client = ClubClient(host: target.host)
            let thread = if let started = answering?.thread ?? existing {
                try await client.reply(
                    threadID: started.id, token: target.token,
                    body: words, attachments: uploaded, replyTo: answering?.comment.id
                )
            } else {
                try await client.createThread(
                    clubID: target.clubID, token: target.token, anchor: anchor,
                    body: words, attachments: uploaded, bookID: bookID(target)
                )
            }
            draft.clear()
            onSent(thread, target, answering?.comment)
            AccessibilityNotification.Announcement("Comment sent").post()
        } catch {
            message = .problem(error.localizedDescription)
        }
    }

    /// Reads what was picked, checked against what the group's server takes
    /// before anything is sent.
    private func attach<Item>(
        _ items: [Item],
        load: (Item, PendingAttachment.Limits) async throws -> PendingAttachment
    ) async {
        let limits = PendingAttachment.Limits(features)
        message = nil
        for item in items {
            guard draft.attachments.count < CommentDraft.mostAttachments else {
                message = .problem("A comment can have up to \(CommentDraft.mostAttachments) photos and videos.")
                break
            }
            do {
                draft.attachments.append(try await load(item, limits))
            } catch {
                message = .problem(error.localizedDescription)
            }
        }
        isFocused = true
    }
}

/// The GIF button: the letters in a rounded outline.
private struct GIFMark: View {
    let isSmall: Bool
    let isFilled: Bool
    let palette: ReaderPalette

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isSmall ? 4 : 5)
        Text("GIF")
            .font(Token.sans(isSmall ? 8 : 9, 700))
            .tracking(0.4)
            .padding(.horizontal, isSmall ? 3 : 4)
            .frame(height: isSmall ? 18 : 20)
            .foregroundStyle(isFilled ? palette.onAccent : palette.ink)
            .background { if isFilled { shape.fill(palette.accentFill) } }
            .overlay { shape.strokeBorder(isFilled ? palette.accentFill : palette.ink, lineWidth: 1.6) }
    }
}
