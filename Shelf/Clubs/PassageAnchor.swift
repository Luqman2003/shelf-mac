import Foundation
import ReadiumShared

/// Where in a book a comment is pointing.
///
/// Not a position. Two people in a club hold two separate files on two
/// separate servers, built at different times and possibly split into
/// chapters differently — our own pipeline rewrote every href in
/// Classroom of the Elite when it divided the volumes. A character
/// offset or a file name would have broken that afternoon.
///
/// What survives is the words. `exact` is the passage; `before` and
/// `after` disambiguate it when the same sentence appears twice. This
/// is the shape W3C's Web Annotation model calls a TextQuoteSelector,
/// and Readium already produces it: a `Locator` from a selection
/// carries `text.highlight`, `text.before` and `text.after` without
/// being asked.
///
/// A comic has no words to quote, so its anchor is a page instead:
/// `page`, counted from 0, and `chapter` when the book is a series read
/// a chapter at a time. That is only safe because a group's book is one
/// exact edition — the stamp in every chapter's ComicInfo.xml — so page
/// 12 means the same drawing to everyone holding it.
struct PassageAnchor: Codable, Hashable, Identifiable {
    /// The passage is the identity: presenting a composer for the same
    /// words twice is presenting the same composer.
    var id: String {
        if let page { return "page-\(chapter ?? -1)-\(page)" }
        return "\(exact)#\(progression ?? -1)"
    }

    /// The words. Empty for a page anchor, which has none — and the
    /// passage search finds nothing for an empty quote, so a page
    /// thread can never be drawn on a paragraph by mistake.
    let exact: String
    let before: String?
    let after: String?

    /// Hints, not identity. They narrow the search before it starts and
    /// give an order to threads that cannot be placed at all — a
    /// comment on a chapter you have not downloaded is still worth
    /// listing in the right place.
    let chapterTitle: String?
    let progression: Double?

    /// The page, from 0, for a comic.
    let page: Int?
    /// Which chapter of the series the page is in, as the shelf numbers
    /// it (`Work.seriesOrder`). Nil for a comic that is not a series.
    let chapter: Double?

    var isPage: Bool { page != nil }

    /// Whether two groups' threads are about the same passage, so the
    /// comments sheet shows them together.
    ///
    /// A page is its chapter and number. Words are their text; the same
    /// words can be in a book twice, and what comes just before them
    /// says which, where both anchors kept it.
    func isSamePassage(as other: PassageAnchor) -> Bool {
        if isPage || other.isPage {
            return page == other.page && chapter == other.chapter
        }
        guard exact == other.exact else { return false }
        let mine = (before ?? "").suffix(24)
        let theirs = (other.before ?? "").suffix(24)
        return mine.isEmpty || theirs.isEmpty || mine == theirs
    }

    /// How a page anchor is named to a person: "Chapter 12 · page 8".
    var pageLabel: String? {
        guard let page else { return nil }
        guard let chapter else { return "Page \(page + 1)" }
        let number = chapter.rounded() == chapter ? String(Int(chapter)) : String(chapter)
        return "Chapter \(number) · page \(page + 1)"
    }

    /// A comment on one page of a comic.
    init(page: Int, chapter: Double?, progression: Double?) {
        exact = ""
        before = nil
        after = nil
        chapterTitle = nil
        self.progression = progression
        self.page = page
        self.chapter = chapter
    }

    private enum CodingKeys: String, CodingKey {
        case exact, before, after, chapterTitle, progression, page, chapter
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Absent on a page anchor.
        exact = try c.decodeIfPresent(String.self, forKey: .exact) ?? ""
        before = try c.decodeIfPresent(String.self, forKey: .before)
        after = try c.decodeIfPresent(String.self, forKey: .after)
        chapterTitle = try c.decodeIfPresent(String.self, forKey: .chapterTitle)
        progression = try c.decodeIfPresent(Double.self, forKey: .progression)
        page = try c.decodeIfPresent(Int.self, forKey: .page)
        chapter = try c.decodeIfPresent(Double.self, forKey: .chapter)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if !exact.isEmpty { try c.encode(exact, forKey: .exact) }
        try c.encodeIfPresent(before, forKey: .before)
        try c.encodeIfPresent(after, forKey: .after)
        try c.encodeIfPresent(chapterTitle, forKey: .chapterTitle)
        try c.encodeIfPresent(progression, forKey: .progression)
        try c.encodeIfPresent(page, forKey: .page)
        try c.encodeIfPresent(chapter, forKey: .chapter)
    }

