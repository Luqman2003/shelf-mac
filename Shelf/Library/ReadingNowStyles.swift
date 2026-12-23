import SwiftUI

/// The two views of the Library's Reading now. Settings › Appearance ›
/// Library picks the one it opens in; the icons in its header switch
/// while you are there.
enum ReadingNowStyle: String, CaseIterable, Identifiable {
    case stack, grid

    static let key = "library.readingNow"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .stack: "Stack"
        case .grid: "Grid"
        }
    }

    var detail: String {
        switch self {
        case .stack: "Flip through your covers"
        case .grid: "Every book you’re reading at once"
        }
    }

    var icon: String {
        switch self {
        case .stack: "icon-stack"
        case .grid: "icon-grid"
        }
    }
}

/// What either view needs from the Library: the books, most recently
/// read first, how to open one, and which groups are reading it.
struct ReadingNowContext {
    let deck: [Work]
    let groups: (Work) -> [Membership]
    let open: (Work) -> Void
}

// MARK: - Shared pieces

extension Work {
    /// The name Reading now leads with: the series, when it is one,
    /// because that is what you are reading.
    var readingNowTitle: String { seriesTitle ?? title }

    /// Where you are, in words the app knows: the chapter of a series,
    /// "Chapter 2 of 31" for a book, or, until the book has been opened
    /// and its chapters counted, the last place the reader saved.
    @MainActor var readingNowWhere: String? {
        if seriesTitle != nil { return title }
        if let ref = sourceRef, let counted = BookChapters.shared.label(progress, in: ref) { return counted }
        if let data = locatorJSON?.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let chapter = object["title"] as? String,
           !chapter.trimmingCharacters(in: .whitespaces).isEmpty {
            return chapter
        }
        if let page { return "Page \(page)" }
        return nil
    }

    /// "Author · Chapter", or whichever of them there is.
    @MainActor var readingNowByline: String? {
        let parts = [seriesTitle == nil ? author : nil, readingNowWhere].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var readingNowPercent: String { "\(Int(progress * 100))%" }
}

/// A cover sized by its frame: artwork, or the drawn "no cover found".
///
/// `Equatable`, so a swipe moves the covers without drawing them again.
private struct ReadingNowCover: View, Equatable {
    let work: Work

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.work.id == b.work.id
            && a.work.title == b.work.title
            && a.work.seriesTitle == b.work.seriesTitle
            && a.work.author == b.work.author
            && a.work.kind == b.work.kind
            && a.work.customCover == b.work.customCover
            && a.work.coverURL == b.work.coverURL
    }

    var body: some View {
        CoverTile(
            title: work.readingNowTitle,
            kindLabel: work.kind.label,
            author: work.author,
            artworkURL: work.displayCoverURL,
            seed: coverSeed(work.readingNowTitle)
        )
    }
}

/// The accent pill that opens the reader, with a play mark.
private struct ContinueButton: View {
    var fullWidth = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "play.fill")
                    .font(.system(size: 12, weight: .regular))
                Text("Continue")
            }
        }
        .buttonStyle(.shelf(.primary, fullWidth: fullWidth, height: 44, fontSize: 15, padding: 18))
    }
}

/// The groups reading along, as their round marks.
private struct ReadingNowGroups: View {
    let groups: [Membership]

    var body: some View {
        if !groups.isEmpty {
            GroupMarks(groups: groups, size: 28, rim: Token.background)
        }
    }
}

/// The page dots: the current one a wider accent pill. Each can be
/// clicked.
private struct ReadingNowDots: View {
    let deck: [Work]
    let current: Work.ID
    let pick: (Work) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(deck) { work in
                let on = work.id == current
                Button { pick(work) } label: {
                    Capsule()
                        .fill(on ? Token.accentFill : Token.rule)
                        .frame(width: on ? 18 : 6, height: 6)
                        .frame(height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.icon)
                .accessibilityLabel("Show \(work.readingNowTitle)")
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
        .animation(.easeOut(duration: 0.3), value: current)
    }
}

/// READING NOW, with the two views' icons at the right. No count: the
/// dots under the stack say where you are.
private struct ReadingNowHeader: View {
    @Binding var style: ReadingNowStyle

