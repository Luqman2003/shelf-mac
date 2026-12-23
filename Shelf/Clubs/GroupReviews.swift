import SwiftUI

// MARK: - Writing one

/// Your review of a group book, written for the group: whole stars,
/// which the group always sees, and words, which it sees when you share
/// them.
///
/// Others' reviews open to you once yours is in, so nobody's opinion
/// colours yours before you have one. The review also goes on your own
/// copy of the book, when this Mac has it: one book, one review.
struct GroupReviewEditor: View {
    let membership: Membership
    let book: GroupBook
    let groupName: String

    @Environment(LibraryStore.self) private var library
    @Environment(ClubStore.self) private var clubs
    @Environment(\.dismiss) private var dismiss

    @State private var stars = 0
    @State private var text = ""
    @State private var shareWords = true
    @State private var saving = false
    @State private var error: String?
    private var mine: GroupBook.Reader? { book.readers.first(where: \.isYou) }

    /// Your copy on this Mac. A series is reviewed as a whole by the
    /// group, which no one chapter on the shelf stands for.
    private var copy: Work? {
        guard let title = ProfileTitle.forSourceRef(book.sourceRef, in: library), !title.isSeries else { return nil }
        return library.work(id: title.artwork.id) ?? title.artwork
    }

    var body: some View {
        ReviewPage(
            eyebrow: groupName, title: book.title, author: book.author.isEmpty ? nil : book.author,
            stars: $stars, text: $text, needsStars: true, isSaving: saving, problem: error
        ) {
            CoverTile(
                title: book.title,
                kindLabel: copy?.kind.label ?? "Book",
                author: book.author.isEmpty ? nil : book.author,
                artworkURL: copy?.displayCoverURL ?? book.coverURL.flatMap(URL.init(string:)),
                seed: coverSeed(book.title)
            )
        } sharing: {
            sharing
        } save: {
            save()
        }
        .onAppear(perform: start)
    }

    private var sharing: some View {
        Toggle(isOn: $shareWords) {
            VStack(alignment: .trailing, spacing: 2) {
                Text("Share words with group")
                    .font(Token.sans(14, 540))
                    .tracking(-0.14)
                    .foregroundStyle(Token.text)
                Text("Rating is always shared")
                    .font(Token.sans(11, 340))
                    .foregroundStyle(Token.textMuted)
            }
        }
        .toggleStyle(ShelfSwitchStyle())
        .fixedSize()
    }

    /// From what you gave the group if you did, or else from what you wrote
    /// on your own copy, which becomes it.
    private func start() {
        let rating = mine?.reviewed == true ? mine?.rating : (mine?.rating ?? copy?.rating)
        stars = Int((rating ?? 0).rounded())
        text = mine?.review ?? copy?.review ?? ""
        shareWords = mine?.reviewed == true ? (mine?.sharesWords ?? true) : true
    }

    private func save() {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        saving = true
        error = nil
        Task {
            do {
                try await ClubClient(host: membership.host).review(
                    bookID: book.id, token: membership.token,
                    rating: Double(stars), text: words, shareWords: shareWords
                )
                if let copy {
                    library.setReview(words.isEmpty ? nil : words, rating: Double(stars), for: copy.id)
                }
                _ = try? await clubs.refresh(membership)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            saving = false
        }
    }
}

// MARK: - Everyone's

/// "Reviews": the group's average, each review, and who has yet to
/// write one. While a book is open, yours has to be in first.
struct ReviewBoard: View {
    let membership: Membership
    let bookID: GroupBook.ID
    @Binding var state: GroupState?

    @Environment(ClubStore.self) private var clubs

    @State private var writing: GroupBook?
    @State private var moving = false
    @State private var error: String?

    private var book: GroupBook? {
        (state?.books ?? []).first { $0.id == bookID }
            ?? (state?.finished ?? []).first { $0.id == bookID }
            ?? clubs.books[membership.id]?.first { $0.id == bookID }
    }

