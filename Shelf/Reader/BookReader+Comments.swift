import ReadiumNavigator
import ReadiumShared
import SwiftUI

/// The comments panel beside the page: opening it on a passage, starting a
/// comment, and following the page as it turns. What the panel shows is in
/// `CommentsPanel.swift`; the threads themselves are in `+Threads`.
extension BookReader {
    var isPanelOpen: Bool { passage != nil }

    @ViewBuilder
    var commentsPanel: some View {
        if let passage {
            CommentsPanel(
                passage: passage,
                threads: passageThreads(passage.anchor),
                groups: groups,
                newComments: newComments,
                focus: focusComment,
                ahead: tour ? nil : ahead(of: passage.anchor),
                palette: chrome,
                draft: draft,
                bookID: { bookID(in: $0) },
                onChanged: { thread, group in threadChanged(thread, in: group) },
                onDeleted: { group in await reload(group) },
                onLike: { like($0) },
                onClose: closeComments
            )
            .frame(maxWidth: .infinity, alignment: .trailing)
            .transition(reduceMotion ? .opacity : .move(edge: .trailing))
        }
    }

    /// What is still to come after a passage whose comments are open.
    private func ahead(of anchor: PassageAnchor) -> CommentsAhead? {
        let here = passageThreads(anchor)
        // The passage can be further on than the page is thought to end.
        let end = max(pageEnd, here.compactMap { place(of: $0.thread) }.max() ?? pageEnd)
        return commentsAhead(of: end, known: Set(here.map(\.id)))
    }

    // MARK: Opening and closing

    /// Opens a passage's comments, and counts them as read. `unmarked` is
    /// where the passage is, when no thread marks it on the page yet, and
    /// `tint` is what to mark it with.
    func openPassage(
        _ anchor: PassageAnchor,
        unmarked: Locator? = nil,
        tint: UIColor = .clear,
        isWriting: Bool = false
    ) {
        following?.cancel()
        controller.mark(unmarked, tint: tint)
        markRead(anchor)
        let next = OpenPassage(anchor: anchor, spot: anchor.progression ?? progress, isWriting: isWriting)
        guard !isPanelOpen else {
            passage = next
            applyHighlights()
            return
        }
        let thread = passageThreads(anchor).first?.id
        Task {
            // Before the page narrows, so that it keeps the passage.
            if !isComic, !tour { await controller.hold(thread: thread) }
            withAnimation(.easeOut(duration: 0.25)) { passage = next }
            applyHighlights()
        }
    }

    /// Opens what every group said about the passage a thread is on.
    func openComments(on thread: ClubThread) {
        discardingDraft { openPassage(thread.anchor) }
    }

    /// The comments on the page showing: ⌥⌘C.
    func openPageComments(isWriting: Bool = false) {
        guard !groups.isEmpty else { return }
        Task {
            await openPage(isWriting: isWriting)
        }
    }

    func toggleComments() {
        if isPanelOpen { closeComments() } else { openPageComments() }
    }

    /// Closes the panel, asking first about a comment being written. The
    /// tour is nothing without it, so it closes too.
    func closeComments() {
        if tour { return close() }
        discardingDraft(then: hidePanel)
    }

    func hidePanel() {
        following?.cancel()
        withAnimation(.easeOut(duration: 0.25)) { passage = nil }
        focusComment = nil
        controller.mark(nil, tint: chrome.markTint)
        applyHighlights()
    }

    /// Does `action` now, or once whoever is writing a comment says that it
    /// may be thrown away.
    func discardingDraft(then action: @escaping () -> Void) {
        let discard = DiscardThen {
            draft.clear()
            action()
        }
        if draft.isEmpty { discard.run() } else { discarding = discard }
    }

    /// The server keeps one mark per book, everything before it being read,
    /// so the mark moves up to the newest comment here, in each group that
    /// has something new on this passage. It never moves back: the server
    /// keeps the later of the two.
    private func markRead(_ anchor: PassageAnchor) {
        let here = passageThreads(anchor)
        let unread = unreadIDs
        newComments = unread.intersection(here.flatMap { $0.thread.comments.map(\.id) })
        for group in groups {
            let comments = here.filter { $0.group.id == group.id }.flatMap(\.thread.comments)
            activity.markRead(comments, in: group.id)
            guard comments.contains(where: { unread.contains($0.id) }),
                  let newest = comments.map(\.createdAt).max()
            else { continue }
            seenUpTo[group.id] = max(seenUpTo[group.id] ?? 0, newest)
            if let book = bookID(in: group) { clubs.markSeen(bookID: book, upTo: newest, in: group) }
        }
    }

    // MARK: Following the page

    /// Another page is showing. The panel goes with it, unless a comment is
    /// being written: then it stays, and says which page that is about.
    func followPage() {
        guard let passage, !tour else { return }
        following?.cancel()
        following = Task {
            let isHere = await isOnPage(passage.anchor)
            guard !Task.isCancelled else { return }
            if isHere {
                self.passage?.whereabouts = nil
            } else if !draft.isEmpty {
                self.passage?.whereabouts = name(of: passage.anchor, at: passage.spot)
            } else {
                await openPage()
            }
        }
    }

    private func isOnPage(_ anchor: PassageAnchor) async -> Bool {
        if let page = anchor.page { return anchor.chapter == chapterNumber && pager.showing.contains(page) }
        if await controller.isDraftOnPage() { return true }
        return await threadsShowing().contains { $0.anchor.isSamePassage(as: anchor) }
    }