    var body: some View {
        HStack {
            SectionLabel("Reading now")
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                ForEach(ReadingNowStyle.allCases) { option in
                    let on = option == style
                    Button {
                        withAnimation(.snappy) { style = option }
                    } label: {
                        Glyph(name: option.icon, size: 20)
                            .foregroundStyle(Token.text.opacity(on ? 1 : 0.3))
                            .padding(4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.icon)
                    .help("Show as a \(option.label.lowercased())")
                    .accessibilityLabel("Show as a \(option.label.lowercased())")
                    .accessibilityAddTraits(on ? [.isSelected] : [])
                }
            }
            .padding(.trailing, -4)
        }
    }
}

/// Which book is in front. Kept in Reading now rather than on the Library,
/// so turning to the next book redraws Reading now alone, not every
/// cover on the shelf under it.
private extension ReadingNowContext {
    func index(of id: Work.ID?) -> Int {
        deck.firstIndex { $0.id == id } ?? 0
    }

    func stepped(from id: Work.ID?, by step: Int) -> Work.ID {
        let count = deck.count
        let next = ((index(of: id) + step) % count + count) % count
        return deck[next].id
    }
}

// MARK: - The section

/// Reading now on the Library: its header, and the stack or the grid.
struct ReadingNowSection: View {
    let context: ReadingNowContext
    @Binding var style: ReadingNowStyle
    @State private var selected: Work.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ReadingNowHeader(style: $style)
            switch style {
            case .stack:
                StackReadingNow(context: context, selected: $selected)
            case .grid:
                GridReadingNow(deck: context.deck) { work in
                    selected = work.id
                    context.open(work)
                }
            }
        }
        .onAppear { if selected == nil { selected = context.deck.first?.id } }
    }
}

// MARK: - Stack

/// The book you are reading large, the next ones stacked behind it like
/// a hand of cards: each 56 points further right, 9% smaller from its
/// bottom-left corner, and a little darker. No box around it. Swipe or
/// drag left for the next, right for the one before; the book leaving the
/// front goes to the back. Clicking a cover opens that book.
private struct StackReadingNow: View {
    let context: ReadingNowContext
    @Binding var selected: Work.ID?

    private var index: Int { context.index(of: selected) }
    private var current: Work { context.deck[index] }

    var body: some View {
        HStack(alignment: .bottom, spacing: 40) {
            // Its own view, so the drag redraws the covers alone and not
            // the title, the bar and the buttons beside them as well.
            CoverStack(context: context, selected: $selected)
            words.frame(maxWidth: 440)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(current.readingNowTitle)
                    .font(Token.sans(26, 540))
                    .tracking(-0.5)
                    .foregroundStyle(Token.text)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let byline = current.readingNowByline {
                    Text(byline)
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .lineLimit(1)
                }
                HStack(spacing: 10) {
                    ProgressTrack(fraction: current.progress, height: 3)
                    Text(current.readingNowPercent)
                        .font(Token.sans(12, 480))
                        .foregroundStyle(Token.textMuted)
                        .monospacedDigit()
                }
                .padding(.top, 6)
            }
            // A new set of words for each book, one fading over the other.
            // Changed in place, the old title is morphed into the new one
            // letter by letter, and the swipe stuttered while it was drawn.
            .id(current.id)
            .transition(.opacity)
            .animation(.easeOut(duration: 0.25), value: current.id)

            HStack(spacing: 12) {
                ContinueButton { context.open(current) }
                ReadingNowGroups(groups: context.groups(current))
                Spacer(minLength: 8)
                if context.deck.count > 1 {
                    ReadingNowDots(deck: context.deck, current: current.id) { work in
                        withAnimation(CoverStack.turn) { selected = work.id }
                    }
                }
            }
        }
    }
}

/// The covers themselves, and the swipe that deals them.
///
/// While it is dragged, the cards behind move up as the front one leaves,
/// by how far it has gone. Letting go then finishes a move that is already
/// under way, from where it is, instead of starting a new one.
private struct CoverStack: View {
    let context: ReadingNowContext
    @Binding var selected: Work.ID?
    /// How far the front cover has been dragged sideways, so it follows
    /// the pointer rather than waiting for it to let go.
    @State private var drag: CGFloat = 0
    @State private var isHovered = false
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var size: Size = .large

