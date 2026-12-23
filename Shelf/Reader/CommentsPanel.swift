import SwiftUI

/// One group's thread on the passage whose comments are open.
struct PassageThread: Identifiable {
    let thread: ClubThread
    let group: Membership
    var id: String { thread.id }
}

/// One comment, with where it lives.
struct CommentTarget: Identifiable {
    let comment: ClubComment
    let thread: ClubThread
    let group: Membership
    var id: String { comment.id }
}

/// The passage whose comments the panel shows.
struct OpenPassage: Identifiable, Equatable {
    let id = UUID()
    let anchor: PassageAnchor
    /// How far through the book it is. Not always in the anchor: a comment
    /// on a page is about its first paragraph, which does not say.
    var spot: Double?
    /// Opened to write about it, so the field is focused.
    var isWriting = false
    /// Where the passage is, once the page has moved on from it while a
    /// comment was being written.
    var whereabouts: String?
}

/// The comments on one passage, docked beside the page.
///
/// What was said about it in every group reading this edition, merged,
/// newest at the bottom, each comment marked with its group. With two groups
/// or more, "All groups" narrows the list to one. Replies hang under the
/// comment they answer; the first shows, the rest wait behind "View more".
struct CommentsPanel: View {
    static let width = Token.Width.panel

    let passage: OpenPassage
    let threads: [PassageThread]
    /// Every group reading this edition, in the order you joined them.
    let groups: [Membership]
    /// Comments that were unread when the passage was opened, marked New.
    let newComments: Set<String>
    /// The one comment Activity opened the book at: washed in the accent,
    /// its replies opened out to it, and scrolled to.
    var focus: String?
    /// What is waiting further on, when there is anything.
    var ahead: CommentsAhead?
    let palette: ReaderPalette
    @Bindable var draft: CommentDraft
    /// The group's book for this edition, for its first thread here.
    let bookID: (Membership) -> String?
    /// A thread was started or changed: the reader puts it on the page.
    let onChanged: (ClubThread, Membership) -> Void
    /// A comment was deleted, perhaps with its thread: read the group again.
    let onDeleted: (Membership) async -> Void
    let onLike: (CommentTarget) -> Void
    let onClose: () -> Void

    @Environment(ClubStore.self) private var clubs

