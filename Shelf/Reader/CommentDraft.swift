import SwiftUI

/// The comment being written, or the one of yours being changed.
///
/// Kept by the reader rather than the panel, so that turning the page,
/// opening another passage and closing the book can all see that there is
/// something to lose.
@MainActor
@Observable
final class CommentDraft {
    /// A comment of yours whose words are being changed.
    struct Edit {
        let id: ClubComment.ID
        let original: String
        var text: String
    }

    static let mostAttachments = 4

    var text = ""
    var attachments: [PendingAttachment] = []
    var replying: CommentTarget?
    /// The group a new comment goes to, when every group is showing.
    var postTo: Membership.ID?
    var edit: Edit?

    var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Whether there is a comment to send.
    var canSend: Bool { !words.isEmpty || !attachments.isEmpty }

    /// Whether anything would be lost by throwing it all away.
    var isEmpty: Bool { !canSend && edit.map { $0.text == $0.original } ?? true }

    func clear() {
        attachments.forEach { $0.discard() }
        attachments = []
        text = ""
        replying = nil
        edit = nil
    }
}

/// What was asked for while a comment was being written, to do once the
/// comment may be thrown away.
struct DiscardThen {
    let run: () -> Void
}