    /// The Library's stack, and the small one kept while searching.
    enum Size {
        case large, mini

        var cover: CGSize { self == .large ? CGSize(width: 200, height: 300) : CGSize(width: 36, height: 54) }
        var step: CGFloat { self == .large ? 56 : 11 }
        /// How many show behind the front one.
        var behind: Int { self == .large ? 4 : 2 }
        /// How much of its size a card keeps for each place further back.
        var shrink: CGFloat { self == .large ? 0.91 : 0.9 }
        var radius: CGFloat { self == .large ? Token.coverRadius : 4 }
        func shadow(front: Bool) -> (opacity: Double, radius: CGFloat, y: CGFloat) {
            switch self {
            case .large: front ? (0.25, 18, 18) : (0.14, 10, 10)
            case .mini: front ? (0.22, 6, 6) : (0.12, 3, 3)
            }
        }
        /// How far a swipe goes, or is flung, before it turns a book.
        var swipe: (drag: CGFloat, fling: CGFloat) { self == .large ? (30, 80) : (20, 50) }
    }

    /// A spring that carries on at the speed the drag let go with,
    /// and settles without a long tail to wait through.
    static let turn = Animation.interpolatingSpring(mass: 1, stiffness: 260, damping: 30)

    private var index: Int { context.index(of: selected) }
    private var current: Work { context.deck[index] }

    /// How far through a turn the drag is, 0 to 1: left towards the
    /// next book, right towards the one before.
    private var progress: CGFloat { min(abs(drag) / size.cover.width, 1) }

