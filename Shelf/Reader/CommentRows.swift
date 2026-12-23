import SwiftUI

/// A comment on the passage, with its replies.
struct CommentItem: Identifiable {
    let target: CommentTarget
    let replies: [CommentTarget]
    var id: String { target.id }

    func contains(_ comment: ClubComment.ID) -> Bool {
        id == comment || replies.contains { $0.id == comment }
    }

    /// A thread's comments, each reply under the one it answers.
    static func build(from comments: [ClubComment], in entry: PassageThread) -> [CommentItem] {
        let byID = entry.thread.commentsByID
        let targets = comments.map { CommentTarget(comment: $0, thread: entry.thread, group: entry.group) }
        let replies = Dictionary(grouping: targets) { ClubThread.root(of: $0.comment, in: byID) }
        return (replies[nil] ?? []).map { top in
            CommentItem(
                target: top,
                replies: (replies[top.id] ?? []).sorted { $0.comment.createdAt < $1.comment.createdAt }
            )
        }
    }
}

/// What every row needs from the panel it is in.
struct CommentContext {
    let palette: ReaderPalette
    /// Whether to say which group a comment is in.
    let namesGroups: Bool
    let newComments: Set<String>
    let focus: String?
    let draft: CommentDraft
    let like: (CommentTarget) -> Void
    let report: (CommentTarget) -> Void
    let delete: (CommentTarget) -> Void
    /// Sends the words changed in `draft.edit`.
    let save: (CommentTarget) -> Void
}

/// A comment and its replies: the first, then the rest behind "View more
/// replies". A branch runs from the comment's photo to each reply, so a
/// thread reads as one.
struct CommentBlock: View {
    let item: CommentItem
    let isExpanded: Bool
    let expand: () -> Void
    let context: CommentContext

    @Environment(ClubStore.self) private var clubs

