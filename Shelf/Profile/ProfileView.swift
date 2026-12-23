import SwiftUI

/// Where the profile's own settings live, for the screens and the app
/// that both need them.
enum Profile {
    static let nameKey = "profile.name"
    static let favouriteKey = "profile.favourite"
    static let shareRatingsKey = "profile.shareRatings"

    /// The name you go by: the one set on the profile, else the one you
    /// first joined a group with, unless you picked it for that group
    /// alone. Empty when there is neither.
    @MainActor static func name(in clubs: ClubStore) -> String {
        let saved = (UserDefaults.standard.string(forKey: nameKey) ?? "").trimmingCharacters(in: .whitespaces)
        return saved.isEmpty ? clubs.memberships.first { $0.usesProfile != false }?.displayName ?? "" : saved
    }

    /// Remembers the name someone typed when joining or starting a
    /// group, if the profile has none yet, so the two start the same.
    static func adoptIfUnset(_ name: String) {
        let saved = UserDefaults.standard.string(forKey: nameKey) ?? ""
        if saved.trimmingCharacters(in: .whitespaces).isEmpty { UserDefaults.standard.set(name, forKey: nameKey) }
    }

    /// On unless turned off: groups reading a book with you see your stars.
    static var sharesRatings: Bool {
        let shareRatings = UserDefaults.standard.object(forKey: shareRatingsKey)
        switch shareRatings {
            case let bool as Bool:
                return bool
            default:
                return true
        }
    }

    /// Your colour, an index into `Identity.all`: your circle on the
    /// profile and beside your comments in every group.
    static let colorKey = "profile.color"

    /// The colour you picked, else one that follows from your name.
    @MainActor static func color(in clubs: ClubStore) -> Int {
        if let picked = UserDefaults.standard.object(forKey: colorKey) as? Int { return picked }
        return Identity.fallback(for: name(in: clubs))
    }

    /// A new name, here and in every group that knows you by the old
    /// one. A group where you chose a different name keeps it. Hands
    /// back the groups that kept the old name: a group allows three
    /// changes, or it could not be reached.
    @MainActor static func rename(to new: String, clubs: ClubStore, backup: ProfileBackup) async -> [String] {
        let old = name(in: clubs)
        UserDefaults.standard.set(new, forKey: nameKey)
        backup.schedule()
        var stuck: [String] = []
        for membership in clubs.memberships where !membership.token.isEmpty
            && membership.displayName == old && old != new {
            do {
                let state = try await ClubClient(host: membership.host)
                    .updateMe(clubID: membership.clubID, token: membership.token, displayName: new)
                clubs.apply(state, to: membership.id)
            } catch {
                stuck.append(membership.clubName)
            }
        }
        return stuck
    }

    /// A new colour, here and in every group. Quietly best-effort: a
    /// group that cannot be reached shows the old one until next time.
    @MainActor static func recolor(to index: Int, clubs: ClubStore, backup: ProfileBackup) async {
        UserDefaults.standard.set(index, forKey: colorKey)
        backup.schedule()
        for membership in clubs.memberships where !membership.token.isEmpty {
            if let state = try? await ClubClient(host: membership.host)
                .updateMe(clubID: membership.clubID, token: membership.token, color: index) {
                clubs.apply(state, to: membership.id)
            }
        }
    }
}

// MARK: - The Profile

/// The Final's Profile: who you are, and three counts. Books read opens
/// Completed, Backlog opens the Backlog; Pages read is only a number.
///
/// Everything here is read off the shelf each time it draws. A series
/// counts once, the way the shelf shows it, so forty chapters of a
/// manga are one book read, not forty. Your name and colour are set in
/// Settings › Profile, which the slider button opens.
struct ProfileView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ClubStore.self) private var clubs
    @Environment(\.colorScheme) private var scheme

    @AppStorage(Profile.nameKey) private var savedName = ""
    @AppStorage(Profile.colorKey) private var savedColor: Int?

    enum Route: Hashable {
        case completed, backlog, settings
    }

    /// Goes up each time the Profile is opened, which types the numbers
    /// out again. Not on the way back from one of its lists.
    @State private var opened = 0

    private var name: String {
        _ = savedName // observed, so a rename redraws
        let name = Profile.name(in: clubs)
        return name.isEmpty ? "Reader" : name
    }

    private var colour: Int {
        _ = savedColor // observed, so a new colour redraws
        return Profile.color(in: clubs)
    }

    var body: some View {
        let counts = Profile.Counts(store: store)
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // 40-point circles 8 apart, each in a 44-point target.
                    HStack(spacing: 4) {
                        Spacer(minLength: 0)
                        let card = ProfileCard(name: name, colour: colour, counts: counts, dark: scheme == .dark)
                        // The card is its own preview, drawn when the
                        // share sheet asks for it.
                        ShareLink(item: card, preview: SharePreview("\(name) on Shelf", image: card)) {
                            RoundGlyph(systemImage: "square.and.arrow.up")
                                .frame(width: Token.touchTarget, height: Token.touchTarget)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.drawn(in: Circle()))
                        .help("Share profile")
                        .accessibilityLabel("Share profile")
                        NavigationLink(value: Route.settings) {
                            RoundGlyph(systemImage: "slider.horizontal.3")
                                .frame(width: Token.touchTarget, height: Token.touchTarget)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.drawn(in: Circle()))
                        .help("Profile settings")
                        .accessibilityLabel("Profile settings")
                    }
                    .padding(.trailing, -2)
                    .frame(minHeight: Token.touchTarget)

                    ProfileBadge(name: name, colour: colour)

                    ProfileCounts(counts: counts, links: true, opened: opened)
                }
                .pageColumn(Token.Width.column)
            }
            .shelfScreen()
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .completed: CompletedView()
                case .backlog: BacklogView()
                case .settings: ProfileSettings()
                }
            }
        }
        .onAppear { opened += 1 }
    }
}