    var body: some View {
        let count = context.deck.count
        let shown = min(count - 1, size.behind)
        ZStack(alignment: .bottomLeading) {
            ForEach(Array(context.deck.enumerated()), id: \.element.id) { offset, work in
                let depth = (offset - index + count) % count
                card(work, depth: depth, count: count)
            }
        }
        .frame(
            // Where the last card, the smallest, ends.
            width: size.step * CGFloat(shown) + size.cover.width * pow(size.shrink, CGFloat(shown)),
            height: size.cover.height,
            alignment: .bottomLeading
        )
        .contentShape(Rectangle())
        .overlay { if size == .large, count > 1 { arrows } }
        .onHover { isHovered = $0 }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .focusRing(isFocused, in: RoundedRectangle(cornerRadius: size.radius))
        .onKeyPress(.leftArrow) { turn(by: -1) }
        .onKeyPress(.rightArrow) { turn(by: 1) }
        .onKeyPress(.return) {
            open(current)
            return .handled
        }
        .gesture(SidewaysPan(
            isEnabled: count > 1,
            onMove: { across in
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { drag = across }
            },
            onEnd: { across, flung in
                let towards = abs(flung) > abs(across) ? flung : across
                withAnimation(Self.turn) {
                    drag = 0
                    if abs(across) >= size.swipe.drag || abs(flung) >= size.swipe.fling {
                        selected = context.stepped(from: current.id, by: towards < 0 ? 1 : -1)
                    }
                }
            }
        ))
        .accessibilityElement()
        .accessibilityLabel(current.readingNowTitle)
        .accessibilityHint("Opens the book")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(current) }
        .accessibilityAdjustableAction { direction in
            _ = turn(by: direction == .increment ? 1 : -1)
        }
    }

    /// ‹ and ›, over the covers' two edges.
    private var arrows: some View {
        HStack {
            RoundButton(systemImage: "chevron.left", label: "Previous book", style: .glass, size: 36) { _ = turn(by: -1) }
            Spacer()
            RoundButton(systemImage: "chevron.right", label: "Next book", style: .glass, size: 36) { _ = turn(by: 1) }
        }
        .padding(.horizontal, 12)
        .opacity(isHovered || isFocused ? 1 : 0)
        .animation(.easeOut(duration: 0.15), value: isHovered || isFocused)
    }

    /// Where a card sits, as a depth that need not be whole: the front
    /// is 0, the next 1. Mid-drag the cards behind are part of the way
    /// to the place they are about to take.
    private func spot(_ depth: Int, count: Int) -> CGFloat {
        guard depth > 0 else { return 0 }
        if drag < 0 { return CGFloat(depth) - progress }
        // Back a book: the last card comes round to the front, the rest
        // step back to make room.
        if drag > 0 {
            return depth == count - 1 ? CGFloat(depth) : CGFloat(depth) + progress
        }
        return CGFloat(depth)
    }

    private func card(_ work: Work, depth: Int, count: Int) -> some View {
        // Cards out of sight all wait in one place: each in its own had the
        // spring resizing every book in the deck on every frame, seen or
        // not. Not the last, which is the one that just left the front.
        let spot = spot(depth, count: count)
        let place = depth == count - 1 ? spot : min(spot, CGFloat(size.behind + 1))
        let visible = place <= CGFloat(size.behind)
        let scale = pow(size.shrink, place)
        let shape = RoundedRectangle(cornerRadius: size.radius)
        let shadow = size.shadow(front: depth == 0)
        return ReadingNowCover(work: work)
            .equatable()
            .frame(width: size.cover.width, height: size.cover.height)
            // Darker the further back: brightness 0.9, then 0.8.
            .overlay {
                shape.fill(Color.black.opacity(min(Double(place) * 0.1, 0.2)))
            }
            // The shadow is cast by a plain card behind the cover, not by
            // the cover itself: a shadow of the artwork has to be worked
            // out afresh on every frame of a swipe, and that was the lag.
            .background {
                shape
                    .fill(Color.black)
                    .shadow(
                        color: .black.opacity(shadow.opacity),
                        radius: shadow.radius,
                        y: shadow.y
                    )
                    .opacity(visible ? 1 : 0)
            }
            // One layer for the card and its shadow, moved as a whole.
            .compositingGroup()
            // Before it is moved, so what can be clicked moves with it.
            .contentShape(shape)
            .onTapGesture { open(work) }
            .scaleEffect(scale, anchor: .bottomLeading)
            .offset(x: size.step * min(place, CGFloat(size.behind)) + (depth == 0 ? drag : 0))
            .rotationEffect(.degrees(depth == 0 ? Double(drag / 40) : 0), anchor: .bottom)
            .opacity(visible ? 1 : 0)
            .zIndex(depth == 0 ? 1 : Double(-place))
            // Covers out of sight are not touched.
            .allowsHitTesting(visible)
    }

    /// The book opened is in front when you come back, also when it was
    /// one of those behind.
    private func open(_ work: Work) {
        selected = work.id
        context.open(work)
    }

    private func turn(by step: Int) -> KeyPress.Result {
        guard context.deck.count > 1 else { return .ignored }
        withAnimation(reduceMotion ? nil : Self.turn) {
            selected = context.stepped(from: current.id, by: step)
        }
        return .handled
    }
}

// MARK: - Grid

/// Every book in Reading now at once, for when there are too many to
/// swipe through. Clicking one opens it.
private struct GridReadingNow: View {
    @Environment(LibraryStore.self) private var store
    let deck: [Work]
    let pick: (Work) -> Void