    /// The one group shown, or nil for all of them.
    @State private var filter: Membership.ID?
    @State private var isFiltering = false
    /// Comments whose replies are all showing.
    @State private var expanded: Set<String> = []
    /// Reading what is ahead before getting there.
    @State private var isReadingAhead = false
    @State private var reporting: CommentTarget?
    @State private var deleting: CommentTarget?
    @State private var message: CommentMessage?
    @AccessibilityFocusState private var isTitleFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            list
            CommentComposer(
                passage: passage,
                threads: threads,
                groups: groups,
                filtered: filtered,
                palette: palette,
                draft: draft,
                message: $message,
                bookID: bookID
            ) { thread, group, answered in
                if let answered { expanded.insert(ClubThread.root(of: answered, in: thread.commentsByID) ?? answered.id) }
                onChanged(thread, group)
            }
        }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background(palette.bg)
        .overlay(alignment: .leading) { palette.line.frame(width: Token.hairline) }
        .overlay {
            // A click anywhere else closes the menu.
            if isFiltering {
                Color.clear.contentShape(Rectangle()).onTapGesture { isFiltering = false }
            }
        }
        .overlay(alignment: .topTrailing) {
            if isFiltering {
                GroupMenu(title: "Show", groups: groups, chosen: filter, allTitle: "All groups", palette: palette, choose: show)
                    .padding(.top, 60)
                    .padding(.trailing, 14)
                    .onEscape { isFiltering = false }
                    .menuLayer()
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.16), value: isFiltering)
        .environment(\.colorScheme, palette.isDark ? .dark : .light)
        .onAppear { isTitleFocused = !passage.isWriting }
        .onChange(of: passage.id) {
            isReadingAhead = false
            message = nil
        }
        .shelfDialog(item: $reporting) { target in
            ReportDialog(name: target.comment.author, host: hostName(of: target.group)) { note in
                Task { await report(target, note: note) }
            }
        }
        .shelfDialog(item: $deleting) { target in
            DialogText(
                title: "Delete this comment?",
                message: "It will be deleted for everyone in \(target.group.clubName)."
            )
            DialogButtons(confirm: "Delete", destructive: true) { Task { await delete(target) } }
        }
    }

    private var filtered: Membership? { groups.first { $0.id == filter } }

    private func show(_ group: Membership.ID?) {
        filter = group
        isFiltering = false
        if let group, draft.replying?.group.id != group { draft.replying = nil }
    }

    // MARK: Header

    private var header: some View {
        let count = items.reduce(0) { $0 + 1 + $1.replies.count }
        return HStack(spacing: 8) {
            Text("Comments")
                .textStyle(.title)
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($isTitleFocused)
            if count > 0 {
                Text("\(count)")
                    .textStyle(.subhead)
                    .foregroundStyle(palette.muted)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 8)
            if groups.count >= 2 { filterChip }
            CloseButton(ink: palette.muted, action: onClose)
        }
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .frame(height: 60)
    }

    /// "All groups", over the groups' colors; or the one group shown.
    private var filterChip: some View {
        Button { isFiltering.toggle() } label: {
            HStack(spacing: 6) {
                HStack(spacing: -8) {
                    ForEach(filtered.map { [$0] } ?? groups) { GroupDot(group: $0, size: 24, rim: palette.bg) }
                }
                Text(filtered?.clubName ?? "All groups")
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
            }
            .font(Token.sans(13, 480))
            .foregroundStyle(palette.ink)
            .padding(.leading, 4)
            .padding(.trailing, 10)
            .frame(height: 34)
            .overlay(Capsule().strokeBorder(palette.rule, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.drawn(in: Capsule()))
        .accessibilityLabel("Show comments from")
        .accessibilityValue(filtered?.clubName ?? "All groups")
    }

    // MARK: The list

    /// Comments on the passage itself, oldest first.
    private var items: [CommentItem] {
        items(in: threads).sorted { $0.target.comment.createdAt < $1.target.comment.createdAt }
    }

    /// What is ahead, from the group shown or all of them, in book order.
    private var waiting: [CommentItem] { ahead.map { items(in: $0.threads) } ?? [] }

    private func items(in threads: [PassageThread]) -> [CommentItem] {
        threads.filter { filter == nil || $0.group.id == filter }.flatMap { entry in
            CommentItem.build(from: clubs.visibleComments(of: entry.thread, in: entry.group.id), in: entry)
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if !passage.anchor.exact.isEmpty { quote }
                    if let whereabouts = passage.whereabouts { stillAbout(whereabouts) }
                    if !items.isEmpty {
                        ForEach(items) { block($0) }
                        if !waiting.isEmpty { furtherOn }
                    } else if !waiting.isEmpty {
                        if isReadingAhead { furtherOn } else { nothingYet }
                    } else {
                        nothingAtAll
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 20)
            }
            .task(id: passage.id) { await showFocus(with: proxy) }
        }
    }

    /// Reaches the comment Activity opened the book at.
    private func showFocus(with proxy: ScrollViewProxy) async {
        guard let focus, let holder = items.first(where: { $0.contains(focus) }) else { return }
        if holder.id != focus { expanded.insert(holder.id) }
        // A lazy list knows only its own rows until they are drawn: reach
        // the comment first, then the reply under it.
        try? await Task.sleep(for: .milliseconds(300))
        proxy.scrollTo(holder.id, anchor: .top)
        try? await Task.sleep(for: .milliseconds(120))
        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(focus, anchor: .center) }
    }

    /// The words the comments are about.
    private var quote: some View {
        Text(passage.anchor.exact)
            .font(Token.serifFont(15))
            .lineSpacing(4)
            .foregroundStyle(palette.muted)
            .lineLimit(6)
            .padding(.leading, 12)
            .overlay(alignment: .leading) { palette.accentFill.frame(width: 2) }
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The page has moved on, and the comment being written has not.
    private func stillAbout(_ whereabouts: String) -> some View {
        Label("Your comment is about \(whereabouts)", systemImage: "text.bubble")
            .font(Token.sans(13, 480))
            .foregroundStyle(palette.accent)
    }

    private func block(_ item: CommentItem) -> some View {
        CommentBlock(
            item: item,
            isExpanded: expanded.contains(item.id),
            expand: { expanded.insert(item.id) },
            context: CommentContext(
                palette: palette,
                namesGroups: groups.count >= 2,
                newComments: newComments,
                focus: focus,
                draft: draft,
                like: onLike,
                report: { reporting = $0 },
                delete: { deleting = $0 },
                save: { target in Task { await save(target) } }
            )
        )
    }

    // MARK: Further on

    private var nothingAtAll: some View {
        VStack(spacing: 6) {
            Text("No comments yet")
                .font(Token.sans(15, 540))
                .foregroundStyle(palette.ink)
            Text(passage.anchor.isPage ? "Say something about this page." : "Say something about this passage.")
                .font(Token.sans(13, 340))
                .foregroundStyle(palette.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 32)
    }

    /// Nobody has said anything here, but somebody has further on.
    private var nothingYet: some View {
        VStack(spacing: 10) {
            CommentFaces(items: waiting, size: 28, rim: palette.bg)
            VStack(spacing: 2) {
                Text("\(waitingCount) \(waitingCount == 1 ? "comment" : "comments") waiting \(ahead?.whereabouts ?? "")")
                    .font(Token.sans(16, 540))
                    .foregroundStyle(palette.ink)
                Text("No comments on this page yet. You’ll see the others when you get to them.")
                    .font(Token.sans(14, 340))
                    .foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            link("Read them now") { isReadingAhead = true }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 48)
    }

    private var waitingCount: Int { waiting.reduce(0) { $0 + 1 + $1.replies.count } }

    /// Under the last comment: where the next ones are, or what they say.
    @ViewBuilder
    private var furtherOn: some View {
        if isReadingAhead {
            HStack {
                Text("\(ahead?.place ?? "") · read early")
                    .textStyle(.eyebrow)
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
                Spacer(minLength: 8)
                link("Hide") { isReadingAhead = false }
            }
            ForEach(waiting) { block($0) }
        } else {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    palette.line.frame(height: 1)
                    Text("Next comments · \(ahead?.place ?? "")")
                        .textStyle(.eyebrow)
                        .foregroundStyle(palette.muted)
                        .lineLimit(1)
                        .layoutPriority(1)
                    palette.line.frame(height: 1)
                }
                VStack(spacing: 8) {
                    CommentFaces(items: waiting, size: 22, rim: palette.bg)
                    Text("\(waitingCount) hidden until you get there")
                        .font(Token.sans(14, 340))
                        .foregroundStyle(palette.muted)
                    link("Read early") { isReadingAhead = true }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
        }
    }

    private func link(_ title: String, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.easeOut(duration: 0.2), action) } label: {
            Text(title)
                .font(Token.sans(14, 540))
                .foregroundStyle(palette.accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.icon)
    }

    // MARK: Doing things

    private func hostName(of group: Membership) -> String {
        clubs.members[group.id]?.first { $0.role == "owner" }?.displayName ?? "The host"
    }

    private func save(_ target: CommentTarget) async {
        guard let edit = draft.edit else { return }
        await attempt {
            let updated = try await ClubClient(host: target.group.host).editComment(
                commentID: target.comment.id, token: target.group.token,
                body: edit.text.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            onChanged(updated, target.group)
            draft.edit = nil
        }
    }

    private func delete(_ target: CommentTarget) async {
        await attempt {
            try await ClubClient(host: target.group.host)
                .deleteComment(commentID: target.comment.id, token: target.group.token)
            if draft.replying?.id == target.id { draft.replying = nil }
            await onDeleted(target.group)
        }
    }

    private func report(_ target: CommentTarget, note: String) async {
        guard let memberID = target.comment.authorId else { return }
        await attempt {
            try await ClubClient(host: target.group.host).report(
                clubID: target.group.clubID, token: target.group.token,
                memberID: memberID, commentID: target.comment.id, note: note
            )
            message = .note("Sent to \(hostName(of: target.group)).")
        }
    }

    /// Runs `work`, and says over the composer what went wrong if it fails.
    private func attempt(_ work: () async throws -> Void) async {
        message = nil
        do {
            try await work()
        } catch {
            message = .problem(error.localizedDescription)
        }
    }
}

/// A line over the composer: something went wrong, or something was done.
enum CommentMessage: Equatable {
    case problem(String)
    case note(String)

    var text: String {
        switch self {
        case let .problem(text), let .note(text): text
        }
    }
}
