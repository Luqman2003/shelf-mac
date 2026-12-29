import SwiftUI

/// What floats over the page: Back at the top, the progress card and ··· at
/// the foot, and the arrows at the sides. They only fade, and the page never
/// makes room for them, so showing them does not move a word.
extension BookReader {
    var barsOverPage: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                glassButton("chevron.left", label: isVisiting ? "Back to Activity" : tour ? "Close" : "Back to library", shortcut: "⌘[") {
                    close()
                }
                Spacer(minLength: 8)
                if isVisiting, !tour { returnButton }
            }
            .padding(.leading, 20)
            .padding(.trailing, 20)
            .padding(.top, 40)
            Spacer(minLength: 0)
            if !tour { foot }
        }
        .focused($isBarFocused)
        .opacity(bars.isShown || tour ? 1 : 0)
        .allowsHitTesting(bars.isShown || tour)
        .animation(fade, value: bars.isShown)
    }

    /// Why the bars stay where they are, whatever the pointer does.
    var holdsBars: Bool {
        isVoiceOverOn || card != nil || isBarFocused || isPointerOnBar || scrubbing != nil || isVisiting
    }

    func glassButton(_ systemImage: String, label: String, shortcut: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(chrome.ink)
                .frame(width: 44, height: 44)
                .shelfGlass(in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.drawn(in: Circle()))
        .onHover { isPointerOnBar = $0 }
        .help(shortcut.map { "\(label) (\($0))" } ?? label)
        .accessibilityLabel(label)
    }

    /// Opened from Activity: on to where you left off.
    private var returnButton: some View {
        Button {
            withAnimation(fade) { endVisit() }
        } label: {
            Label("Return to \(returnLabel)", systemImage: "arrow.uturn.backward")
        }
        .buttonStyle(.shelf(.primary, fullWidth: false))
        .accessibilityHint("Goes back to where you were reading")
    }

    // MARK: The foot

    /// The progress card and ···, 8 apart. Their cards open above them.
    private var foot: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                ProgressCard(
                    place: placeLabel,
                    progress: progress,
                    hasChapters: hasChapters,
                    palette: chrome,
                    scrubbing: $scrubbing,
                    openChapters: { toggle(.chapters) },
                    seek: { seek(to: $0) }
                )
                .frame(maxWidth: 560)
                .onHover { isPointerOnBar = $0 }
                glassButton("ellipsis", label: "Reading options", shortcut: "⌥⌘O") { toggle(.options) }
                    .accessibilityValue(card == .options ? "Open" : "Closed")
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    /// Where in the book a fraction of it is. A book says its chapter. A
    /// comic's pages have no names: a chapter of a series says which chapter
    /// it is, and a comic on its own says which page.
    private func placeLabel(at fraction: Double) -> String {
        guard isComic else {
            return scrubbing == nil ? currentChapter ?? "" : chapterTitle(at: fraction) ?? ""
        }
        if work.seriesKey != nil { return work.title }
        let page = scrubbing == nil ? pager.page : ComicPager.page(at: fraction, of: pager.count)
        return "Page \(page + 1) of \(pager.count)"
    }

    // MARK: The sides

    /// The arrow at the edge the pointer is on. Only drawn here: a click at
    /// the edge is the page's own (`PageGestures.wayAtEdge`), so that a swipe
    /// there still turns the page.
    @ViewBuilder
    var edges: some View {
        if let hoveredEdge, hasPage(ReadingWay(toward: hoveredEdge, rightToLeft: isRightToLeft)) {
            let size = min(44, layout.turnWidth - 4)
            Image(systemName: hoveredEdge == .leading ? "chevron.left" : "chevron.right")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(chrome.ink)
                .frame(width: size, height: size)
                .shelfGlass(in: Circle())
                .frame(width: layout.turnWidth)
                .frame(maxWidth: .infinity, alignment: hoveredEdge == .leading ? .leading : .trailing)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transition(.opacity)
        }
    }

    // MARK: Running title and page number

    /// How many pages are left in the chapter after what is showing. A
    /// spread is one page.
    private var pagesLeft: Int? {
        if isComic { return pager.showing.last.map { pager.count - 1 - $0 } }
        guard let page = report?.page, let pages = report?.pages else { return nil }
        return max(pages - 1 - page, 0)
    }

    /// "5 pages left in chapter". A comic on its own is its own chapter.
    private var pagesLeftLabel: String? {
        guard let left = pagesLeft else { return nil }
        let place = isComic && work.seriesKey == nil ? "" : " in chapter"
        return switch left {
        case 0: "Last page" + place
        case 1: "1 page left" + place
        default: "\(left) pages left" + place
        }
    }

    /// The line at the top of the page and the number at its foot. A book
    /// always has them: its title, which becomes the pages left while the
    /// bars are up, and the page in the chapter. A comic's pages run to the
    /// edges, so it has only the pages left, and only with the bars. The top
    /// line steps aside for the offer of a later place.
    @ViewBuilder
    var runningInfo: some View {
        let showsBars = bars.isShown
        let top = laterPlace != nil ? nil : isComic ? (showsBars ? pagesLeftLabel : nil) : (showsBars ? pagesLeftLabel ?? work.title : work.title)
        let bottom = isComic || showsBars ? nil : scrolls ? "\(Int(progress * 100))%" : report?.page.map { "\($0 + 1)" }
        if canRead, !isVisiting {
            ZStack {
                // Scrolling, the text runs on under both lines: a band in
                // the page's color keeps them apart.
                if scrolls, !isComic {
                    VStack(spacing: 0) {
                        chrome.bg.frame(height: layout.insets.top - 6)
                        Spacer(minLength: 0)
                        chrome.bg.frame(height: 56)
                    }
                }
                VStack(spacing: 0) {
                    if isComic {
                        if let top { overArt(top) }
                    } else {
                        Text(top ?? " ")
                            .font(Token.sans(13, 500))
                            .lineLimit(1)
                            .padding(.horizontal, 84)
                            .padding(.top, 44)
                            .contentTransition(.opacity)
                            .accessibilityHidden(top == nil)
                    }
                    Spacer(minLength: 0)
                    Text(bottom ?? " ")
                        .font(Token.sans(12, 500))
                        .monospacedDigit()
                        .padding(.bottom, 24)
                        .accessibilityHidden(bottom == nil)
                }
                .foregroundStyle(chrome.muted)
            }
            .allowsHitTesting(false)
            .animation(fade, value: showsBars)
        }
    }

    /// The same line over a comic, on glass: art of any color is behind it.
    private func overArt(_ line: String) -> some View {
        Text(line)
            .font(Token.sans(13, 500))
            .lineLimit(1)
            .foregroundStyle(chrome.ink)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .shelfGlass(in: Capsule())
            .padding(.top, 44)
            .transition(.opacity)
    }
}