    private static let photo: CGFloat = 32

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CommentRow(target: item.target, photo: Self.photo, context: context)
                .id(item.id)
            if !item.replies.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(isExpanded ? item.replies : Array(item.replies.prefix(1))) { reply in
                        CommentRow(target: reply, photo: 24, context: context)
                            .id(reply.id)
                    }
                    if !isExpanded, item.replies.count > 1 { more(item.replies.count - 1) }
                }
                .padding(.leading, Self.photo + 12)
                // Clear of the comment's own heart.
                .padding(.trailing, clubs.features[item.target.group.id]?.likes == true ? 40 : 0)
            }
        }
        .overlayPreferenceValue(BranchEnds.self) { ends in
            GeometryReader { proxy in
                // The comment's own photo is where the branch starts, not an end.
                ThreadBranch(ends: ends.dropFirst().map { proxy[$0] }, parentSize: Self.photo)
                    .stroke(branchColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// Solid, never translucent, because the branch's pieces overlap and a
    /// see-through line shows darker where they do.
    private var branchColor: Color {
        context.palette.bg.mix(with: context.palette.ink, by: context.palette.isDark ? 0.2 : 0.15)
    }

    private func more(_ count: Int) -> some View {
        Button(action: expand) {
            Text("View \(count) more \(count == 1 ? "reply" : "replies")")
                .font(Token.sans(13, 540))
                .foregroundStyle(context.palette.muted)
                .anchorPreference(key: BranchEnds.self, value: .leading) { [$0] }
                .contentShape(Rectangle())
        }
        .buttonStyle(.icon)
    }
}

/// One comment: who, which group and when; the words; anything attached;
/// Reply. ··· shows under the pointer, with what a right-click has too.
private struct CommentRow: View {
    let target: CommentTarget
    let photo: CGFloat
    let context: CommentContext

    @Environment(ClubStore.self) private var clubs

    private var comment: ClubComment { target.comment }
    private var palette: ReaderPalette { context.palette }
    private var features: GroupState.Features? { clubs.features[target.group.id] }
    private var isEditing: Bool { context.draft.edit?.id == comment.id }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ColourDot(clubs.face(comment, in: target.group), size: photo)
                // Where the branch meets a reply: the photo's middle,
                // whatever the words beside it wrap to.
                .anchorPreference(key: BranchEnds.self, value: .leading) { [$0] }
            words
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .revealOnHover {
                    if !actions.isEmpty, !isEditing {
                        DropdownMenuButton(title: "More", actions: actions) {
                            MoreGlyph(ink: palette.ink, hover: palette.line)
                        }
                            .background(palette.bg, in: Circle())
                            .offset(x: 8, y: -6)
                    }
                }
            heart
        }
        .background { if comment.id == context.focus { wash } }
        .contentShape(Rectangle())
        .rightClickMenu(actions)
    }

    /// The comment Activity opened the book at: a wash of the accent that
    /// reaches a little past it on every side.
    private var wash: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(palette.accentFill.opacity(0.08))
            .padding(-8)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            heading
            if isEditing {
                CommentEditor(comment: comment, context: context) { context.save(target) }
            } else if !comment.body.isEmpty {
                Text(comment.body)
                    .font(Token.sans(15, 340))
                    .lineSpacing(4)
                    .foregroundStyle(palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let attachments = comment.attachments, !attachments.isEmpty {
                CommentAttachments(attachments: attachments, group: target.group, palette: palette)
            }
            if !isEditing, features?.replies == true {
                Button { context.draft.replying = target } label: {
                    Text("Reply")
                        .font(Token.sans(13, 540))
                        .foregroundStyle(palette.muted)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.icon)
                .padding(.top, 2)
            }
        }
    }

    private var heading: some View {
        let details = [
            context.namesGroups ? target.group.clubName : nil,
            CommentAge.text(comment.createdAt),
            comment.wasEdited ? "edited" : nil,
        ].compactMap(\.self).joined(separator: " · ")
        let name = Text(comment.author).font(Token.sans(13, 540)).foregroundStyle(palette.ink)
        return HStack(spacing: 6) {
            Text("\(name) · \(details)")
                .font(Token.sans(13, 340))
                .foregroundStyle(palette.muted)
                .lineLimit(1)
            if context.newComments.contains(comment.id) {
                Text("New")
                    .font(Token.sans(10, 540))
                    .foregroundStyle(palette.onAccent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(palette.accentFill, in: Capsule())
            }
        }
    }

    /// How many have liked it, in the accent once you have.
    @ViewBuilder
    private var heart: some View {
        if features?.likes == true {
            let isLiked = comment.liked ?? false
            let likes = comment.likes ?? 0
            Button { context.like(target) } label: {
                VStack(spacing: 2) {
                    Image(systemName: isLiked ? "heart.fill" : "heart")
                        .font(.system(size: 16))
                    Text(likes > 0 ? "\(likes)" : " ")
                        .font(Token.sans(11, 540))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .foregroundStyle(isLiked ? palette.accent : palette.muted)
                .frame(width: 28)
                .padding(.top, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.icon)
            .accessibilityLabel(isLiked ? "Unlike" : "Like")
            .accessibilityValue(likes == 1 ? "1 like" : "\(likes) likes")
        }
    }

    /// Your own can be edited or deleted, anyone else's reported.
    private var actions: [DropdownAction] {
        if comment.isMine {
            return [
                DropdownAction(label: "Edit", systemImage: "pencil") {
                    context.draft.edit = .init(id: comment.id, original: comment.body, text: comment.body)
                },
                DropdownAction(label: "Delete", systemImage: "trash", destructive: true) { context.delete(target) },
            ]
        }
        guard let author = comment.authorId else { return [] }
        let report = DropdownAction(label: "Report \(comment.author)…", systemImage: "exclamationmark.bubble") {
            context.report(target)
        }
        // Asks nothing first: it is undone from the group's members.
        let block = DropdownAction(label: "Block \(comment.author)", systemImage: "hand.raised", destructive: true) {
            clubs.setBlocked(true, memberID: author, in: target.group.id)
        }
        return features?.reports == true ? [report, block] : [block]
    }
}

/// The words of a comment of yours, being changed.
private struct CommentEditor: View {
    let comment: ClubComment
    let context: CommentContext
    let save: () -> Void

    @FocusState private var isFocused: Bool

    private var palette: ReaderPalette { context.palette }

    private var text: Binding<String> {
        Binding(get: { context.draft.edit?.text ?? "" }, set: { context.draft.edit?.text = $0 })
    }

    private var canSave: Bool {
        let words = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return (!words.isEmpty || comment.attachments?.isEmpty == false) && words != comment.body
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            CommentField(text: text, lines: 8, palette: palette) { if canSave { save() } }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(palette.fill, in: RoundedRectangle(cornerRadius: 12))
                .focused($isFocused)
                .onAppear { isFocused = true }
            HStack(spacing: 18) {
                Button("Cancel") { context.draft.edit = nil }
                    .foregroundStyle(palette.muted)
                Button("Save", action: save)
                    .foregroundStyle(canSave ? palette.accent : palette.muted)
                    .disabled(!canSave)
            }
            .font(Token.sans(13, 540))
            .buttonStyle(.icon)
        }
    }
}

/// One picture at its own shape, in the design's 220-point frame; two or
/// more as a row of squares.
private struct CommentAttachments: View {
    let attachments: [CommentAttachment]
    let group: Membership
    let palette: ReaderPalette

    var body: some View {
        let source = MediaSource(host: group.host, token: group.token)
        Group {
            if attachments.count == 1, let only = attachments.first {
                let width: CGFloat = only.isGIF ? 200 : 220
                // The design's 200 × 150 GIF and 220 × 140 photo, until the
                // file says otherwise.
                let shape: CGFloat = only.width == nil ? (only.isGIF ? 1.333 : 1.571) : only.aspect
                tile(0, source: source, width: width, height: min(max(width / shape, 110), 260))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(attachments.indices, id: \.self) { tile($0, source: source, width: 132, height: 132) }
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    private func tile(_ index: Int, source: MediaSource, width: CGFloat, height: CGFloat) -> some View {
        CommentAttachmentView(attachments: attachments, index: index, source: source, palette: palette, width: width, height: height)
    }
}

enum CommentAge {
    /// "now", "12m", "2h", "3d", "5w", "1y".
    static func text(_ milliseconds: Double) -> String {
        let seconds = max(0, Date().timeIntervalSince1970 - milliseconds / 1000)
        return switch seconds {
        case ..<60: "now"
        case ..<3600: "\(Int(seconds / 60))m"
        case ..<86400: "\(Int(seconds / 3600))h"
        case ..<(7 * 86400): "\(Int(seconds / 86400))d"
        case ..<(365 * 86400): "\(Int(seconds / (7 * 86400)))w"
        default: "\(Int(seconds / (365 * 86400)))y"
        }
    }
}

/// Up to three people who have commented, their photos overlapping.
struct CommentFaces: View {
    let items: [CommentItem]
    let size: CGFloat
    let rim: Color

    @Environment(ClubStore.self) private var clubs

    var body: some View {
        var seen: Set<String> = []
        let people = items.flatMap { [$0.target] + $0.replies }.filter {
            seen.insert("\($0.group.id)|\($0.comment.authorId ?? $0.comment.author)").inserted
        }
        return HStack(spacing: -size / 4) {
            ForEach(people.prefix(3)) { target in
                ColourDot(clubs.face(target.comment, in: target.group), size: size - 4)
                    .padding(2)
                    .background(rim, in: Circle())
            }
        }
        .accessibilityHidden(true)
    }
}

/// Where a thread's branch ends: the middle of each reply's photo, and
/// of "View more replies", reported by the row itself.
private struct BranchEnds: PreferenceKey {
    static let defaultValue: [Anchor<CGPoint>] = []
    static func reduce(value: inout [Anchor<CGPoint>], nextValue: () -> [Anchor<CGPoint>]) {
        value.append(contentsOf: nextValue())
    }
}

/// A thread's branch, in the comment block's own space: a line down from
/// 6 under the parent's photo, curving (radius 10) into each end and
/// stopping 6 short of it. It stops at the last end, never below.
private struct ThreadBranch: Shape {
    let ends: [CGPoint]
    let parentSize: CGFloat
    var radius: CGFloat = 10
    var gap: CGFloat = 6

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let x = parentSize / 2
        let top = parentSize + gap
        guard let last = ends.map(\.y).max(), last - radius > top else { return path }
        path.move(to: CGPoint(x: x, y: top))
        path.addLine(to: CGPoint(x: x, y: last - radius))
        for end in ends where end.y - radius >= top && end.x - gap > x + radius {
            path.move(to: CGPoint(x: x, y: end.y - radius))
            path.addQuadCurve(to: CGPoint(x: x + radius, y: end.y), control: CGPoint(x: x, y: end.y))
            path.addLine(to: CGPoint(x: end.x - gap, y: end.y))
        }
        return path
    }
}