    /// Opens the comments on the page showing: on the first passage anyone
    /// has said something about, or else on the page itself, for the first
    /// to.
    private func openPage(isWriting: Bool = false) async {
        let first = await threadsShowing().first
        // A book has no page two people would both call page 12, so a
        // comment on one goes on its first paragraph.
        let paragraph = first == nil && !isComic ? await controller.firstParagraphOnPage() : nil
        guard !Task.isCancelled else { return }
        let anchor = first?.anchor
            ?? comicPage.map(anchor(onPage:))
            ?? paragraph.flatMap { PassageAnchor(selection: $0, chapterTitle: currentChapter) }
        if let anchor { openPassage(anchor, unmarked: paragraph, isWriting: isWriting) }
    }

    /// Threads on the page on screen with something you can read, in order.
    private func threadsShowing() async -> [ClubThread] {
        let here: [ClubThread]
        if isComic {
            here = threadsOnPage
        } else if showComments {
            let marked = await controller.markedPassagesOnPage()
            here = threads.filter { marked.contains($0.id) && !visibleComments($0).isEmpty }
        } else {
            // No marks to ask the page about, so by how far through the book.
            let end = pageEnd.spot
            here = threads.filter { thread in
                guard let spot = place(of: thread)?.spot else { return false }
                return spot >= progress && spot < end && !visibleComments(thread).isEmpty
            }
        }
        return here.sorted { (place(of: $0)?.spot ?? 0) < (place(of: $1)?.spot ?? 0) }
    }

    // MARK: Commenting

    /// ⇧⌘M: on the words selected, or on the page when there are none.
    func commentOnSelection() {
        if let comicPage {
            comment(onPage: comicPage)
        } else if let locator = controller.selection?.locator {
            comment(on: locator)
        } else {
            discardingDraft { openPageComments(isWriting: true) }
        }
    }

    func comment(on locator: Locator) {
        guard let anchor = PassageAnchor(selection: locator, chapterTitle: currentChapter) else { return }
        discardingDraft {
            controller.clearSelection()
            selectionBox = nil
            openPassage(anchor, unmarked: locator, tint: chrome.markTint, isWriting: true)
        }
    }

    func comment(onPage page: Int) {
        discardingDraft { openPassage(anchor(onPage: page), isWriting: true) }
    }

    private func anchor(onPage page: Int) -> PassageAnchor {
        PassageAnchor(
            page: page,
            chapter: chapterNumber,
            progression: pager.count > 1 ? Double(page) / Double(pager.count - 1) : nil
        )
    }

    func selected(_ hasSelection: Bool) {
        if hasSelection, !isSelecting { controller.giveKeysToPage() }
        isSelecting = hasSelection
        let box = hasSelection && !groups.isEmpty ? controller.selectionBox : nil
        guard box != selectionBox else { return }
        withAnimation(fade) { selectionBox = box }
    }

    /// Comment, just under the words selected, or over them at the foot of
    /// the page.
    @ViewBuilder
    var selectionButton: some View {
        if let selectionBox {
            let size = CGSize(width: 122, height: 36)
            let below = selectionBox.maxY + 8 + size.height / 2
            let above = selectionBox.minY - 8 - size.height / 2
            let lowest = area.height - 20 - size.height / 2
            Button(action: commentOnSelection) {
                Label("Comment", systemImage: "text.bubble")
                    .font(Token.sans(14, 480))
                    .foregroundStyle(chrome.ink)
                    .frame(width: size.width, height: size.height)
                    .shelfGlass(in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.drawn(in: Capsule()))
            .help("Comment (⇧⌘M)")
            .position(
                x: min(max(selectionBox.midX, 20 + size.width / 2), area.width - 20 - size.width / 2),
                y: below <= lowest ? below : min(max(above, 20 + size.height / 2), lowest)
            )
            .transition(.opacity)
        }
    }

    // MARK: A comic's pages

    /// Threads on the comic page or pages on screen.
    private var threadsOnPage: [ClubThread] {
        let showing = Set(pager.showing)
        return threads.filter { placedPages[$0.id].map(showing.contains) == true && !visibleComments($0).isEmpty }
    }

    /// In the corner of a page people have talked about: red with a count
    /// while any of it is unread, quiet once it is not. Shown with the bars
    /// hidden too, because knowing a page has comments is the reason to look
    /// up from it.
    @ViewBuilder
    var pageBadge: some View {
        if isComic, !isPanelOpen, let first = threadsOnPage.first {
            let comments = threadsOnPage.flatMap(visibleComments)
            let unread = unreadIDs.intersection(comments.map(\.id)).count
            Button { openComments(on: first) } label: {
                let label = HStack(spacing: 4) {
                    Image(systemName: "bubble.left.fill")
                        .font(.system(size: 11, weight: .semibold))
                    Text("\(unread > 0 ? unread : comments.count)")
                        .font(Token.sans(12, 700))
                        .monospacedDigit()
                }
                .foregroundStyle(unread > 0 ? Color.white : chrome.ink)
                .padding(.horizontal, 9)
                .frame(height: 26)
                .contentShape(Capsule())
                if unread > 0 {
                    label.background(Color.red, in: Capsule())
                } else {
                    label.shelfGlass(in: Capsule())
                }
            }
            .buttonStyle(.drawn(in: Capsule()))
            .help("Comments (⌥⌘C)")
            .accessibilityLabel(unread > 0
                ? "\(unread) unread comments on this page"
                : "\(comments.count) comments on this page")
            // Under the offer of a later place, while there is one.
            .padding(.top, laterPlace == nil ? 44 : 78)
            .padding(.trailing, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
    }
}
