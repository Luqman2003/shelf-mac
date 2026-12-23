import ReadiumNavigator
import ReadiumShared
import SwiftUI

/// The groups' threads: fetching them, finding their passages in this copy,
/// marking those on the page, and keeping up with what the panel changes.
extension BookReader {
    // MARK: Loading

    /// The group's threads for a comic.
    ///
    /// No searching: a page anchor says which page it is on. The group's
    /// book is the whole series, so the threads come back for every
    /// chapter, and only this chapter's are placed.
    func loadComicThreads() async {
        if await loadGroups() { placeComicThreads() }
    }

    func loadThreads(for publication: Publication) async {
        if isComic {
            await loadComicThreads()
            return
        }
        guard await loadGroups() else { return }
        await place(threads, in: publication)
        // Once the marks exist, so a click on one opens what was said about
        // it instead of hiding the bars.
        controller.observeHighlightClicks { id in
            if let thread = threads.first(where: { $0.id == id }) { openComments(on: thread) }
        }
    }

    /// Finds every group reading this edition and fetches what each has
    /// said, into one list. False when no group is reading it.
    ///
    /// One request per group, for the whole book: asking per chapter
    /// would tell each host where you are and when.
    @discardableResult
    func loadGroups() async -> Bool {
        guard let ref = store.work(id: work.id)?.sourceRef ?? work.sourceRef else { return false }
        var found = clubs.memberships(forSourceRef: ref)
        if found.isEmpty, let one = clubs.membership(forSourceRef: ref) { found = [one] }
        found.removeAll(where: \.needsRejoining)
        guard !found.isEmpty else { return false }
        groups = found

        var fetched: [ClubThread] = []
        var owners: [String: Membership.ID] = [:]
        for group in found {
            // What a group's server can do — likes, pictures, GIFs — is
            // learned from the group; ask once if this Mac has not.
            if clubs.features[group.id] == nil { _ = try? await clubs.refresh(group) }
            guard
                let theirs = try? await ClubClient(host: group.host)
                    .threads(clubID: group.clubID, token: group.token, bookID: bookID(in: group))
            else { continue }
            fetched += theirs
            for thread in theirs { owners[thread.id] = group.id }
        }
        threads = fetched
        threadGroups = owners
        return true
    }

    /// Every group's threads on one passage, with their groups.
    func passageThreads(_ anchor: PassageAnchor) -> [PassageThread] {
        threads.compactMap { thread in
            guard thread.anchor.isSamePassage(as: anchor),
                  let id = threadGroups[thread.id],
                  let group = groups.first(where: { $0.id == id })
            else { return nil }
            return PassageThread(thread: thread, group: group)
        }
    }

    /// This copy's book in a group, when the group has one per book.
    func bookID(in group: Membership) -> String? {
        guard let ref = store.work(id: work.id)?.sourceRef ?? work.sourceRef else { return nil }
        return clubs.book(forSourceRef: ref, in: group)?.id
    }

    // MARK: Placing

    private func place(_ threads: [ClubThread], in publication: Publication) async {
        for thread in threads where placed[thread.id] == nil {
            if let locator = await PassageResolver.locate(thread.anchor, in: publication) {
                placed[thread.id] = locator
            }
        }
        applyHighlights()
    }

    /// This chapter, as the series numbers it.
    var chapterNumber: Double? { store.work(id: work.id)?.seriesOrder ?? work.seriesOrder }

    private func placeComicThreads() {
        placedPages = threads.reduce(into: [:]) { pages, thread in
            guard let page = thread.anchor.page, thread.anchor.chapter == chapterNumber, page < pager.count else { return }
            pages[thread.id] = page
        }
    }

    /// A thread's comments less anyone you have blocked in its group: the
    /// same ones the panel lists, so a badge’s count is the panel’s.
    func visibleComments(_ thread: ClubThread) -> [ClubComment] {
        guard let group = threadGroups[thread.id] else { return thread.comments }
        return clubs.visibleComments(of: thread, in: group)
    }