/// Your photo, or your colour with your initials, and your name under it.
private struct ProfileBadge: View {
    let name: String
    let colour: Int

    var body: some View {
        VStack(spacing: 14) {
            ColourDot(index: colour, initials: ColourDot.initials(name), size: 104, isYou: true)
            Text(name)
                .font(Token.sans(29, 540))
                .tracking(-0.14)
                .foregroundStyle(Token.text)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// The three counts, one above the next with a rule between: on the
/// Profile, where two of them open their lists, and on the card you
/// share, where none do.
struct ProfileCounts: View {
    let counts: Profile.Counts
    /// Books read and Backlog open their lists.
    var links = false
    /// Types the numbers out, again whenever this changes. Nil on the
    /// card, which is a picture.
    var opened: Int?

    var body: some View {
        VStack(spacing: 20) {
            rule
            item(0, counts.booksRead, "Books read", to: .completed)
            rule
            item(1, counts.pagesRead, "Pages read", to: nil)
            rule
            item(2, counts.backlog, "Backlog", to: .backlog)
        }
    }

    private var rule: some View {
        Rectangle()
            .fill(Token.rule)
            .frame(width: 1, height: 36)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func item(_ place: Int, _ number: Int, _ label: String, to route: ProfileView.Route?) -> some View {
        if links, let route {
            NavigationLink(value: route) { count(place, number, label, chevron: true) }
                .buttonStyle(.icon)
                .accessibilityHint("Shows the list")
        } else {
            count(place, number, label, chevron: false)
        }
    }

    private func count(_ place: Int, _ number: Int, _ label: String, chevron: Bool) -> some View {
        VStack(spacing: 8) {
            TypedText(text: number.formatted(), turn: opened, place: place)
                .font(Token.sans(31, 540))
                .tracking(-0.14)
                .foregroundStyle(Token.text)
                // As tall as the figure: the design sets it solid.
                .frame(height: 31)
            Text(label)
                .textStyle(.eyebrow)
                .foregroundStyle(chevron ? Token.accent : Token.text)
                // Hung off the words, not beside them in a row: the label
                // is what sits centred under the number.
                .overlay(alignment: .trailing) {
                    if chevron {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Token.accent)
                            .frame(width: 16, height: 16)
                            .offset(x: 20)
                    }
                }
        }
        .frame(minWidth: 120, minHeight: Token.touchTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A number typed out one figure at a time, behind a cursor in the
/// accent that goes once it is done.
///
/// The whole number is laid out from the start and only uncovered, so
/// nothing beside it moves, and VoiceOver reads it whole.
private struct TypedText: View {
    let text: String
    /// Types again when this changes. Nil shows the number as it is.
    let turn: Int?
    /// Which of the numbers this is: each starts a little after the one
    /// over it.
    let place: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Run: Equatable {
        let text: String
        let turn: Int?
    }

    @State private var run: Run?
    @State private var typed = 0
    @State private var cursor = false

    private var current: Run { Run(text: text, turn: turn) }
    private var still: Bool { turn == nil || reduceMotion }

    var body: some View {
        // Until the run for what is on screen has begun, nothing: the
        // number would otherwise flash before it is typed.
        let shown = still ? text.count : run == current ? typed : 0
        Text(text)
            .hidden()
            .overlay(alignment: .leading) {
                HStack(spacing: 2) {
                    Text(text.prefix(shown)).fixedSize()
                    if cursor, !still {
                        Capsule().fill(Token.accent).frame(width: 2, height: 26)
                    }
                }
                .accessibilityHidden(true)
            }
            .accessibilityRepresentation { Text(text) }
            .task(id: current) { await type() }
    }

    private func type() async {
        // A task starts over whenever its view comes back, such as from
        // one of the lists, with this number already typed.
        guard !still, run != current else { return }
        typed = 0
        cursor = false
        run = current
        do {
            try await Task.sleep(for: .milliseconds(150 + place * 260))
            cursor = true
            try await Task.sleep(for: .milliseconds(180))
            for count in 1 ... max(text.count, 1) {
                typed = count
                try await Task.sleep(for: .milliseconds(75))
            }
            try await Task.sleep(for: .milliseconds(320))
        } catch {}
        // Cut short, by leaving the page: the number must still be there
        // on the way back.
        if run == current { typed = text.count }
        cursor = false
    }
}

// MARK: - Sharing

/// What Share profile sends: a picture of your colour, your name and
/// the three counts, in the app's own look, light or dark as the
/// Profile is.
///
/// Drawn when the share sheet asks for it, not before: the Profile
/// redraws on every change to the shelf, and a picture made each time
/// would be thrown away nearly every time.
struct ProfileCard: Transferable, Sendable {
    let name: String
    let colour: Int
    let counts: Profile.Counts
    let dark: Bool

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { card in
            try await MainActor.run {
                let renderer = ImageRenderer(content: ProfileCardPicture(card: card))
                renderer.scale = 3
                guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
                return data
            }
        }
        .suggestedFileName("Shelf profile.png")
    }
}

/// The picture itself: the Profile's own layout on a card.
struct ProfileCardPicture: View {
    let card: ProfileCard

    var body: some View {
        VStack(spacing: 24) {
            ProfileBadge(name: card.name, colour: card.colour)
            ProfileCounts(counts: card.counts)
            Text("Shelf")
                .textStyle(.eyebrow)
                .foregroundStyle(Token.textMuted)
                .padding(.top, 4)
        }
        .padding(.vertical, 40)
        .frame(width: 360)
        .background(Token.background)
        // A picture is drawn light unless told otherwise.
        .environment(\.colorScheme, card.dark ? .dark : .light)
    }
}

// MARK: - Counting

extension Profile {
    /// The Profile's three numbers.
    struct Counts: Hashable, Sendable {
        var booksRead: Int
        var pagesRead: Int
        var backlog: Int

        @MainActor init(store: LibraryStore) {
            booksRead = ProfileTitle.all(in: store).filter(\.finished).count
            pagesRead = store.works.reduce(0) { $0 + $1.pagesRead }
            backlog = store.backlogUnread.count
        }
    }
}

extension Work {
    /// How many pages of this you have read, as Readium counts pages:
    /// its positions, about a screenful of a book each, one image of a
    /// comic. A finished book counts all of them; one under way, those
    /// up to where you are. A book marked finished without being
    /// opened counts none: nothing says how long it is.
    var pagesRead: Int {
        guard progress > 0 else { return 0 }
        let finished = progress >= ProfileTitle.done
        if let place = Self.place(in: locatorJSON) {
            guard finished, place.position > 1, let through = place.progression, through > 0 else {
                return place.position
            }
            // Readium puts position p of n at (p − 1) / n of the way
            // through, so n follows from the saved place. At the end
            // that is the saved position itself.
            return max(place.position, Int((Double(place.position - 1) / through).rounded()))
        }
        // A streamed chapter keeps how far through it is and how many
        // pages it has.
        if let count = streamPageCount, count > 0 {
            return finished ? count : min(count, Int((progress * Double(count)).rounded()))
        }
        return 0
    }

    private static func place(in json: String?) -> (position: Int, progression: Double?)? {
        guard
            let data = json?.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let locations = object["locations"] as? [String: Any],
            let position = (locations["position"] as? NSNumber)?.intValue
        else { return nil }
        return (position, (locations["totalProgression"] as? NSNumber)?.doubleValue)
    }
}

// MARK: - A title on the profile

/// A book, or a series taken as one. The shelf's own grouping: chapters
/// that share a `seriesKey` are one title.
struct ProfileTitle: Identifiable {
    enum Kind {
        case book(Work.ID)
        case series(key: String)
    }

    /// The same id the shelf and collections use: "book-…" or "series-…".
    let id: String
    let name: String
    let author: String?
    let kind: Kind
    /// Oldest first.
    let works: [Work]
    let rating: Double?

    var isSeries: Bool { if case .series = kind { true } else { false } }

    /// What the backup and the favourite know this title by.
    var backupKeys: [String] {
        if case let .series(key) = kind { return [Work.seriesBackupKey(key)] }
        return works[0].backupKeys
    }

    /// How far through: a series counts every chapter before the one
    /// you are on as read, so chapter 51 of 380 is about 13%, even if
    /// the earlier chapters were skipped rather than opened.
    var progress: Double {
        if finished { return 1 }
        guard isSeries, started, let at = works.firstIndex(where: { $0.id == next.id }) else {
            return works.map { min(max($0.progress, 0), 1) }.reduce(0, +) / Double(max(works.count, 1))
        }
        return (Double(at) + min(max(next.progress, 0), 1)) / Double(works.count)
    }
    var started: Bool { works.contains { $0.progress > 0 } }
    var finished: Bool { works.allSatisfy { $0.progress >= Self.done } }
    var isReading: Bool { started && !finished }

    var lastActivity: Date { works.map { $0.lastOpenedAt ?? $0.addedAt }.max() ?? .distantPast }
    var addedAt: Date { works.map(\.addedAt).min() ?? .distantPast }

    /// The cover that does not move: the first chapter's, as the shelf
    /// does it.
    var artwork: Work { works[0] }

    /// What Continue opens: the chapter you were last in, else the
    /// first one not yet read.
    /// For a series read a chapter at a time: the chapter you are on, as
    /// the shelf numbers it, and how far into it. A comment on a manga's
    /// page knows only its chapter and its place in that, so a group
    /// measures it against this rather than against `progress`. Nil for
    /// a book, and once every chapter is read.
    var chapterPlace: (chapter: Double, progress: Double)? {
        guard isSeries, !finished, let chapter = next.seriesOrder else { return nil }
        return (chapter, min(max(next.progress, 0), 1))
    }

    var next: Work {
        let open = works.filter { $0.progress > 0 && $0.progress < Self.done }
        if let last = open.max(by: { ($0.lastOpenedAt ?? .distantPast) < ($1.lastOpenedAt ?? .distantPast) }) {
            return last
        }
        return works.first { $0.progress < Self.done } ?? works[0]
    }

    /// "Chapter 3 of 380" once begun; before that, how long it is.
    var chapterLine: String {
        guard started, let at = works.firstIndex(where: { $0.id == next.id }) else {
            return "\(works.count) chapter\(works.count == 1 ? "" : "s")"
        }
        return "Chapter \(at + 1) of \(works.count)"
    }

    /// The reader does not always land on exactly 1 at the last page.
    static let done = 0.99

    func setRating(_ value: Double?, in store: LibraryStore) {
        switch kind {
        case let .book(id): store.setRating(value, for: id)
        case let .series(key): store.setSeriesRating(value, forSeries: key)
        }
    }

    static func all(in store: LibraryStore) -> [ProfileTitle] {
        var books: [ProfileTitle] = []
        var series: [String: [Work]] = [:]
        for work in store.works {
            if let key = work.seriesKey, work.seriesTitle != nil {
                series[key, default: []].append(work)
            } else {
                books.append(ProfileTitle(
                    id: "book-\(work.id)", name: work.title, author: work.author,
                    kind: .book(work.id), works: [work], rating: work.rating
                ))
            }
        }
        for (key, chapters) in series {
            books.append(Self.series(key: key, chapters: chapters, in: store))
        }
        return books
    }

    /// What a group book is on this shelf, or nil when there is no copy.
    ///
    /// A manga group reads the whole series under one ref, so its
    /// chapters are taken as one title, and how far through it you are
    /// is the series' progress: 63% into chapter 1 of 416 is not 63%.
    /// A novel's volumes each have their own ref, so a volume stays a
    /// book even when it belongs to a series.
    static func forSourceRef(_ ref: String, in store: LibraryStore) -> ProfileTitle? {
        let copies = store.works.filter { $0.sourceRef == ref }
        guard let first = copies.first else { return nil }
        if first.kind == .comic, let key = first.seriesKey, first.seriesTitle != nil {
            return series(key: key, chapters: store.works.filter { $0.seriesKey == key }, in: store)
        }
        let book = copies.first { $0.progress < done } ?? first
        return ProfileTitle(
            id: "book-\(book.id)", name: book.title, author: book.author,
            kind: .book(book.id), works: [book], rating: book.rating
        )
    }

    private static func series(key: String, chapters: [Work], in store: LibraryStore) -> ProfileTitle {
        let sorted = chapters.sorted {
            ($0.seriesOrder ?? .infinity, $0.addedAt) < ($1.seriesOrder ?? .infinity, $1.addedAt)
        }
        return ProfileTitle(
            id: "series-\(key)",
            name: sorted[0].seriesTitle ?? sorted[0].title,
            author: sorted.lazy.compactMap(\.author).first,
            kind: .series(key: key),
            works: sorted,
            rating: store.seriesRatings[key]
        )
    }
}
