import ReadiumNavigator
import ReadiumShared
import SwiftUI
import WebKit

/// One open book: its page, the bars and cards over it, and the comments
/// beside it.
///
/// This file holds the state and how the parts sit together. The rest is in
/// extensions, one per job:
///
/// - `+Loading` opens the file and finds its chapters
/// - `+Page` draws the page and says how it looks
/// - `+Place` keeps where you are, and goes elsewhere in the book
/// - `+Turning` answers the keys, clicks and swipes
/// - `+Chapters` is what comes after the last page
/// - `+Bars` and `+Cards` draw what floats over the page
/// - `+Comments` and `+Threads` are the groups' conversation, and `+Visit` is
///   coming to a comment from Activity
///
/// The state is internal rather than `private` only because Swift hides
/// `private` from extensions in other files. Nothing outside the reader
/// uses it.
struct BookReader: View {
    /// Where a book opens.
    enum Entry {
        /// Where it was left, as always.
        case saved
        /// Come to from the end of the chapter before.
        case firstPage
        /// Come back to from the start of the chapter after.
        case lastPage
    }

    /// Going to a page of a chapter: the chapter, and which move in it.
    struct Move: Equatable {
        let href: String
        let count: Int

        /// The page may not have spoken since the chapter changed, and the
        /// last report is then about the chapter before.
        init(to locator: Locator, report: PageScript.Report?) {
            href = locator.href.string
            let isHere = report.flatMap { AnyURL(string: $0.href) }?.isEquivalentTo(locator.href.removingFragment()) ?? false
            count = isHere ? report?.moves ?? 0 : 0
        }
    }

    /// What is open over the page. One at a time.
    enum Card { case chapters, options }