    private var isHost: Bool { state?.isHost ?? membership.isOwner }
    private var groupName: String { state?.club.name ?? membership.clubName }
    private var hostName: String { state?.members.first(where: \.isOwner)?.displayName ?? "the host" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PageHeader { EmptyView() }

                if let book {
                    content(book)
                } else if let error {
                    Notice(text: error, actionTitle: "Try again") { Task { await load() } }
                } else {
                    LoadingLine()
                }
            }
            .pageColumn(Token.Width.column)
        }
        .shelfScreen()
        .refreshable { await load() }
        .menuCommand(.refresh) { Task { await load() } }
        .task { await load() }
        .cover(item: $writing, onDismiss: { Task { await load() } }) { book in
            GroupReviewEditor(membership: membership, book: book, groupName: groupName)
        }
    }

    @ViewBuilder
    private func content(_ book: GroupBook) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Reviews")
            Text(book.title)
                .font(Token.sans(30, 540))
                .tracking(-0.9)
                .foregroundStyle(Token.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }

        let mine = book.readers.first(where: \.isYou)
        let locked = book.status == "open" && mine != nil && mine?.reviewed != true

        if locked {
            lockedPanel(book)
        } else {
            ReviewSummary(book: book)
            if let error {
                Notice(text: error)
            }
            GroupReviewRows(book: book, group: membership.id) { writing = book }
            footer(book)
        }
    }

    // MARK: Pieces

    /// Before yours is in: the others are not shown, and why.
    private func lockedPanel(_ book: GroupBook) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "lock")
                    .font(.system(size: 16, weight: .medium))
                Text("\(book.reviewed ?? 0) of \(book.readers.count) reviewed so far")
                    .textStyle(.headline)
            }
            .foregroundStyle(Token.text)
            Text("Add your review to see everyone else’s.")
                .textStyle(.subhead)
                .foregroundStyle(Token.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            Button("Write your review") { writing = book }
                .buttonStyle(.shelf(.primary, fullWidth: false))
                .padding(.top, 4)
        }
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Hairline() }
        .overlay(alignment: .bottom) { Hairline() }
    }

    @ViewBuilder
    private func footer(_ book: GroupBook) -> some View {
        if book.status == "open" {
            let waiting = book.readers.filter { $0.reviewed != true }.map(\.displayName)
            if isHost {
                VStack(spacing: 10) {
                    Button(moving ? "Moving…" : "Move to Finished together") { move(book) }
                        .buttonStyle(.shelf(.primary, fullWidth: false))
                        .disabled(moving)
                    if !waiting.isEmpty {
                        Text(waiting.count == 1
                             ? "\(waiting[0]) hasn’t reviewed yet, and can still add one after it moves."
                             : "\(ListFormatter.localizedString(byJoining: waiting)) haven’t reviewed yet, and can still add theirs after it moves.")
                            .textStyle(.subhead)
                            .foregroundStyle(Token.textMuted)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
            } else {
                Text("Moves to Finished together once everyone has reviewed, or when \(hostName) moves it.")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        } else if let at = book.finishedAt {
            Text("Finished together \(Date(timeIntervalSince1970: at / 1000).formatted(date: .long, time: .omitted)).")
                .textStyle(.subhead)
                .foregroundStyle(Token.textMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: Doing things

    private func move(_ book: GroupBook) {
        moving = true
        Task {
            do {
                try await ClubClient(host: membership.host).setFinished(true, bookID: book.id, token: membership.token)
                await load()
            } catch {
                self.error = error.localizedDescription
            }
            moving = false
        }
    }

    private func load() async {
        do {
            state = try await clubs.refresh(membership)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - The reviews themselves

/// "4.5 ★★★★★ 4 of 5 reviewed".
struct ReviewSummary: View {
    let book: GroupBook

    var body: some View {
        HStack(spacing: 16) {
            if let average = book.averageRating {
                // Always one decimal, as "4.5" or "4.0".
                Text(average.formatted(.number.precision(.fractionLength(1))))
                    .font(Token.sans(45, 540))
                    .tracking(-0.14)
                    .foregroundStyle(Token.text)
                    // As tall as the figure, with no line spacing round it.
                    .frame(height: 45)
            }
            VStack(alignment: .leading, spacing: 6) {
                if let average = book.averageRating {
                    StarGlyphs(rating: (average * 2).rounded() / 2, size: 16)
                }
                Text("\(book.reviewed ?? 0) of \(book.readers.count) reviewed")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
            }
        }
    }
}

/// Each review of a group book, then who has yet to write one: on the
/// board, and on the page of a book the group finished together.
struct GroupReviewRows: View {
    let book: GroupBook
    let group: Membership.ID
    /// Opens yours, to write or to change.
    let write: () -> Void

    @Environment(ClubStore.self) private var clubs
    @State private var expanded: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            ForEach(book.readers.filter { $0.reviewed == true }, id: \.memberId) { reader in
                review(reader)
            }
            ForEach(book.readers.filter { $0.reviewed != true }, id: \.memberId) { reader in
                waiting(reader)
            }
        }
    }

    private func review(_ reader: GroupBook.Reader) -> some View {
        let words = (reader.review ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let long = words.count > 240 || words.contains("\n")
        let open = expanded.contains(reader.memberId)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ColourDot(face(reader), size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(reader.isYou ? "You" : reader.displayName)
                        .textStyle(.headline)
                        .foregroundStyle(Token.text)
                    if let at = reader.reviewedAt {
                        Text(Self.when(at))
                            .font(Token.sans(12, 340))
                            .foregroundStyle(Token.textMuted)
                    }
                }
                Spacer(minLength: 8)
                if let rating = reader.rating {
                    StarGlyphs(rating: rating, size: 13)
                }
            }

            // Their stars stay: the average above counts them, and would
            // not add up without them.
            if clubs.isBlocked(reader.memberId, in: group) {
                Text("You blocked \(reader.displayName), so their review is hidden")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else if words.isEmpty {
                Text("Rated without words")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
            } else {
                Text(words)
                    .font(Token.sans(15, 400))
                    .lineSpacing(15 * 0.65 - 4)
                    .foregroundStyle(Token.text)
                    .lineLimit(long && !open ? 4 : nil)
                    .fixedSize(horizontal: false, vertical: true)
                if long {
                    TextLink(open ? "Show less" : "Read more") {
                        if open { expanded.remove(reader.memberId) } else { expanded.insert(reader.memberId) }
                    }
                    .padding(.vertical, -10)
                }
            }

            if reader.isYou {
                HeaderPill("Edit yours") { write() }
                    .padding(.vertical, -4)
            }
        }
        .padding(.vertical, 18)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func face(_ reader: GroupBook.Reader) -> Face {
        guard let membership = clubs.memberships.first(where: { $0.id == group }) else {
            return Face(index: reader.colorIndex, isYou: reader.isYou)
        }
        return clubs.face(reader, in: membership, initials: false)
    }

    private func waiting(_ reader: GroupBook.Reader) -> some View {
        HStack(spacing: 12) {
            Circle()
                .strokeBorder(Identity.color(reader.colorIndex), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                .frame(width: 28, height: 28)
            Text(reader.isYou ? "You haven’t reviewed yet" : "\(reader.displayName) hasn’t reviewed yet")
                .textStyle(.subhead)
                .foregroundStyle(Token.textMuted)
            Spacer(minLength: 8)
            if reader.isYou {
                HeaderPill("Write yours") { write() }
            }
        }
        .padding(.vertical, 18)
        .overlay(alignment: .bottom) { Hairline() }
    }

    /// "Yesterday", "3 days ago".
    private static func when(_ milliseconds: Double) -> String {
        let date = Date(timeIntervalSince1970: milliseconds / 1000)
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.relative(presentation: .named))
    }
}