    /// Comments by others you have not seen: new by the server's count
    /// and not read in this sitting. Never a blocked person's.
    var unreadIDs: Set<String> {
        var ids: Set<String> = []
        for thread in threads {
            let seen = threadGroups[thread.id].flatMap { seenUpTo[$0] } ?? 0
            for comment in visibleComments(thread) where comment.isNew && !comment.isMine && comment.createdAt > seen {
                ids.insert(comment.id)
            }
        }
        return ids
    }

    /// Marks every placed passage the way Settings › Reader says, or
    /// none with comments turned off in Reading options. The passage whose
    /// comments are open is filled in and ringed.
    func applyHighlights() {
        guard showComments else {
            controller.apply(decorations: [])
            return
        }
        var open: Set<String> = []
        if let passage { open = Set(passageThreads(passage.anchor).map(\.id)) }
        let tint = chrome.markTint, line = chrome.markLine
        // A passage only blocked people talked about is left unmarked:
        // there would be nothing to read under it.
        let readable = Set(threads.filter { !visibleComments($0).isEmpty }.map(\.id))
        let decorations = placed.filter { readable.contains($0.key) }.map { id, locator in
            let active = open.contains(id)
            let style: Decoration.Style = switch commentMarker {
            case .highlight: .highlight(tint: tint, isActive: active)
            case .underline: .underline(tint: active ? tint : line, isActive: active)
            case .halfHighlight: Decoration.Style(
                    id: .halfHighlight,
                    config: Decoration.Style.HighlightConfig(tint: tint, isActive: active)
                )
            }
            return Decoration(id: id, locator: locator, style: style)
        }
        controller.apply(decorations: decorations)
    }

    // MARK: Keeping up with the panel

    /// A thread the panel started or changed: kept, placed and drawn.
    func threadChanged(_ thread: ClubThread, in group: Membership) {
        // From here the thread's own highlight marks it.
        controller.mark(nil, tint: chrome.markTint)
        threadGroups[thread.id] = group.id
        if let index = threads.firstIndex(where: { $0.id == thread.id }) {
            threads[index] = thread
        } else {
            threads.append(thread)
        }
        if isComic {
            placeComicThreads()
        } else if let publication {
            Task { await place([thread], in: publication) }
        }
    }

    /// Reads a group's threads again.
    ///
    /// After a delete, rather than striking the comment out of its
    /// thread, because the thread may not have survived it: a thread is
    /// a passage plus what was said about it, and the last comment takes
    /// the passage with it. The highlight on the page has to go at the
    /// same moment, which is what this also does.
    func reload(_ group: Membership) async {
        guard
            let fetched = try? await ClubClient(host: group.host)
                .threads(clubID: group.clubID, token: group.token, bookID: bookID(in: group))
        else { return }
        threads = threads.filter { threadGroups[$0.id] != group.id } + fetched
        for thread in fetched { threadGroups[thread.id] = group.id }
        let live = Set(threads.map(\.id))
        threadGroups = threadGroups.filter { live.contains($0.key) }
        placed = placed.filter { live.contains($0.key) }
        if isComic {
            placeComicThreads()
        } else if let publication {
            await place(fetched, in: publication)
        }
    }

    /// Likes a comment, or takes the like back: shown at once, then set
    /// to the server's count, or put back if the server said no.
    func like(_ target: CommentTarget) {
        let on = !(target.comment.liked ?? false)
        let before = target.comment.likes ?? 0
        setLike(target, likes: max(0, before + (on ? 1 : -1)), liked: on)
        let group = target.group
        Task {
            do {
                let result = try await ClubClient(host: group.host)
                    .like(commentID: target.comment.id, token: group.token, on: on)
                setLike(target, likes: result.likes, liked: result.liked)
            } catch {
                setLike(target, likes: before, liked: !on)
            }
        }
    }

    private func setLike(_ target: CommentTarget, likes: Int, liked: Bool) {
        guard let index = threads.firstIndex(where: { $0.id == target.thread.id }) else { return }
        let thread = threads[index]
        threads[index] = ClubThread(
            id: thread.id,
            anchor: thread.anchor,
            createdAt: thread.createdAt,
            comments: thread.comments.map { comment in
                guard comment.id == target.comment.id else { return comment }
                var changed = comment
                changed.likes = likes
                changed.liked = liked
                return changed
            }
        )
    }
}
