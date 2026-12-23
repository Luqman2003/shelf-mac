import SwiftUI
import UIKit

/// One group: the books it is reading, who is reading them, the ones
/// it finished together, and the ways in to its members and settings.
///
/// Everything here is the server's answer (`GroupState`), re-read after
/// each change rather than patched locally, so the screen never shows a
/// suggestion or a removal that did not happen.
struct GroupView: View {
    let membership: Membership

    @Environment(ClubStore.self) private var clubs
    @Environment(ActivityStore.self) private var activity
    @Environment(\.scenePhase) private var scenePhase
    @Environment(LibraryStore.self) private var library

    @State private var state: GroupState?
    @State private var error: String?
    @State private var isFront = true
    /// The server no longer knows this membership.
    @State private var gone = false
    @State private var proposing = false
    @State private var showingInfo = false
    @State private var reading: Work?
    @State private var notice: Missing?
    /// The book a file is being picked for.
    @State private var choosing: GroupBook?
    @State private var picking = false
    /// The book whose picked file turned out to be another copy.
    @State private var otherFile: GroupBook?
    @State private var confirmingRemove: GroupBook?
    @State private var busyBook: GroupBook.ID?
    @State private var reviewing: GroupBook?
    @State private var board: GroupBook?
    @State private var bookPage: Work?
    @State private var archive = false
    /// The book whose comments are being stepped through.
    @State private var touring: Work?
    /// The book shown large. Nil until one is picked: the first.
    @State private var featured: GroupBook.ID?
    /// The menu of a book.
    @State private var menu: OpenMenu<GroupBook>?

    /// A group book this Mac could not find, and what to say about it.
    private struct Missing {
        let book: GroupBook
        let text: String
    }

    private var openBooks: [GroupBook] { state?.books ?? clubs.books[membership.id]?.filter { $0.status == "open" } ?? [] }
    /// The group's books as the rail lists them: those waiting for your
    /// rating, then those you are reading, then those you could join.
    private var books: [GroupBook] {
        let order: [Stage] = [.rate, .rated, .reading, .joinable]
        return order.flatMap { stage in openBooks.filter { self.stage(of: $0) == stage } }
    }
    private var current: GroupBook? { books.first { $0.id == featured } ?? books.first }
    private var finished: [GroupBook] {
        state?.finished ?? clubs.books[membership.id]?.filter { $0.status != "open" } ?? []
    }
    private var isHost: Bool { state?.isHost ?? membership.isOwner }
    /// Nil or zero: no limit.
    private var booksAtOnce: Int { state?.club.booksAtOnce ?? 2 }
    private var full: Bool { booksAtOnce > 0 && books.count >= booksAtOnce }
    private var name: String { state?.club.name ?? membership.clubName }
    private var reviewsOn: Bool { state?.features?.reviews == true }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                identity

