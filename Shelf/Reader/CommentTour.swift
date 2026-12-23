import ReadiumShared
import SwiftUI

// Every comment in a book, one passage after another, as find-in-page
// steps through matches: the comments button on a group's book opens
// the reader this way. The passage is quoted large beside what was said
// about it, and the arrows on the glass bar move along.
//
// Only as far as you have read, and nothing here counts as reading:
// your place in the book stays where it is.

/// One commented passage, in book order.
struct CommentStop: Identifiable {
    let anchor: PassageAnchor
    let place: CommentPlace
    var id: String { anchor.id }
}

extension BookReader {
    var tourStops: [CommentStop] {
        var stops: [CommentStop] = []
        for thread in threads where !visibleComments(thread).isEmpty {
            guard let place = place(of: thread), hasReached(thread, at: place),
                  !stops.contains(where: { $0.anchor.isSamePassage(as: thread.anchor) })
            else { continue }
            stops.append(CommentStop(anchor: thread.anchor, place: place))
        }
        return stops.sorted { $0.place < $1.place }
    }

    private var savedProgress: Double { (store.work(id: work.id) ?? work).progress }

    private func hasReached(_ thread: ClubThread, at place: CommentPlace) -> Bool {
        guard isComic else {
            // The place saved is the top of a page, and the comment may
            // be at its foot.
            return savedProgress >= ProfileTitle.done || place.spot <= savedProgress + 1 / Double(max(positions.count, 1))
        }
        if let chapter = place.chapter, let mine = chapterNumber, chapter != mine { return chapter < mine }
        return (thread.anchor.progression ?? 0) <= savedProgress + 0.001
    }

    /// Where the next ones are for someone who has reached none yet.
    var tourAhead: CommentsAhead? {
        let here = isComic
            ? CommentPlace(chapter: chapterNumber, spot: savedProgress * Double(max(pager.count - 1, 0)))
            : CommentPlace(chapter: nil, spot: savedProgress)
        return commentsAhead(of: here)
    }

    func goToStop(_ index: Int) {
        let stops = tourStops
        guard stops.indices.contains(index) else { return }
        discardingDraft {
            tourIndex = index
            openPassage(stops[index].anchor)
        }
    }

    /// "Chapter I · page 4". `spot` is for a passage with no thread yet.
    func name(of anchor: PassageAnchor, at spot: Double? = nil) -> String {
        if let label = anchor.pageLabel { return label }
        let thread = threads.first { $0.anchor.isSamePassage(as: anchor) }
        guard let spot = thread.flatMap(place(of:))?.spot ?? anchor.progression ?? spot else { return "an earlier page" }
        let page = positions.filter { ($0.locations.totalProgression ?? 0) <= spot + 0.0001 }.count
        let chapter = chapterMarks.lastIndex { $0.start <= spot + 0.0001 }.map(chapterName)
        return [chapter, page > 0 ? "page \(page)" : nil].compactMap(\.self).joined(separator: " · ")
    }

    // MARK: The page