    /// Builds an anchor from what Readium hands back for a selection.
    init?(selection locator: Locator, chapterTitle: String?) {
        // Flattened, because `text.highlight` is the raw
        // `selection.toString()`: it carries whatever line breaks and
        // runs of spaces the XHTML source happened to have between the
        // words. A quote with a newline in the middle of it is a quote
        // that the search service will never find again, which is how a
        // comment on a whole paragraph came back as "not found in your
        // copy" while its own highlight was on screen.
        guard
            let exact = locator.text.highlight?.flattened,
            !exact.isEmpty
        else { return nil }

        self.exact = exact
        before = locator.text.before?.flattened
        after = locator.text.after?.flattened
        self.chapterTitle = chapterTitle
        progression = locator.locations.totalProgression
        page = nil
        chapter = nil
    }
}

/// One passage and everything said about it.
struct ClubThread: Codable, Hashable, Identifiable {
    let id: String
    let anchor: PassageAnchor
    let createdAt: Double
    let comments: [ClubComment]

    /// The comment a reply hangs under: the first one up its chain that
    /// answers nothing. Nil for a comment on the passage itself, and for
    /// a reply whose comment has gone, which then stands on its own.
    static func root(of comment: ClubComment, in byID: [String: ClubComment]) -> String? {
        guard var parent = comment.replyTo.flatMap({ byID[$0] }) else { return nil }
        var hops = 0
        while let up = parent.replyTo.flatMap({ byID[$0] }), hops < 32 {
            parent = up
            hops += 1
        }
        return parent.id
    }

    /// The comments by id, for walking replies up to their roots.
    var commentsByID: [String: ClubComment] {
        Dictionary(comments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

struct ClubComment: Codable, Hashable, Identifiable {
    let id: String
    let body: String
    let author: String
    let createdAt: Double
    /// When it was last rewritten, or nil if it never was.
    ///
    /// Shown, rather than kept quiet: a conversation where someone's
    /// words can silently become different words is a worse thing than
    /// a small label.
    let editedAt: Double?
    /// Whether these are your own words — the server's answer, not a
    /// comparison of display names, which two members are free to pick
    /// the same.
    ///
    /// Both are optional so a club host a version behind still decodes.
    /// `mine` defaulting to false there means the edit and delete
    /// actions are not offered, which is the safe way round: the server
    /// refuses them anyway.
    let mine: Bool?
    /// Someone else's, written since you last opened this book's
    /// comments. Nil from a server a version behind, which reads as
    /// nothing new.
    let new: Bool?
    /// Who wrote it, within this group only: what blocking is keyed by.
    /// Nil once they have left, and from a server a version behind.
    var authorId: String?
    /// Their colour in the group, an index into `Identity.all`.
    var color: Int?
    var photo: String?
    /// The comment this answers, for a reply. Nil for a comment on the
    /// passage itself, and for everything from an older server, where
    /// every comment on a passage reads as one conversation.
    var replyTo: String?
    var likes: Int?
    var liked: Bool?
    /// Photos, videos and GIFs. Nil from a server without them.
    var attachments: [CommentAttachment]?

    var isMine: Bool { mine ?? false }
    var isNew: Bool { new ?? false }
    var wasEdited: Bool { editedAt != nil }
}

/// A photo, a video or a GIF on a comment.
///
/// The `url` is relative to the group server's `club/` path, and the
/// file behind it is only handed to members: it is fetched with the
/// member token, never opened as a bare link.
struct CommentAttachment: Codable, Hashable, Identifiable {
    let kind: String
    let id: String
    var width: Int?
    var height: Int?
    /// Seconds, for a video.
    var duration: Double?
    var url: String?

    var isGIF: Bool { kind == "gif" }
    var isVideo: Bool { kind == "video" }

    /// Width over height, from what the server was told, else square.
    var aspect: CGFloat {
        guard let width, let height, width > 0, height > 0 else { return 1 }
        return CGFloat(width) / CGFloat(height)
    }
}

private extension String {
    /// One line, single-spaced: what the reader sees rather than what
    /// the markup says.
    var flattened: String {
        components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