/// The chapter and how far through, over the progress line, on glass. The
/// words open the chapters. Clicking or dragging the line moves the book.
private struct ProgressCard: View {
    /// What is at a fraction of the book.
    let place: (Double) -> String
    let progress: Double
    let hasChapters: Bool
    let palette: ReaderPalette
    @Binding var scrubbing: Double?
    let openChapters: () -> Void
    let seek: (Double) -> Void

    private static let inset: CGFloat = 18

    @State private var width: CGFloat = 1

    var body: some View {
        let shown = scrubbing ?? progress
        VStack(spacing: 0) {
            Button(action: openChapters) {
                HStack(spacing: 8) {
                    Text(place(shown))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(Int(shown * 100))%")
                        .monospacedDigit()
                        .foregroundStyle(palette.muted)
                    if hasChapters {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                    }
                }
                .font(Token.sans(13, 480))
                .padding(.horizontal, Self.inset)
                .frame(height: 38)
                .contentShape(Rectangle())
            }
            .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: 12)))
            .disabled(!hasChapters)
            .help(hasChapters ? "Chapters (⌥⌘T)" : "")
            .accessibilityLabel(hasChapters ? "Chapters" : place(shown))
            .accessibilityValue("\(Int(shown * 100)) percent")

            line(shown)
        }
        .frame(height: 64, alignment: .top)
        .shelfGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(alignment: .topLeading) {
            if scrubbing != nil { bubble(at: shown) }
        }
    }

    private func line(_ shown: Double) -> some View {
        Capsule()
            .fill(scrubbing == nil ? palette.line : palette.ink.opacity(0.35))
            .overlay(alignment: .leading) {
                Capsule().fill(palette.accentFill).frame(width: max(3, width * shown))
            }
            .overlay(alignment: .leading) {
                Circle()
                    .fill(.white)
                    .frame(width: 14, height: 14)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .offset(x: width * shown - 7)
            }
            .frame(height: 4)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max($0, 1) }
            // Easier to hit than its four points.
            .frame(height: 26)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { scrubbing = min(max($0.location.x / width, 0), 1) }
                    .onEnded { _ in
                        if let scrubbing { seek(scrubbing) }
                        scrubbing = nil
                    }
            )
            .padding(.horizontal, Self.inset)
            .accessibilityElement()
            .accessibilityLabel("Progress")
            .accessibilityValue("\(Int(shown * 100)) percent")
            .accessibilityAdjustableAction { direction in
                seek(min(max(progress + (direction == .increment ? 0.02 : -0.02), 0), 1))
            }
    }

    /// What you are about to land on, over the thumb.
    private func bubble(at fraction: Double) -> some View {
        // A fixed width, so that it can be kept on the card at both ends.
        let size = CGSize(width: 200, height: 46)
        let middle = Self.inset + width * fraction - size.width / 2
        return VStack(alignment: .leading, spacing: 1) {
            Text(place(fraction))
                .font(Token.sans(12, 540))
                .lineLimit(1)
            Text("\(Int(fraction * 100))%")
                .font(Token.sans(11, 340))
                .monospacedDigit()
                .opacity(0.8)
        }
        .foregroundStyle(palette.onAccent)
        .padding(.horizontal, 10)
        .frame(width: size.width, height: size.height, alignment: .leading)
        .background(palette.accentFill, in: RoundedRectangle(cornerRadius: 8))
        .offset(x: min(max(middle, 0), max(0, width + 2 * Self.inset - size.width)), y: -size.height - 8)
        .allowsHitTesting(false)
    }
}