    var tourPage: some View {
        VStack(spacing: 0) {
            Text(work.seriesTitle ?? work.title)
                .font(Token.sans(13, 500))
                .foregroundStyle(chrome.muted)
                .lineLimit(1)
                .padding(.horizontal, 84)
                .padding(.top, 44)

            let stops = tourStops
            if !isTourReady {
                ProgressView().tint(chrome.accent)
                    .frame(maxHeight: .infinity)
            } else if stops.isEmpty {
                nothingReached
            } else {
                let index = min(tourIndex, stops.count - 1)
                ScrollView {
                    excerpt(stops[index])
                        .padding(.vertical, 24)
                        .frame(maxWidth: PageMargins.narrow.measure)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 32)
                .id(stops[index].id)
                .transition(.opacity)
                tourBar(at: index, of: stops)
                    .padding(.bottom, 20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.easeOut(duration: 0.2), value: tourIndex)
    }

    /// Which passage this is, how many there are, and the way to the ones
    /// either side.
    private func tourBar(at index: Int, of stops: [CommentStop]) -> some View {
        HStack(spacing: 4) {
            tourArrow("chevron.left", "Previous comment (⌥⌘↑)", to: index - 1, of: stops.count)
            HStack(spacing: 10) {
                Text(name(of: stops[index].anchor))
                    .font(Token.sans(14, 540))
                    .foregroundStyle(chrome.ink)
                    .lineLimit(1)
                Text("\(index + 1) of \(stops.count)")
                    .font(Token.sans(14, 480))
                    .monospacedDigit()
                    .foregroundStyle(chrome.muted)
                    .fixedSize()
            }
            tourArrow("chevron.right", "Next comment (⌥⌘↓)", to: index + 1, of: stops.count)
        }
        .padding(.horizontal, 4)
        .frame(height: 44)
        .shelfGlass(in: Capsule())
        .padding(.horizontal, 20)
    }

    private func tourArrow(_ symbol: String, _ help: String, to index: Int, of count: Int) -> some View {
        Button { goToStop(index) } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(chrome.ink)
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.drawn(in: Circle()))
        .opacity(index >= 0 && index < count ? 1 : 0.28)
        .disabled(index < 0 || index >= count)
        .help(help)
        .accessibilityLabel(symbol == "chevron.left" ? "Previous comment" : "Next comment")
    }

    private var nothingReached: some View {
        VStack(spacing: 16) {
            VStack(spacing: 4) {
                if let ahead = tourAhead {
                    let count = ahead.threads.reduce(0) { $0 + visibleComments($1.thread).count }
                    Text("\(count) \(count == 1 ? "comment" : "comments") waiting \(ahead.whereabouts)")
                        .font(Token.sans(16, 540))
                        .foregroundStyle(chrome.ink)
                    Text("No comments where you’ve read so far. You’ll see these when you get to them.")
                        .font(Token.sans(14, 340))
                        .foregroundStyle(chrome.muted)
                } else {
                    Text("No comments to show")
                        .font(Token.sans(16, 540))
                        .foregroundStyle(chrome.ink)
                    Text("They may have been deleted, or the group’s server can’t be reached.")
                        .font(Token.sans(14, 340))
                        .foregroundStyle(chrome.muted)
                }
            }
            .multilineTextAlignment(.center)
            Button("Close") { dismiss() }
                .buttonStyle(.shelf(.secondary, fullWidth: false, height: 44))
        }
        .padding(.horizontal, 40)
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private func excerpt(_ stop: CommentStop) -> some View {
        if let page = stop.anchor.page {
            TourComicPage(pages: { await comicPages(inChapter: stop.anchor.chapter) }, index: page, palette: chrome)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                if let chapter = stop.place.chapter, chapterMarks.indices.contains(Int(chapter)) {
                    Text(chapterMarks[Int(chapter)].title)
                        .textStyle(.eyebrow)
                        .foregroundStyle(chrome.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                QuotedPassage(anchor: stop.anchor, palette: chrome)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The pages of any chapter of this series on this Mac, or streamed
    /// to it: a group's comments run across all of them.
    private func comicPages(inChapter chapter: Double?) async -> (any ComicPages)? {
        let source: Work? = if let key = work.seriesKey, let chapter {
            store.chapters(inSeries: key).first { $0.seriesOrder == chapter }
        } else {
            work
        }
        guard let source else { return nil }
        if source.id == work.id, let publication { return ArchivePages(publication: publication) }
        if let streamed = streamedPages(of: source) { return streamed }
        guard let path = source.fileURL, let url = FileURL(url: path),
              let opened = try? await PublicationFactory.open(url)
        else { return nil }
        return ArchivePages(publication: opened)
    }
}

/// The passage in the words around it, marked the way the reader marks
/// the one that is open: solid, with soft edges.
private struct QuotedPassage: View {
    let anchor: PassageAnchor
    let palette: ReaderPalette

    var body: some View {
        Text("\(Text(Self.lead(anchor.before)))\(Text(anchor.exact).customAttribute(PassageMark()))\(Text(Self.tail(anchor.after)))")
            .font(Token.serifFont(19))
            .lineSpacing(7)
            .foregroundStyle(palette.ink)
            .textRenderer(PassageMarkRenderer(color: palette.accent.opacity(0.30)))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel("\(anchor.before ?? "") \(anchor.exact) \(anchor.after ?? "")")
    }

    /// The words before, from the start of a sentence when there is one:
    /// what was kept with the comment is cut off mid-word.
    static func lead(_ text: String?) -> String {
        guard let text, !text.isEmpty else { return "" }
        if let end = text.firstMatch(of: /[.!?…]["”’']?\s+/), end.range.upperBound < text.endIndex {
            return String(text[end.range.upperBound...]).spaced(after: true)
        }
        guard let space = text.firstIndex(of: " ") else { return text.spaced(after: true) }
        return "…" + String(text[text.index(after: space)...]).spaced(after: true)
    }

    static func tail(_ text: String?) -> String {
        guard let text, !text.isEmpty else { return "" }
        let whole = text.matches(of: /[.!?…]["”’']?(?=\s|$)/).last.map { String(text[..<$0.range.upperBound]) }
        let words = whole ?? (text.lastIndex(of: " ").map { String(text[..<$0]) + "…" } ?? text)
        return words.spaced(after: false)
    }
}

private extension String {
    /// A space between the passage and the words beside it. The anchor
    /// keeps them flattened, which takes off the one at the seam; none
    /// goes before closing punctuation or after an opening quote.
    func spaced(after: Bool) -> String {
        if after {
            guard let last, !last.isWhitespace, !"“‘([—".contains(last) else { return self }
            return self + " "
        }
        guard let first, !first.isWhitespace, !".,;:!?…”’)]—".contains(first) else { return self }
        return " " + self
    }
}

private struct PassageMark: TextAttribute {}

private struct PassageMarkRenderer: TextRenderer {
    let color: Color

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            let marked = line.filter { $0[PassageMark.self] != nil }.map(\.typographicBounds.rect)
            if let first = marked.first {
                let box = marked.dropFirst().reduce(first) { $0.union($1) }
                context.fill(Path(roundedRect: box.insetBy(dx: -2, dy: -1), cornerRadius: 2), with: .color(color))
            }
        }
        for line in layout { context.draw(line) }
    }
}

/// The comic's page a comment is about, whole.
private struct TourComicPage: View {
    let pages: () async -> (any ComicPages)?
    let index: Int
    let palette: ReaderPalette

    @State private var image: UIImage?
    @State private var missing = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else if missing {
                Text("This page isn’t on your Mac.")
                    .font(Token.sans(14, 340))
                    .foregroundStyle(palette.muted)
            } else {
                ProgressView().tint(palette.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .containerRelativeFrame(.vertical) { height, _ in max(height * 0.72, 200) }
        .task {
            if let data = await pages()?.page(index) { image = await UIImage.unpacked(data) }
            missing = image == nil
        }
    }
}