    /// A tile carries the series' name and no chapter, so its bar is the
    /// series' too, counted as All books right below counts it.
    /// One pass for the whole grid, as a series can be a thousand chapters.
    private var progress: [Work.ID: Double] {
        let series = Set(deck.filter { $0.kind == .comic }.compactMap(\.seriesTitle))
        var totals: [String: (read: Double, count: Int)] = [:]
        if !series.isEmpty {
            for work in store.works {
                // The title first: a key takes the book's address apart.
                guard let title = work.seriesTitle, series.contains(title), let key = work.seriesKey else { continue }
                let so = totals[key] ?? (0, 0)
                totals[key] = (so.read + min(max(work.progress, 0), 1), so.count + 1)
            }
        }
        return Dictionary(deck.map { work in
            guard work.kind == .comic, let key = work.seriesKey, let all = totals[key] else { return (work.id, work.progress) }
            return (work.id, all.read / Double(all.count))
        }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        let progress = progress
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 20, alignment: .top)], spacing: 20) {
            ForEach(deck) { work in
                let fraction = progress[work.id] ?? work.progress
                let percent = "\(max(Int(fraction * 100), 1))%"
                Button { pick(work) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        ReadingNowCover(work: work)
                            .clipShape(.rect(cornerRadius: 4))
                            .coverLift(radius: 4)
                        Text(work.readingNowTitle)
                            .font(Token.sans(13, 480))
                            .foregroundStyle(Token.text)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            ProgressTrack(fraction: fraction, height: 3)
                            Text(percent)
                                .font(Token.sans(11, 400))
                                .foregroundStyle(Token.textMuted)
                                .monospacedDigit()
                                .fixedSize()
                        }
                        .padding(.top, -2)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.coverRadius)))
                .help(work.readingNowTitle)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("\(work.readingNowTitle), \(percent)")
                .accessibilityHint("Opens the book")
            }
        }
    }
}

// MARK: - While searching

/// Reading now kept to one row while you look for something: the stack
/// made small, with the front book's title, place and progress beside it.
struct CompactReadingNow: View {
    let context: ReadingNowContext
    @State private var selected: Work.ID?

    private var current: Work { context.deck[context.index(of: selected)] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Reading now")
            HStack(spacing: 14) {
                CoverStack(context: context, selected: $selected, size: .mini)
                VStack(alignment: .leading, spacing: 4) {
                    Button { context.open(current) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(current.readingNowTitle)
                                .font(Token.sans(15, 540))
                                .tracking(-0.14)
                                .foregroundStyle(Token.text)
                                .lineLimit(1)
                            if let byline = current.readingNowByline {
                                Text(byline)
                                    .font(Token.sans(12, 340))
                                    .foregroundStyle(Token.textMuted)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.icon)
                    .accessibilityLabel("Continue \(current.readingNowTitle)")
                    HStack(spacing: 8) {
                        ProgressTrack(fraction: current.progress, height: 3)
                            .frame(width: 72)
                        Text(current.readingNowPercent)
                            .font(Token.sans(12, 340))
                            .foregroundStyle(Token.textMuted)
                            .monospacedDigit()
                        Spacer(minLength: 4)
                        if context.deck.count > 1 {
                            CompactDots(deck: context.deck, current: context.index(of: selected)) { work in
                                withAnimation(CoverStack.turn) { selected = work.id }
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
        .onAppear { if selected == nil { selected = context.deck.first?.id } }
    }
}

/// Page dots that stay in a small space: five at most, in a window that
/// slides to keep the current book in view. A dot at an edge with more
/// books past it is smaller.
private struct CompactDots: View {
    let deck: [Work]
    let current: Int
    let pick: (Work) -> Void

    var body: some View {
        let window = ReadingNowDotWindow(count: deck.count, current: current)
        HStack(spacing: 5) {
            ForEach(Array(window.range), id: \.self) { index in
                let on = index == current
                let dot: CGFloat = window.isSmall(index) ? 3 : 5
                Button { pick(deck[index]) } label: {
                    Capsule()
                        .fill(on ? Token.accentFill : Token.rule)
                        .frame(width: on ? 14 : dot, height: dot)
                        .frame(height: 8)
                        .contentShape(Rectangle().inset(by: -6))
                }
                .buttonStyle(.icon)
                .accessibilityLabel("Show \(deck[index].readingNowTitle)")
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
        .animation(.easeOut(duration: 0.3), value: current)
    }
}

/// Which of the books get a dot in `CompactDots`.
struct ReadingNowDotWindow {
    static let most = 5

    let count: Int
    let current: Int

    var range: Range<Int> {
        guard count > Self.most else { return 0..<count }
        let start = min(max(current - Self.most / 2, 0), count - Self.most)
        return start..<(start + Self.most)
    }

    func isSmall(_ index: Int) -> Bool {
        guard index != current else { return false }
        return (index == range.lowerBound && range.lowerBound > 0)
            || (index == range.upperBound - 1 && range.upperBound < count)
    }
}