    @Environment(LibraryStore.self) var store
    @Environment(ClubStore.self) var clubs
    @Environment(ActivityStore.self) var activity
    @Environment(PlaceSync.self) var places
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) var isVoiceOverOn

    let work: Work
    let entry: Entry
    /// Opened from Activity, at a comment.
    let visit: ReaderVisit?
    /// Stepping through the group's comments rather than reading.
    let tour: Bool
    /// Another chapter of the series, in place of this one.
    let onOpenChapter: (Work, Entry) -> Void

    // MARK: The book

    @State var publication: Publication?
    @State var offlineRules: WKContentRuleList?
    @State var error: String?
    /// A book of pictures. Decided by the file, once it is open.
    @State var isComic = false
    /// Where `.lastPage` lands, worked out once the file is open.
    @State var entryLocator: Locator?
    @State var contents: [TOCEntry] = []
    @State var positions: [Locator] = []
    /// Where each chapter begins, as a fraction of the whole book. The
    /// titles are in the table of contents and the fractions are in
    /// `positions`: this is the join between the two.
    @State var chapterMarks: [ChapterMark] = []

    // MARK: The place

    @State var controller = ReaderController()
    @State var pager = ComicPager()
    /// How far through the whole book, 0 to 1.
    @State var progress: Double
    @State var chapterTitle: String?
    /// What the book's page last said: its chapter, and which page of it.
    @State var report: PageScript.Report?
    /// The last time you went somewhere in the book, which is when its place
    /// was saved.
    @State var lastMove: Move?
    /// Offered at the top of the page until it is answered.
    @State var laterPlace: LaterPlace?
    /// Where the chapter on screen starts and ends in the whole book, so a
    /// page turn can move the percentage before Readium says.
    @State var chapterSpan: ClosedRange<Double>?
    /// Still at the visited passage: nothing is recorded until Return.
    @State var isVisiting: Bool

    // MARK: The page

    /// The window, less nothing: the bars float and the title bar is part
    /// of the page.
    @State var window = CGSize.zero
    @State var turns = PageTurns()
    @State var bars = ReaderBars()
    /// The card past the last page, or before the first.
    @State var end: ChapterEnd?
    @State var card: Card?
    /// The page edge the pointer is at.
    @State var hoveredEdge: HorizontalEdge?
    /// Where the progress line is being dragged to. Nil when it is not.
    @State var scrubbing: Double?
    @State var openImage: BookImage?
    /// Where the Comment button goes: beside the words selected.
    @State var selectionBox: CGRect?
    /// Whether words on the page are selected, with or without a group to
    /// comment in.
    @State var isSelecting = false
    @State var isPointerOnBar = false
    @FocusState var isBarFocused: Bool

    // MARK: Comments

    /// Every group with this edition on its shelf, in the order you joined
    /// them. Their comments are shown together.
    @State var groups: [Membership] = []
    /// Every group's threads, together. Their ids are the servers' own and
    /// random, so two groups' never collide.
    @State var threads: [ClubThread] = []
    /// Which group each thread is in.
    @State var threadGroups: [String: Membership.ID] = [:]
    /// Where each thread's passage is in this copy. A thread missing from
    /// here is one whose words are not in this file.
    @State var placed: [String: Locator] = [:]
    /// The same for a comic: which page of this chapter each thread is on.
    @State var placedPages: [String: Int] = [:]
    /// The newest comment you have been shown in each group, in its
    /// server's milliseconds. Comments the server called new but older than
    /// this were read in this sitting.
    @State var seenUpTo: [Membership.ID: Double] = [:]
    /// What was unread when the passage was opened, so those stay marked
    /// "New" while you read them.
    @State var newComments: Set<String> = []
    /// The passage whose comments are open.
    @State var passage: OpenPassage?
    /// The comment being written. Kept out here, so that turning the page
    /// or closing the book can ask about it.
    @State var draft = CommentDraft()
    /// What to do once the comment being written may be thrown away.
    @State var discarding: DiscardThen?
    /// Finding the page's comments, after it has turned.
    @State var following: Task<Void, Never>?
    /// The comment to mark when the passage's comments open.
    @State var focusComment: String?
    @State var tourIndex = 0
    /// Whether the comments have been fetched and placed.
    @State var isTourReady = false

    // MARK: Settings

    @AppStorage("reader.fontSize") var fontSize = ReaderSettings.defaultFontSize
    @AppStorage("reader.lineHeight") var lineHeight = ReaderSettings.defaultLineHeight
    @AppStorage("reader.margins") var margins = ReadingLook.comfortable.margins
    @AppStorage("reader.paragraphs") var paragraphs = ReadingLook.comfortable.paragraphs
    /// Whether "Choose how pages look" has been answered: once, ever.
    @AppStorage("reader.lookPicked") var lookPicked = false
    @AppStorage("reader.font") var readerFont = ReaderFont.newsreader
    /// The page chosen for when it does not match the app.
    @AppStorage("reader.page") var chosenPage = ReaderTheme.light
    /// Which dark page the app's Dark stands for: the last one chosen.
    @AppStorage("reader.darkPage") var darkPage = ReaderTheme.dim
    /// The page follows the app's theme, and choosing a page changes it.
    @AppStorage("reader.matchApp") var matchApp = true
    @AppStorage("theme") var appTheme = Theme.auto.rawValue
    @AppStorage("reader.format.book") var bookFormat = ReadingFormat.saved(comic: false)
    @AppStorage("reader.format.comic") var comicFormat = ReadingFormat.saved(comic: true)
    @AppStorage("reader.book.spread") var isBookPaired = true
    @AppStorage("reader.comic.spread") var isComicPaired = true
    @AppStorage("reader.showComments") var showComments = true
    @AppStorage("reader.commentMarker") var commentMarker = CommentMarker.halfHighlight
    @AppStorage("social") var social = true

    /// The colors the page is showing, which change a few frames after the
    /// ones chosen. The bars are painted from these, or they would change
    /// first and the page follow.
    @State var appliedPalette: ReaderPalette?

    init(
        work: Work,
        entry: Entry = .saved,
        visit: ReaderVisit? = nil,
        tour: Bool = false,
        onOpenChapter: @escaping (Work, Entry) -> Void = { _, _ in }
    ) {
        self.work = work
        self.entry = entry
        self.visit = visit
        self.tour = tour
        self.onOpenChapter = onOpenChapter
        _isVisiting = State(initialValue: visit != nil || tour)
        let start: Double = switch entry {
        case .saved: work.progress
        case .firstPage: 0
        case .lastPage: 1
        }
        _progress = State(initialValue: start)
    }

    // MARK: Body

    var body: some View {
        // Laid over the background, which is always the window's own size: a
        // stack would stay as tall as the page in it when the window shrinks.
        chrome.bg
            .onGeometryChange(for: CGSize.self) { $0.size } action: { window = $0 }
            .overlay(alignment: .topLeading) {
                pageArea.frame(width: area.width, height: area.height)
            }
            .overlay(alignment: .trailing) { commentsPanel }
            .ignoresSafeArea()
            // The glass and the system's own parts follow the page, not the app.
            .preferredColorScheme(pageScheme)
            .onChange(of: pageScheme, initial: true) { ReaderPresence.shared.pageScheme = pageScheme }
            .dropdownHost()
            .background { keys }
            // Esc would close the book, and lose a comment being written.
            .interactiveDismissDisabled()
            .modifier(ReaderCommands(reader: self))
            .modifier(ReaderEvents(reader: self))
            .shelfDialog(item: $discarding) { discard in
                DialogText(title: "Discard this comment?", message: "What you’ve written won’t be sent.")
                DialogButtons(cancel: "Keep writing", confirm: "Discard", destructive: true) {
                    discard.run()
                }
            }
    }

    /// The room the page has: the window, less the comments.
    var area: CGSize {
        CGSize(width: max(window.width - (isPanelOpen ? CommentsPanel.width : 0), 0), height: window.height)
    }

    /// The page and everything that belongs to it, which moves over when the
    /// comments open.
    private var pageArea: some View {
        ZStack {
            if window != .zero {
                page
            }
            if error == nil {
                edges
                runningInfo
                pageBadge
                barsOverPage
                laterPlaceOffer
                selectionButton
                endCard
                cards
                lookPicker
            }
        }
        .onContinuousHover { hover in pointerMoved(hover) }
        .environment(\.colorScheme, pageTheme.isDark ? .dark : .light)
    }
}