                if gone {
                    goneNotice
                } else {
                    if membership.needsRejoining {
                        Notice(text: "You need to join this group again. Ask the host for a new code.")
                    }
                    if let error {
                        Notice(text: error, actionTitle: "Try again") { Task { await load() } }
                    }

                    booksSection

                    if !finished.isEmpty {
                        finishedSection
                    }
                }
            }
            // Enough for the last row to scroll clear of the Suggest button.
            .padding(.bottom, 40)
            .pageColumn(Token.Width.detail)
        }
        .overlay(alignment: .bottomTrailing) {
            if !gone { suggestButton }
        }
        .shelfScreen()
        .refreshable { await load() }
        .menuCommand(.refresh) { Task { await load() } }
        .task { await load() }
        .task(id: current?.id) {
            guard let book = current, let title = shelfTitle(for: book), !title.isSeries else { return }
            await BookChapters.shared.find(in: title.artwork)
        }
        // Others read and comment while this is open. Ask again every
        // little while, but only while it is what you are looking at:
        // not under the reader or a sheet, not in the background.
        .task(id: polling) {
            guard polling else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { return }
                await load(quietly: true)
            }
        }
        .shelfSheet(isPresented: $proposing) {
            ProposeBookSheet(membership: membership, inGroup: Set(books.map(\.sourceRef)), full: full ? booksAtOnce : nil)
        }
        .onChange(of: proposing) { _, isUp in
            if !isUp { Task { await load() } }
        }
        .shelfSheet(isPresented: $showingInfo) { GroupInfoSheet(state: state) }
        .cover(item: $reviewing, onDismiss: { Task { await load() } }) { book in
            GroupReviewEditor(membership: membership, book: book, groupName: name)
        }
        .navigationDestination(item: $board) { book in
            ReviewBoard(membership: membership, bookID: book.id, state: $state)
        }
        .navigationDestination(item: $bookPage) { BookPage(work: $0, group: membership.id) }
        .navigationDestination(isPresented: $archive) {
            GroupArchiveView(membership: membership, groupName: name, books: finished, isHost: isHost) { await load() }
        }
        // Reading moves progress and can add comments, and the book
        // may have changed for others meanwhile: read the group again
        // on the way back rather than showing what it was before.
        .cover(item: $reading, onDismiss: { Task { await load() } }) { ReaderScreen(work: $0) }
        .cover(item: $touring, onDismiss: { Task { await load() } }) {
            ReaderScreen(work: $0, tour: true)
        }
        .anchoredMenu($menu, width: 280) { menu(for: $0) }
        .onFrontChange {
            isFront = $0
            if $0 { Task { await load() } }
        }
        .shelfDialog(item: $confirmingRemove) { book in
            DialogText(
                title: "Remove \(book.title) from \(name)?",
                message: "This removes the book and its comments for everyone in the group."
            )
            DialogButtons(confirm: "Remove", destructive: true) {
                act(on: book) { try await $0.removeBook(book.id, token: membership.token) }
            }
        }
        .shelfDialog(item: $notice) { missing in
            DialogText(title: "Can’t get it yet", message: missing.text)
            if SourceRef.isFingerprint(missing.book.sourceRef) {
                DialogButtons(cancel: "Not now", confirm: "Choose file") { pick(for: missing.book) }
            } else {
                DialogButtons(cancel: "OK", confirm: "Servers") { showSources() }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: BookImport.readableTypes) { result in
            guard let book = choosing, case let .success(file) = result else { return }
            add(file, for: book)
        }
        .shelfDialog(item: $otherFile) { book in
            DialogText(title: "This is a different copy", message: "Everyone needs the exact same file, or comments land in the wrong places. Converted or edited files won’t match.")
            DialogButtons(cancel: "OK", confirm: "Choose another") { pick(for: book) }
        }
    }

    // MARK: Header

    private var header: some View {
        PageHeader {
            NavigationLink {
                ActivityView(group: membership.id)
            } label: {
                BellGlyph(unread: activity.unreadCount(in: membership.id) > 0)
            }
            .help("Activity")
            NavigationLink {
                GroupMembersView(membership: membership, state: $state)
            } label: {
                RoundGlyph(systemImage: "person.2").contentShape(Circle())
            }
            .help("Members")
            .accessibilityLabel("Members")
            .overlay(alignment: .topTrailing) {
                if isHost, let waiting = state?.reports, waiting > 0 {
                    UnreadBadge(count: waiting).offset(x: 2, y: -2)
                }
            }
            NavigationLink {
                GroupSettingsView(membership: membership, state: $state)
            } label: {
                RoundGlyph(systemImage: "slider.horizontal.3").contentShape(Circle())
            }
            .help("Group settings")
            .accessibilityLabel("Group settings")
        }
        .buttonStyle(.drawn(in: Circle()))
    }

    private var identity: some View {
        HStack(spacing: 16) {
            ColourDot(membership.face, size: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(name)
                    .font(Token.sans(23, 540))
                    .tracking(-0.14)
                    .foregroundStyle(Token.text)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                Text(subline)
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
            }
        }
    }

    /// "5 members · Hosted by Maya", or "3 members · You host".
    private var subline: String {
        let people = state?.members ?? clubs.members[membership.id] ?? []
        let count = people.count == 1 ? "1 member" : "\(people.count) members"
        if isHost { return people.isEmpty ? "You host" : "\(count) · You host" }
        guard let host = people.first(where: \.isOwner) else { return people.isEmpty ? "" : count }
        return "\(count) · Hosted by \(host.displayName)"
    }

    // MARK: Books

    /// What a book is waiting for from you.
    private enum Stage { case rate, rated, reading, joinable }

    /// A book asks for your rating once you have finished it, or once
    /// somebody has rated it and you are nearly there.
    private func stage(of book: GroupBook) -> Stage {
        guard book.youRead else { return .joinable }
        guard reviewsOn else { return .reading }
        if book.readers.first(where: \.isYou)?.reviewed == true { return .rated }
        return Self.asksForRating(progress: yourProgress(in: book), rated: book.reviewed ?? 0) ? .rate : .reading
    }

    /// Books end before their last page does, in notes and afterwords:
    /// once someone else has rated it, nearly there is there.
    static func asksForRating(progress: Double, rated: Int) -> Bool {
        progress >= ProfileTitle.done || (rated > 0 && progress >= 0.9)
    }

    /// Your shelf knows where you are before the server has been told.
    private func yourProgress(in book: GroupBook) -> Double {
        shelfTitle(for: book)?.progress ?? book.myProgress ?? 0
    }

    private var booksSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 6) {
                SectionLabel("Group books")
                Button { showingInfo = true } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 15))
                        .foregroundStyle(Token.text)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.icon)
                .padding(.vertical, -6)
                .help("How group books work")
                .accessibilityLabel("How group books work")
            }

            if let book = current {
                featuredRow(book)
                    .id(book.id)
                    .transition(.opacity)
                GroupProgressRow(places: places(in: book)) { chapter(at: $0, in: book) }
                    .id("places-\(book.id)")
                rail(current: book)
            } else if state != nil {
                Text("\(finished.isEmpty ? "No books yet" : "No book open right now"). Suggest one to read together.")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .padding(.vertical, 8)
            }
        }
    }

    private func featuredRow(_ book: GroupBook) -> some View {
        HStack(alignment: .bottom, spacing: 32) {
            featuredCover(book)
            featuredWords(book)
        }
        .contentShape(Rectangle())
        .gesture(SidewaysPan(isEnabled: books.count > 1, onMove: { _ in }) { across, _ in
            if abs(across) > 30 { step(across < 0 ? 1 : -1, from: book) }
        })
        .accessibilityElement(children: .contain)
    }

    private func featuredCover(_ book: GroupBook) -> some View {
        Button {
            if let work = shelfTitle(for: book)?.next { bookPage = work } else { open(book, work: nil) }
        } label: {
            cover(for: book)
                .frame(width: 200, height: 300)
                .overlay(alignment: .topTrailing) { badge(book, stage: stage(of: book)) }
                .shadow(color: .black.opacity(Theme.current == .eReader ? 0 : 0.18), radius: 15, y: 14)
        }
        .buttonStyle(.cover)
        .help(book.title)
        .accessibilityLabel(book.title)
        .onRightClick { point in
            if hasMenu(book) { menu = OpenMenu(book, at: point) }
        }
        .revealOnHover(alignment: .center) {
            if books.count > 1 { arrows(from: book) }
        }
    }

    /// To the book before and the one after, over the cover's two edges.
    private func arrows(from book: GroupBook) -> some View {
        HStack {
            RoundButton(systemImage: "chevron.left", label: "Previous book", style: .glass, size: 36) { step(-1, from: book) }
            Spacer()
            RoundButton(systemImage: "chevron.right", label: "Next book", style: .glass, size: 36) { step(1, from: book) }
        }
        .padding(.horizontal, Token.Space.xs)
    }

    private func featuredWords(_ book: GroupBook) -> some View {
        let stage = stage(of: book)
        return VStack(alignment: .leading, spacing: 8) {
            Text(book.title)
                .font(Token.sans(26, 540))
                .tracking(-0.5)
                .foregroundStyle(Token.text)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .help(book.title)
            if !book.author.isEmpty {
                Text(book.author)
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .lineLimit(2)
            }
            standing(book, stage: stage)
            HStack(spacing: 8) {
                mainButton(book, stage: stage, title: shelfTitle(for: book))
                commentsButton(book)
            }
            .disabled(busyBook == book.id || membership.needsRejoining)
        }
        .frame(maxWidth: .infinity, minHeight: 300, alignment: .bottomLeading)
        .overlay(alignment: .topTrailing) {
            if hasMenu(book) {
                MenuAnchorButton(title: "Options for \(book.title)") {
                    menu = OpenMenu(book, under: $0)
                } label: { MoreGlyph() }
            }
        }
    }

    private func step(_ by: Int, from book: GroupBook) {
        guard books.count > 1, let at = books.firstIndex(where: { $0.id == book.id }) else { return }
        show(books[(at + by + books.count) % books.count])
    }

    private func show(_ book: GroupBook) {
        withAnimation(.easeOut(duration: 0.25)) { featured = book.id }
    }

    /// A suggestion nobody has joined yet, and when it leaves the shelf.
    private func clears(_ book: GroupBook) -> Date? {
        book.readers.count <= 1 ? book.expiry : nil
    }

    @ViewBuilder
    private func badge(_ book: GroupBook, stage: Stage) -> some View {
        let symbol: (name: String, color: Color)? = switch stage {
        case .rate, .rated: ("checkmark", Token.accentFill)
        case .joinable where clears(book) != nil: ("clock", Token.badge)
        default: nil
        }
        if let symbol {
            Image(systemName: symbol.name)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(symbol.color == Token.badge ? Token.onBadge : Token.onAccent)
                .frame(width: 26, height: 26)
                .background(symbol.color, in: Circle())
                .padding(8)
                .accessibilityHidden(true)
        }
    }

    /// Between the author and the buttons: your place, how long is left
    /// to join, or how many ratings are still to come.
    @ViewBuilder
    private func standing(_ book: GroupBook, stage: Stage) -> some View {
        switch stage {
        case .reading:
            let progress = yourProgress(in: book)
            HStack(spacing: 10) {
                ZStack {
                    Circle().stroke(Token.text.opacity(0.10), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: min(max(progress, 0), 1))
                        .stroke(Token.accentFill, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 34, height: 34)
                .padding(3)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(Token.sans(15, 540))
                        .foregroundStyle(Token.text)
                    if let place = chapter(at: progress, in: book) ?? shelfTitle(for: book)?.next.readingNowWhere {
                        Text(place)
                            .font(Token.sans(12, 340))
                            .foregroundStyle(Token.textMuted)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 4)
        case .joinable:
            if let clears = clears(book) {
                HStack(spacing: 10) {
                    Image(systemName: "clock")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Token.badge)
                        .frame(width: 40, height: 40)
                        .background(Token.badge.opacity(0.10), in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(Self.timeLeft(until: clears))
                            .font(Token.sans(15, 540))
                            .foregroundStyle(Token.badge)
                        Text("left to join")
                            .font(Token.sans(12, 340))
                            .foregroundStyle(Token.textMuted)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 4)
            }
        case .rate, .rated:
            let left = max(book.readers.count - (book.reviewed ?? 0), 0)
            Text("\(left) more \(left == 1 ? "rating" : "ratings") to finish together")
                .font(Token.sans(13, 340))
                .foregroundStyle(Token.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
                .padding(.bottom, 6)
        }
    }

    /// Rounded up: a fresh seven-day suggestion has 6.99 days left, which
    /// should read as seven.
    static func timeLeft(until date: Date, now: Date = .now) -> String {
        let hours = date.timeIntervalSince(now) / 3600
        if hours <= 1 { return "Under an hour" }
        if hours < 24 { return "\(Int(hours.rounded(.up))) hours" }
        let days = Int((hours / 24).rounded(.up))
        return days == 1 ? "1 day" : "\(days) days"
    }

    @ViewBuilder
    private func mainButton(_ book: GroupBook, stage: Stage, title: ProfileTitle?) -> some View {
        let busy = busyBook == book.id
        switch stage {
        case .reading:
            let words = title == nil ? (busy ? "Getting it…" : "Get it") : (title?.started ?? false) ? "Continue" : "Start"
            actionPill(words, icon: title == nil ? "arrow.down" : "play.fill") { open(book, work: title?.next) }
        case .joinable:
            actionPill(busy ? "Joining…" : "Join", icon: "plus") {
                act(on: book) { try await $0.joinBook(book.id, token: membership.token) }
                // It moves up the rail once joined; stay on it.
                featured = book.id
                if let work = title?.next { reading = work }
            }
        case .rate:
            actionPill("Rate it", icon: "star") { reviewing = book }
        case .rated:
            actionPill("Reviews", icon: "star") { board = book }
        }
    }

    private func actionPill(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold))
                Text(title)
            }
        }
        .buttonStyle(.shelf(.primary, fullWidth: false, fontSize: 15))
    }

    private func commentsButton(_ book: GroupBook) -> some View {
        Button { tour(book) } label: {
            HStack(spacing: 6) {
                Glyph(name: "icon-comment", size: 17)
                Text("\(book.comments)")
            }
        }
        .buttonStyle(.shelf(.secondary, fullWidth: false, fontSize: 15))
        .disabled(book.comments == 0)
        .accessibilityLabel(book.comments == 1 ? "1 comment" : "\(book.comments) comments")
        .accessibilityHint("Steps through them in the book")
    }

    /// The covers under the featured book, to pick another.
    private func rail(current: GroupBook) -> some View {
        HStack(alignment: .bottom, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 12) {
                    ForEach(books) { book in
                        let on = book.id == current.id
                        Button { show(book) } label: {
                            VStack(spacing: 6) {
                                cover(for: book)
                                    .frame(width: 56, height: 84)
                                    .opacity(on ? 1 : 0.55)
                                    .offset(y: on ? -4 : 0)
                                Capsule()
                                    .fill(on ? Token.accentFill : .clear)
                                    .frame(width: 40, height: 3)
                            }
                        }
                        .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.coverRadius)))
                        .help(book.title)
                        .accessibilityLabel(book.title)
                        .accessibilityAddTraits(on ? [.isSelected] : [])
                    }
                }
                .padding(.top, 4)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            if books.count > 1, let at = books.firstIndex(where: { $0.id == current.id }) {
                Text("\(at + 1) of \(books.count)")
                    .font(Token.sans(13, 340))
                    .foregroundStyle(Token.textMuted)
                    .padding(.bottom, 12)
                    .fixedSize()
            }
        }
    }

    private func places(in book: GroupBook) -> [BookPlace] {
        book.readers.map { reader in
            BookPlace(
                id: reader.memberId,
                name: reader.displayName,
                face: clubs.face(reader, in: membership, initials: false),
                progress: reader.isYou ? yourProgress(in: book) : reader.progress,
                isYou: reader.isYou
            )
        }
    }

    /// A chapter as this Mac's copy counts them: a series by the
    /// chapters on the shelf, a book by its table of contents.
    private func chapter(at progress: Double, in book: GroupBook) -> String? {
        if let title = shelfTitle(for: book), title.isSeries {
            let count = title.works.count
            return "Chapter \(min(Int(progress * Double(count)) + 1, count)) of \(count)"
        }
        return BookChapters.shared.label(progress, in: book.sourceRef)
    }

    private func hasMenu(_ book: GroupBook) -> Bool { book.youRead || isHost }

    private func menu(for book: GroupBook) -> some View {
        GroupBookMenu(
            reviews: reviewsOn && book.youRead ? { board = book } : nil,
            stopReading: book.youRead ? {
                act(on: book) { try await $0.leaveBook(book.id, token: membership.token) }
            } : nil,
            finish: isHost ? { finish(book) } : nil,
            remove: isHost ? { confirmingRemove = book } : nil
        )
    }

    private func finish(_ book: GroupBook) {
        act(on: book) { try await $0.setFinished(true, bookID: book.id, token: membership.token) }
    }

    /// Always in reach, over whatever is scrolled under it.
    private var suggestButton: some View {
        Button { proposing = true } label: {
            RoundGlyph(systemImage: "icon-suggest", style: .filled, size: 56)
                .shadow(color: Token.accentFill.opacity(Theme.current == .eReader ? 0 : 0.35), radius: 12, y: 10)
                .contentShape(Circle())
        }
        .buttonStyle(.drawn(in: Circle()))
        .disabled(membership.needsRejoining)
        .padding(Token.pageGutter)
        .help("Suggest a book")
        .accessibilityLabel("Suggest a book")
    }

    // MARK: Finished

    private var finishedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                SectionLabel("Finished together · \(finished.count)")
                Spacer(minLength: 8)
                TextLink("See all") { archive = true }
                    .padding(.vertical, -10)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(finished.prefix(12)) { book in
                        Button { openFinished(book) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                cover(for: book)
                                    .frame(width: 68, height: 102)
                                    .coverLift()
                                Text(book.title)
                                    .font(Token.sans(11, 400))
                                    .foregroundStyle(Token.text)
                                    .lineLimit(1)
                            }
                            .frame(width: 68, alignment: .leading)
                        }
                        .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.coverRadius)))
                        .help(book.title)
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    /// A finished book opens its page on your shelf, which carries the
    /// group's reviews; without a copy, the reviews themselves.
    private func openFinished(_ book: GroupBook) {
        if let work = shelfTitle(for: book)?.artwork {
            bookPage = work
        } else if reviewsOn {
            board = book
        }
    }

    // MARK: Doing things

    private func cover(for book: GroupBook) -> some View {
        let title = shelfTitle(for: book)
        return CoverTile(
            title: book.title,
            kindLabel: title?.artwork.kind.label ?? "Book",
            author: book.author.isEmpty ? nil : book.author,
            artworkURL: title?.artwork.displayCoverURL ?? book.coverURL.flatMap(URL.init(string:)),
            seed: coverSeed(book.title)
        )
    }

    /// This Mac's copy of a group book: the book, or for manga the
    /// whole series, whose `next` is what Continue opens.
    private func shelfTitle(for book: GroupBook) -> ProfileTitle? {
        ProfileTitle.forSourceRef(book.sourceRef, in: library)
    }

    private func open(_ book: GroupBook, work: Work?) {
        if let work {
            reading = work
        } else {
            get(book) { reading = $0 }
        }
    }

    /// Steps through the book's comments, in the book.
    private func tour(_ book: GroupBook) {
        if let work = shelfTitle(for: book)?.next {
            touring = work
        } else {
            get(book) { touring = $0 }
        }
    }

    /// Finds the group's edition for this Mac, or says why it can't.
    private func get(_ book: GroupBook, then: @escaping (Work) -> Void) {
        busyBook = book.id
        Task {
            defer { busyBook = nil }
            if let fetched = await fetch(book) {
                then(fetched)
            } else {
                if SourceRef.isFingerprint(book.sourceRef) {
                    notice = Missing(book: book, text: "\(book.title) came from someone’s own file. If you have the same file, choose it here.")
                    return
                }
                notice = Missing(book: book, text: library.sources.isEmpty
                    ? "Ask whoever suggested \(book.title) which server it’s on. Add that server, then click Get it again."
                    : "None of your servers has the same copy of \(book.title). Ask whoever suggested it which server it’s on, add that server, then click Get it again.")
            }
        }
    }

    private func pick(for book: GroupBook) {
        choosing = book
        picking = true
    }

    /// Puts a file the reader picked on the shelf, if it is the group's.
    private func add(_ file: URL, for book: GroupBook) {
        busyBook = book.id
        Task {
            defer { busyBook = nil }
            do {
                if let work = try await BookImport.incorporate(file, matching: book.sourceRef) {
                    library.add(work)
                    reading = work
                } else {
                    otherFile = book
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    /// Opens Sources from Discover, where adding one lives.
    private func showSources() {
        NotificationCenter.default.post(name: .showSources, object: nil)
    }

    /// Looks for the group's edition in every library this Mac knows
    /// and downloads it. Only a copy whose stamped ref is the group's
    /// counts: a same-titled book from another source would show other
    /// chapters and other paragraphs, so comments would land in the
    /// wrong places.
    private func fetch(_ book: GroupBook) async -> Work? {
        // It may be here already without its stamp, if the server didn't
        // answer when it was added. The search below would skip it.
        await library.backfillSourceRefs()
        if let held = shelfTitle(for: book)?.next { return held }

        let wanted = book.title.lowercased()
        for source in library.sources {
            let opds = OPDSClient(source: source)
            guard let url = try? await opds.feed().searchURL(for: book.title),
                  let hits = try? await opds.feed(at: url).publications
            else { continue }
            // Exact titles first; the search also returns near misses.
            let ordered = hits.filter { $0.title.lowercased() == wanted }
                + hits.filter { $0.title.lowercased() != wanted }
            // A copy already on the shelf had its ref checked when it
            // came down, and the file is someone's book: leave it be.
            for entry in ordered.prefix(5) where !library.contains(entry) {
                guard let filename = try? await opds.download(entry) else { continue }
                let file = Paths.books.appendingPathComponent(filename)
                var work = entry.makeWork()
                guard await SourceRef.of(work, at: file) == book.sourceRef else {
                    try? FileManager.default.removeItem(at: file)
                    continue
                }
                work.downloadedFilename = filename
                work.sourceRef = book.sourceRef
                library.add(work)
                return work
            }
        }
        return nil
    }

    private var isMember: Bool {
        clubs.memberships.contains { $0.id == membership.id }
    }

    private func act(on book: GroupBook, _ call: @escaping (ClubClient) async throws -> Void) {
        busyBook = book.id
        Task {
            do {
                try await call(ClubClient(host: membership.host))
                await load()
            } catch {
                self.error = error.localizedDescription
            }
            busyBook = nil
        }
    }

    /// Shown instead of the group once the server has forgotten this
    /// member, with the one thing left to do.
    private var goneNotice: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("This group is gone")
                .textStyle(.title)
                .foregroundStyle(Token.text)
            Text(ClubError.gone.localizedDescription)
                .textStyle(.subhead)
                .foregroundStyle(Token.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            Button("Remove from this Mac") { clubs.leave(membership) }
                .buttonStyle(.shelf(.primary, fullWidth: false))
                .padding(.top, 6)
        }
    }

    /// Polling only while nothing covers the group and Shelf is in front.
    private var polling: Bool {
        isFront && scenePhase == .active && reading == nil && touring == nil && menu == nil && !proposing && !showingInfo && reviewing == nil
            && board == nil && bookPage == nil && !archive && !gone && isMember
    }

    /// `quietly` is the background poll: a dropped request there is not
    /// worth a notice, the next one will likely get through.
    private func load(quietly: Bool = false) async {
        guard isMember, !membership.needsRejoining else { return }
        do {
            state = try await clubs.refresh(membership)
            error = nil
        } catch ClubError.gone {
            gone = true
        } catch {
            if !quietly { self.error = error.localizedDescription }
        }
    }
}

extension Notification.Name {
    /// Asks the app to show Sources, from wherever you are.
    static let showSources = Notification.Name("shelf.showSources")
    /// Asks the app to show Discover.
    static let showDiscover = Notification.Name("shelf.showDiscover")
}

// MARK: - How group books work

/// "How group books work": the rules the server keeps, said plainly.
struct GroupInfoSheet: View {
    let state: GroupState?

    var body: some View {
        SheetPage(title: "How group books work") {
            VStack(alignment: .leading, spacing: 22) {
                step(1, "Join the books you want", "Anyone can suggest a book. You choose whether to read it.")
                step(2, "No spoilers", "Comments stay hidden until you reach their page.")
                step(3, "Comments belong to the group", state?.forgetsLeavers ?? true
                     ? "If someone leaves, their comments leave with them."
                     : "If someone leaves, their comments stay, without their name.")
                step(4, "Finish together", "Once everyone has rated a book, it moves to Finished together.")
            }
        }
    }

    private func step(_ number: Int, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(Token.sans(13, 540))
                .foregroundStyle(Token.accent)
                .frame(width: 28, height: 28)
                .background(Token.accentWash, in: Circle())
                // Level with the title beside it, not its box.
                .offset(y: -3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .textStyle(.headline)
                    .foregroundStyle(Token.text)
                Text(text)
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Finished together

/// Every book the group has finished, as a gallery of covers.
struct GroupArchiveView: View {
    let membership: Membership
    let groupName: String
    let books: [GroupBook]
    let isHost: Bool
    let changed: () async -> Void

    @Environment(LibraryStore.self) private var library
    @Environment(ClubStore.self) private var clubs
    @State private var error: String?
    @State private var bookPage: Work?
    @State private var board: GroupBook?
    @State private var boardState: GroupState?

    private var comments: Int { books.reduce(0) { $0 + $1.comments } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PageHeader { EmptyView() }

                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(groupName)
                    Text("Finished together")
                        .font(Token.sans(30, 540))
                        .tracking(-0.9)
                        .foregroundStyle(Token.text)
                        .accessibilityAddTraits(.isHeader)
                    Text("\(books.count == 1 ? "1 book" : "\(books.count) books") · \(comments == 1 ? "1 comment" : "\(comments) comments")")
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                }

                if let error {
                    Notice(text: error)
                }

                CoverGrid {
                    ForEach(books) { book in
                        Button { open(book) } label: { tile(book) }
                            .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.coverRadius)))
                            .coverMenu("Options for \(book.title)", isHost ? [readAgain(book)] : [])
                            .help(book.title)
                    }
                }
            }
            .pageColumn()
        }
        .shelfScreen()
        .dropdownHost()
        .navigationDestination(item: $bookPage) { BookPage(work: $0, group: membership.id) }
        .navigationDestination(item: $board) { book in
            ReviewBoard(membership: membership, bookID: book.id, state: $boardState)
        }
    }

    private func cover(_ book: GroupBook) -> some View {
        CoverTile(
            title: book.title,
            kindLabel: "Book",
            author: book.author.isEmpty ? nil : book.author,
            artworkURL: work(for: book)?.displayCoverURL ?? book.coverURL.flatMap(URL.init(string:)),
            seed: coverSeed(book.title)
        )
    }

    private func tile(_ book: GroupBook) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            cover(book)
                .coverLift()
            Text(book.title)
                .textStyle(.caption)
                .foregroundStyle(Token.text)
                .lineLimit(1)
            HStack(spacing: 6) {
                if let at = book.finishedAt {
                    Text(Date(timeIntervalSince1970: at / 1000), format: .dateTime.month(.abbreviated).year())
                        .font(Token.sans(11, 340))
                        .foregroundStyle(Token.textMuted)
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Glyph(name: "icon-comment", size: 12)
                    Text("\(book.comments)").font(Token.sans(11, 340))
                }
                .foregroundStyle(Token.text)
                .accessibilityLabel("\(book.comments) comments")
            }
        }
    }

    private func readAgain(_ book: GroupBook) -> DropdownAction {
        DropdownAction(label: "Read it again", systemImage: "arrow.uturn.backward") {
            Task {
                do {
                    try await ClubClient(host: membership.host).setFinished(false, bookID: book.id, token: membership.token)
                    await changed()
                } catch { self.error = error.localizedDescription }
            }
        }
    }

    private func work(for book: GroupBook) -> Work? {
        ProfileTitle.forSourceRef(book.sourceRef, in: library)?.artwork
    }

    /// Its page on your shelf, which carries the group's reviews;
    /// without a copy, the reviews themselves.
    private func open(_ book: GroupBook) {
        if let work = work(for: book) {
            bookPage = work
        } else if clubs.features[membership.id]?.reviews == true {
            board = book
        }
    }
}
