import ReadiumShared
import SwiftUI

/// The Final's book page: the cover and what it is, the one thing to do
/// next (Add to shelf, or Continue), its tags and blurb, and its chapters.
///
/// One page for a book on your shelf and for one you are looking at in a
/// catalog. The catalog's copy turns into the shelf's the moment it is
/// added, so the page changes under you from Add to shelf to Read rather
/// than sending you somewhere else.
struct BookPage: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ClubStore.self) private var clubs
    @Environment(ProfileBackup.self) private var backup: ProfileBackup?
    @Environment(\.dismiss) private var dismiss

    /// The shelf's book this page was opened on.
    private let workID: Work.ID?
    /// The catalog's entry this page was opened on, and where it is.
    private let entry: OPDSEntry?
    private let catalog: CatalogSource?
    /// The group this page was opened from, whose average it shows first.
    private let group: Membership.ID?

    init(work: Work, group: Membership.ID? = nil) {
        workID = work.id
        entry = nil
        catalog = nil
        self.group = group
    }

    init(entry: OPDSEntry, from source: CatalogSource) {
        workID = nil
        self.entry = entry
        catalog = source
        group = nil
    }

    enum Adding: Equatable {
        case idle, working
        case failed(String)
    }

    @State private var adding: Adding = .idle
    /// The shelf's copy being made from the catalog's, so Add to can put
    /// it in a collection before its download is done.
    @State private var pending: Work?
    @State private var reading: Work?
    @State private var choosingCollections = false
    @State private var suggesting = false
    @State private var reviewing = false
    @State private var reviewingWithGroup: GroupReview?
    @State private var confirmingRemove = false
    @State private var addingTag = false
    @State private var changingCover: Work.ID?
    @State private var keeping: Adding = .idle
    @State private var chapters: [TOCEntry] = []
    @State private var oldestFirst = true

    /// The shelf's copy, when there is one: read back through the store
    /// so a rating or a finished book shows at once.
    private var work: Work? {
        if let workID { return store.work(id: workID) }
        if let entry { return store.works.first { $0.entryID == entry.id } }
        return nil
    }

    private var title: String { work?.title ?? entry?.title ?? "" }
    private var author: String? { work?.author ?? entry?.author }
    private var summary: String? { work?.summary ?? entry?.summary }
    private var tags: [String] { work?.tags ?? entry?.categories.map(\.name) ?? [] }
    private var isComic: Bool { work.map { $0.kind == .comic } ?? entry?.isComic ?? false }

    /// Where it came from, for the line over the title.
    private var origin: String {
        if let catalog { return catalog.name }
        if let url = work?.acquisitionURL ?? work.flatMap({ $0.streamTemplate.flatMap(URL.init(string:)) }),
           let source = store.source(matching: url) {
            return source.name
        }
        return "This Mac"
    }

    var body: some View {
        TitlePage(heading: heading) {
            headerButtons
        } actions: { fillsColumn in
            actions(fillsColumn: fillsColumn)
        } details: {
            if finishedTogether == nil, !tags.isEmpty { tagRow }
            if let summary, !summary.isEmpty { Blurb(text: summary) }
            if let finished = finishedTogether {
                // What the group made of it, where the chapters would be.
                if clubs.features[finished.membership.id]?.reviews == true {
                    groupReviews(finished)
                }
            } else {
                if let work, work.isStreamed { streamedNote(work) }
                if !chapters.isEmpty { chapterList }
            }
            if let work, work.isDownloaded { edition(work) }
            if finishedTogether == nil { reviewPrompt }
        }
        .task(id: work?.downloadedFilename) { await loadChapters() }
        .shelfSheet(isPresented: $choosingCollections) {
            if let id = work?.id ?? pending?.id {
                AddToCollectionSheet(
                    item: "book-\(id)",
                    title: title,
                    eyebrow: "Add to",
                    note: work == nil ? "It also goes in your library." : nil
                )
            }
        }
        .shelfDialog(isPresented: $suggesting) {
            if let work { SuggestDialog(work: work) }
        }
        .confirmDialog(
            "Remove \(title)?",
            message: (work?.isDownloaded == true ? "The file is deleted from this Mac. " : "")
                + (backup?.removedElsewhere(work.map { [$0] } ?? []) ?? "") + "You can add it again later.",
            confirm: "Remove",
            isPresented: $confirmingRemove
        ) {
            if let work {
                store.remove(work)
                dismiss()
            }
        }
        .cover(isPresented: $reviewing) {
            if let work { ReviewEditor(work: work) }
        }
        .cover(item: $reviewingWithGroup) { target in
            GroupReviewEditor(membership: target.membership, book: target.book, groupName: target.membership.clubName)
        }
        .cover(item: $reading) { work in
            ReaderScreen(work: work)
        }
        .changesCover(of: $changingCover)
        .shelfDialog(isPresented: $addingTag) {
            NameDialog(title: "Add a tag", prompt: "Comfort read", confirm: "Add") { tag in
                if let work { store.setTags((work.tags ?? []) + [tag], for: work.id) }
            }
        }
    }

    // MARK: Header

    @ViewBuilder
    private var headerButtons: some View {
        if let work, work.sourceRef != nil, !clubs.memberships.isEmpty {
            RoundButton(systemImage: "person.2", label: "Suggest to a group") { suggesting = true }
        }
        if let work {
            DropdownMenuButton(title: "More", actions: menu(for: work)) {
                RoundGlyph(systemImage: "ellipsis")
            }
        }
    }

    private func menu(for work: Work) -> [DropdownAction] {
        let isFinished = work.progress >= 0.999
        var items = [
            DropdownAction(label: "Rate and review", systemImage: "star") { reviewing = true },
            isFinished
                ? DropdownAction(label: "Mark as unread", systemImage: "arrow.counterclockwise") { setFinished(work, false) }
                : DropdownAction(label: "Mark as finished", systemImage: "checkmark") { setFinished(work, true) },
            DropdownAction(label: "Add a tag", systemImage: "tag") { addingTag = true },
            DropdownAction(label: "Change cover", systemImage: "photo") { changingCover = work.id },
        ]
        if work.customCover != nil {
            items.append(DropdownAction(label: "Use the original cover", systemImage: "arrow.uturn.backward") {
                store.setCover(nil, for: work.id)
            })
        }
        items.append(DropdownAction(label: "Remove from library", systemImage: "trash", destructive: true) { confirmingRemove = true })
        return items
    }

    private func setFinished(_ work: Work, _ finished: Bool) {
        store.setFinished(finished, for: [work.id])
        clubs.shareProgress(sourceRef: work.sourceRef)
    }

    // MARK: Cover and title

    private var heading: TitleHeading {
        TitleHeading(
            title: title,
            eyebrow: eyebrow,
            author: author,
            kind: isComic ? "Manga" : "Book",
            artworkURL: work?.displayCoverURL ?? entry?.artworkURL,
            rating: rating,
            status: statusLine
        )
    }

    /// "4.5 · Friday Readers": your groups' average, or your own.
    /// Opened from a group, that group's comes first.
    private var rating: String? {
        let key = title.folded
        let groups = clubs.memberships.filter { $0.id == group } + clubs.memberships.filter { $0.id != group }
        for membership in groups {
            let book = clubs.books[membership.id]?.first { book in
                if let ref = work?.sourceRef { return book.sourceRef == ref }
                return book.title.folded == key
            }
            if let average = book?.averageRating {
                return "\(average.formatted(.number.precision(.fractionLength(1)))) · \(membership.clubName)"
            }
        }
        if let rating = work?.rating {
            return "\(rating.formatted(.number.precision(.fractionLength(1)))) · Your rating"
        }
        return nil
    }

    /// Over the title: where it came from, or the group it is read with.
    private var eyebrow: String {
        if let finished = finishedTogether {
            return "\(finished.membership.clubName) · Finished together"
        }
        let groups = readWith.map(\.membership.clubName)
        if !groups.isEmpty {
            return "Reading with \(ListFormatter.localizedString(byJoining: groups))"
        }
        return "From \(origin) · \(isComic ? "Manga" : "Books")"
    }

    private var statusLine: String {
        var parts: [String] = []
        if let at = finishedTogether?.book.finishedAt {
            parts.append("Finished \(Date(timeIntervalSince1970: at / 1000).formatted(.dateTime.month(.abbreviated).year()))")
        } else if let work {
            if work.progress >= 0.999 { parts.append("Finished") }
            else if work.progress > 0 { parts.append("Reading · \(Int(work.progress * 100))%") }
            else { parts.append("Not started") }
        } else {
            parts.append(isComic ? "Manga" : "Book")
            if let language = entry?.language { parts.append(language.uppercased()) }
        }
        if !chapters.isEmpty { parts.append(chapters.count == 1 ? "1 chapter" : "\(chapters.count) chapters") }
        return parts.joined(separator: " · ")
    }

    // MARK: What to do

    @ViewBuilder
    private func actions(fillsColumn: Bool) -> some View {
        if let work {
            Button(readLabel(for: work), systemImage: finishedComments == nil ? "play.fill" : "bubble.left") { reading = work }
                .buttonStyle(.shelf(.primary, fullWidth: fillsColumn))
                .returnShortcut()
                // `isReadable`, not `isDownloaded`: a chapter in the
                // library that streams has nothing on disk and opens
                // perfectly well.
                .disabled(!work.isReadable)
        } else {
            Button {
                Task { await add() }
            } label: {
                if adding == .working {
                    HStack(spacing: 8) {
                        ProgressView().tint(Token.onAccent)
                        Text("Adding…")
                    }
                } else {
                    Text("Add to library")
                }
            }
            .buttonStyle(.shelf(.primary, fullWidth: fillsColumn))
            .disabled(adding == .working || !canAdd)
        }
        Button("Add to", systemImage: "folder") {
            if work == nil, adding != .working { Task { await add() } }
            choosingCollections = true
        }
        .buttonStyle(.shelf(.secondary, fullWidth: fillsColumn))
        .disabled(work == nil && !canAdd)

        if let work {
            TitleNote(text: shelfNote(for: work), isCentered: fillsColumn)
        } else if case let .failed(message) = adding {
            TitleNote(text: message, isProblem: true, isCentered: fillsColumn)
        } else if entry?.isStreamable == true {
            TitleNote(text: "You’ll need a connection to read this.", isCentered: fillsColumn)
        }
    }

    /// How many comments a book the group has finished has, when there
    /// are any to go back and read.
    private var finishedComments: Int? {
        guard let count = finishedTogether?.book.comments, count > 0 else { return nil }
        return count
    }

    private func readLabel(for work: Work) -> String {
        if let finishedComments { return "View comments · \(finishedComments)" }
        return work.progress > 0 ? "Continue" : "Read"
    }

    /// "✓ On your shelf · in Literature".
    private func shelfNote(for work: Work) -> String {
        let names = store.collections.filter { $0.items.contains("book-\(work.id)") }.map(\.name)
        return "✓ In your library" + (work.needsDownload ? " · downloads when you open it" : "") + (names.isEmpty ? "" : " · in " + names.joined(separator: ", "))
    }

    /// Whether the catalog gives anything to add: a file, or pages.
    private var canAdd: Bool {
        guard let entry else { return false }
        return entry.acquisitionLink != nil || entry.streamLink?.pageCount != nil
    }

    /// Puts the catalog's book on the shelf: pages that stream are on it
    /// at once; a file is downloaded first.
    private func add() async {
        guard let entry, let catalog, work == nil else { return }
        adding = .working
        var made = entry.makeWork()
        pending = made
        if let link = entry.streamLink, entry.acquisitionLink == nil {
            made.kind = .comic
            made.streamTemplate = link.href.absoluteString
            made.streamPageCount = link.pageCount
            putInLibrary(made)
            return
        }
        do {
            let filename = try await OPDSClient(source: catalog).download(entry)
            made.downloadedFilename = filename
            made.sourceRef = await SourceRef.of(made, at: Paths.books.appendingPathComponent(filename))
            putInLibrary(made)
        } catch {
            adding = .failed(error.localizedDescription)
            pending = nil
        }
    }

    private func putInLibrary(_ work: Work) {
        store.add(work)
        adding = .idle
        AccessibilityNotification.Announcement("Added to your library").post()
    }

    // MARK: Read with a group

    /// A group's review of this book, to write.
    private struct GroupReview: Identifiable {
        let membership: Membership
        let book: GroupBook
        var id: String { book.id }
    }

    /// The groups reading this book with you, the one the page was
    /// opened from first.
    private var readWith: [(membership: Membership, book: GroupBook)] {
        guard work != nil else { return [] }
        let ordered = clubs.memberships.filter { $0.id == group } + clubs.memberships.filter { $0.id != group }
        return ordered.compactMap { membership in
            clubs.books[membership.id]?
                .first { $0.status == "open" && $0.youRead && isThisBook($0) }
                .map { (membership, $0) }
        }
    }

    private func isThisBook(_ book: GroupBook) -> Bool {
        if let ref = work?.sourceRef { return book.sourceRef == ref }
        return book.title.folded == title.folded
    }

    /// Opened from a group that has finished it: the page is what the
    /// group made of it.
    private var finishedTogether: (membership: Membership, book: GroupBook)? {
        guard work != nil, let group,
              let membership = clubs.memberships.first(where: { $0.id == group }),
              let book = clubs.books[membership.id]?.first(where: { $0.status != "open" && isThisBook($0) })
        else { return nil }
        return (membership, book)
    }

    /// A group reading it with you that is ready for your review: you
    /// are near the end, or someone has reviewed it already, as the
    /// group's page asks.
    private var groupToReview: (membership: Membership, book: GroupBook)? {
        readWith.first { found in
            guard clubs.features[found.membership.id]?.reviews == true,
                  found.book.readers.first(where: \.isYou)?.reviewed != true
            else { return false }
            let progress = ProfileTitle.forSourceRef(found.book.sourceRef, in: store)?.progress ?? found.book.myProgress ?? 0
            return progress >= 0.9 || (found.book.reviewed ?? 0) > 0
        }
    }

    /// Near the end of a book with no rating yet. A series is rated as a
    /// whole on the Profile, not a chapter or a volume at a time.
    private func asksForRating(_ work: Work) -> Bool {
        let inSeries = work.seriesKey != nil && work.seriesTitle != nil
        return work.progress >= 0.9 && (work.rating ?? 0) == 0 && !inSeries
    }

    /// "How was it?" for the group you read it with, else "At the end?"
    /// for yourself.
    @ViewBuilder
    private var reviewPrompt: some View {
        if let found = groupToReview {
            let name = found.membership.clubName
            PromptCard(
                title: "How was it?",
                message: "\(name) · \(found.book.reviewed ?? 0) of \(found.book.readers.count) reviewed",
                action: "Review"
            ) {
                reviewingWithGroup = GroupReview(membership: found.membership, book: found.book)
            } mark: {
                ColourDot(found.membership.face, size: 32)
            }
        } else if let work, asksForRating(work) {
            PromptCard(title: "At the end?", message: "Rate it while it’s fresh", action: "Rate") {
                reviewing = true
            } mark: {
                StarMark()
            }
        }
    }

    /// "Reviews · 4": the group's average, then each review.
    private func groupReviews(_ found: (membership: Membership, book: GroupBook)) -> some View {
        let book = found.book
        let count = book.reviewed ?? book.readers.filter { $0.reviewed == true }.count
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Reviews · \(count)")
            VStack(alignment: .leading, spacing: 0) {
                ReviewSummary(book: book)
                GroupReviewRows(book: book, group: found.membership.id) {
                    reviewingWithGroup = GroupReview(membership: found.membership, book: book)
                }
            }
        }
    }

    // MARK: Tags and chapters

    private var tagRow: some View {
        FlowLayout(spacing: 8) {
            ForEach(tags, id: \.self) { tag in
                if let work {
                    RemovableTag(title: tag) {
                        store.setTags((work.tags ?? []).filter { $0 != tag }, for: work.id)
                    }
                } else {
                    Pill(title: tag)
                }
            }
        }
    }

    private var chapterList: some View {
        VStack(alignment: .leading, spacing: 6) {
            ChapterListHeader(count: chapters.count, oldestFirst: $oldestFirst)
            let numbered = Array(chapters.enumerated())
            LazyVStack(spacing: 0) {
                ForEach(oldestFirst ? numbered : numbered.reversed(), id: \.element.id) { index, chapter in
                    ChapterLine(number: "\(index + 1)", title: chapter.title, depth: chapter.depth) {
                        Task { await open(chapter) }
                    }
                }
            }
        }
    }

    /// The book's own contents, for a book whose file is on this Mac.
    private func loadChapters() async {
        guard let work, let path = work.fileURL, let file = FileURL(url: path),
              let publication = try? await PublicationFactory.open(file),
              !publication.isComic,
              let links = try? await publication.tableOfContents().get()
        else { return }
        chapters = TOCEntry.flatten(links)
    }

    /// Opens the reader at a chapter: the place is saved as if you had
    /// left the book there, and the reader opens where you left it.
    private func open(_ chapter: TOCEntry) async {
        guard let work, let path = work.fileURL, let file = FileURL(url: path),
              let publication = try? await PublicationFactory.open(file),
              let locator = await publication.locate(chapter.link)
        else {
            reading = work
            return
        }
        store.setPosition(progress: work.progress, locatorJSON: try? locator.jsonString(), for: work.id)
        store.flushPosition()
        reading = store.work(id: work.id) ?? work
    }

    // MARK: Streamed, and which edition

    /// What a streamed chapter is, and the way out of it: it is not on
    /// this Mac, and on a train it will simply not open.
    private func streamedNote(_ work: Work) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Needs a connection")
            Text("This isn’t saved on your Mac, so it won’t open offline.")
                .textStyle(.subhead)
                .foregroundStyle(Token.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            if work.acquisitionURL != nil {
                switch keeping {
                case .idle:
                    HeaderPill("Download") { keep(work) }
                case .working:
                    LoadingLine(text: "Downloading…")
                        .frame(maxWidth: .infinity, alignment: .leading)
                case let .failed(message):
                    Text(message)
                        .textStyle(.subhead)
                        .foregroundStyle(Token.danger)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }

    /// Download a streamed chapter so it survives losing the server. It
    /// keeps its place: only `downloadedFilename` changes.
    private func keep(_ work: Work) {
        keeping = .working
        Task {
            do {
                _ = try await store.download(work)
                keeping = .idle
            } catch {
                keeping = .failed(error.localizedDescription)
            }
        }
    }

    /// A fingerprint is too long to read out, and its start is enough for
    /// two people to see whether they hold the same file.
    private func editionText(_ work: Work) -> String {
        guard let ref = work.sourceRef else { return "Unknown" }
        guard SourceRef.isFingerprint(ref) else { return ref }
        return "\(ref.prefix(17)) · the same for anyone with this file"
    }

    /// Which edition this copy is, shown because titles collide: four
    /// sources carry "Classroom of the Elite", and a group that reads one
    /// of them cannot place a passage in another.
    private func edition(_ work: Work) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Copy")
            Text(editionText(work))
                .font(Token.sans(12, 400))
                .foregroundStyle(Token.textMuted)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension AttributedString {
    /// A catalog's blurb, with its inline Markdown read.
    /// Bold and italic are set in the blurb's own face and size, which
    /// the system's bold would otherwise swap for its own.
    static func blurb(_ text: String, size: CGFloat = 16) -> AttributedString {
        guard var styled = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else {
            return AttributedString(text)
        }
        for run in styled.runs {
            guard let intent = run.inlinePresentationIntent else { continue }
            var font = Token.sans(size, intent.contains(.stronglyEmphasized) ? 540 : 340)
            if intent.contains(.emphasized) { font = font.italic() }
            styled[run.range].font = font
        }
        return styled
    }
}

/// Suggest to a group: the design's dialog, a radio row per group.
/// Your group sees the book as a pick for the next read, with you as its
/// first reader.
struct SuggestDialog: View {
    @Environment(ClubStore.self) private var clubs
    @Environment(\.closeCard) private var closeCard

    let work: Work

    @State private var picked: Membership.ID?
    @State private var sending = false
    @State private var error: String?

    private var usable: [Membership] { clubs.memberships.filter { !$0.needsRejoining } }

    var body: some View {
        DialogText(
            title: "Suggest to a group",
            message: usable.isEmpty
                ? "You’re not in a group yet. Start or join one in Groups."
                : "Everyone in the group will see \(work.seriesTitle ?? work.title) as a suggestion."
        )
        .onAppear { if usable.count == 1 { picked = usable[0].id } }
        if !usable.isEmpty {
            VStack(spacing: 0) {
                Hairline()
                ForEach(usable) { membership in
                    Button { picked = membership.id } label: {
                        HStack(spacing: 14) {
                            ColourDot(membership.face, size: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(membership.clubName)
                                    .textStyle(.headline)
                                    .foregroundStyle(Token.text)
                                Text(detail(membership))
                                    .textStyle(.subhead)
                                    .foregroundStyle(Token.textMuted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            RadioMark(on: picked == membership.id)
                        }
                        .frame(minHeight: 60)
                        .contentShape(Rectangle())
                        .overlay(alignment: .bottom) { Hairline() }
                    }
                    .buttonStyle(.row)
                    .accessibilityAddTraits(picked == membership.id ? .isSelected : [])
                }
            }
            .multilineTextAlignment(.leading)
        }
        if let error {
            Text(error)
                .textStyle(.subhead)
                .foregroundStyle(Token.danger)
        }
        if usable.isEmpty {
            Button("OK") { closeCard() }
                .buttonStyle(.shelf(.secondary))
        } else {
            Button(sending ? "Suggesting…" : "Suggest") {
                Task { await suggest() }
            }
            .buttonStyle(.shelf)
            .disabled(picked == nil || sending)
        }
    }

    private func detail(_ membership: Membership) -> String {
        let count = clubs.memberCounts[membership.id]
        var text = count.map { $0 == 1 ? "1 member" : "\($0) members" } ?? "as \(membership.displayName)"
        if membership.isOwner { text += " · you host" }
        return text
    }

    private func suggest() async {
        guard let membership = usable.first(where: { $0.id == picked }) else { return }
        sending = true
        error = nil
        defer { sending = false }
        do {
            _ = try await ClubClient(host: membership.host).suggest(clubID: membership.clubID, token: membership.token, work: work)
            try? await clubs.refresh(membership)
            closeCard()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// A tag on your own copy. Its × shows under the pointer, over the corner
/// so the row does not move.
private struct RemovableTag: View {
    let title: String
    let remove: () -> Void

    @State private var isHovered = false

    var body: some View {
        let actions = [DropdownAction(label: "Remove tag", systemImage: "minus.circle", destructive: true, run: remove)]
        Pill(title: title)
            .overlay(alignment: .topTrailing) {
                if isHovered { removeButton.offset(x: 6, y: -6) }
            }
            .onHover { isHovered = $0 }
            .rightClickMenu(actions)
            .accessibilityElement(children: .combine)
            .accessibilityMenu(actions)
    }

    private var removeButton: some View {
        Button(action: remove) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Token.onInverse)
                .frame(width: 18, height: 18)
                .background(Token.text, in: Circle())
        }
        .buttonStyle(.drawn(in: Circle()))
        .help("Remove tag")
        .accessibilityHidden(true)
    }
}
