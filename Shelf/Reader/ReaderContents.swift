import ReadiumNavigator
import ReadiumShared
import SwiftUI

/// One chapter's starting point in the book.
struct ChapterMark {
    let start: Double
    let title: String

    /// Pairs the table of contents with the positions list.
    ///
    /// `positionsByResource` is indexed by reading order, so a chapter's
    /// start is the first position of whichever spine item its TOC entry
    /// points at. Fragments are stripped before matching: an entry
    /// aimed at `ch7.xhtml#part2` still belongs to `ch7.xhtml`, and
    /// resolving within a file would need the rendered layout, which
    /// does not exist until the page is shown.
    static func build(
        contents: [TOCEntry],
        readingOrder: [ReadiumShared.Link],
        positionsByResource: [[Locator]]
    ) -> [ChapterMark] {
        let starts = contents.compactMap { entry -> ChapterMark? in
            let target = entry.link.url().removingFragment()
            guard
                let index = readingOrder.firstIndex(where: {
                    $0.url().removingFragment().isEquivalentTo(target)
                }),
                index < positionsByResource.count,
                let start = positionsByResource[index].first?.locations.totalProgression
            else { return nil }
            return ChapterMark(start: start, title: entry.title)
        }

        // Sub-chapters in the same file share a start. Keeping the first
        // keeps the parent, because `flatten` is depth-first; the
        // offsets make that tie-break explicit rather than relying on
        // `sorted` being stable, which Swift does not promise. A
        // numbered one goes before either: Project Gutenberg's books
        // often repeat the title in chapter one's file, and the chapter
        // would be called "DRACULA".
        var seen = Set<Double>()
        return starts.enumerated()
            .sorted {
                ($0.element.start, $0.element.number == nil ? 1 : 0, $0.offset)
                    < ($1.element.start, $1.element.number == nil ? 1 : 0, $1.offset)
            }
            .map(\.element)
            .filter { seen.insert($0.start).inserted }
    }

    /// The number a title gives, as it writes it: "II" for "Chapter II:
    /// The Pool of Tears". Nil for one that gives none.
    var number: String? { Self.number(in: title) }

    static func number(in title: String) -> String? {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
            .firstMatch(of: /(?i)^(?:chapter|ch\.?)\s*([0-9]+(?:\.[0-9]+)?|[ivxlc]+)\b/)
            .map { $0.1.uppercased() }
    }

    /// The ones to count for "Chapter 2 of 27". Where a book numbers its
    /// chapters that is those, without the title page and the contents
    /// it lists beside them, so the count agrees with the headings.
    static func counted(_ marks: [ChapterMark]) -> [ChapterMark] {
        let numbered = marks.filter { $0.number != nil }
        return numbered.count >= 2 && numbered.count * 2 >= marks.count ? numbered : marks
    }
}

/// One row of the table of contents.
///
/// EPUB tables of contents nest, sometimes several deep. Flattening with
/// a depth keeps the list a list — indentation reads the hierarchy fine
/// and nothing has to be expanded to reach a chapter.
struct TOCEntry: Identifiable {
    let id = UUID()
    let title: String
    let depth: Int
    let link: ReadiumShared.Link

    static func flatten(_ links: [ReadiumShared.Link], depth: Int = 0) -> [TOCEntry] {
        links.flatMap { link -> [TOCEntry] in
            let title = (link.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let row = title.isEmpty
                ? []
                : [TOCEntry(title: title, depth: depth, link: link)]
            return row + flatten(link.children, depth: depth + 1)
        }
    }
}

/// One row of the Chapters card: a chapter in the book's contents, or
/// another chapter of a manga on the shelf.
struct ChapterRow: Identifiable {
    let id: String
    let number: String
    let title: String
    /// "Reading · 3%", "Up next", "Not downloaded".
    let detail: String?
    let isCurrent: Bool
    /// How deep in the contents: sub-chapters are set in.
    var depth = 0
    var canOpen = true
}

/// Every chapter, the one being read washed in the accent with how far
/// through. ↑ and ↓ move along the list and Return opens.
struct ChaptersCard: View {
    let palette: ReaderPalette
    let rows: [ChapterRow]
    let close: () -> Void
    let go: (ChapterRow) -> Void

    /// The row the arrow keys are on.
    @State private var picked: ChapterRow.ID?
    @State private var listHeight: CGFloat = 0
    @AccessibilityFocusState private var isTitleFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Chapters")
                    .textStyle(.title)
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($isTitleFocused)
                Text("\(rows.count)")
                    .textStyle(.subhead)
                    .foregroundStyle(palette.muted)
                Spacer(minLength: 8)
                CloseButton(ink: palette.muted, action: close)
            }
            .padding(.leading, 20)
            .padding(.trailing, 14)
            .frame(height: 56)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { row in
                            Button { go(row) } label: {
                                ChapterRowLabel(row: row, isPicked: row.id == picked, palette: palette)
                            }
                            .buttonStyle(.drawn(in: Rectangle()))
                            .disabled(!row.canOpen)
                            .id(row.id)
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
                }
                .frame(maxHeight: listHeight == 0 ? nil : listHeight)
                .onAppear {
                    picked = rows.first(where: \.isCurrent)?.id
                    if let picked { proxy.scrollTo(picked, anchor: .center) }
                    isTitleFocused = true
                }
                .background { keys(proxy) }
            }
        }
        .frame(width: 360)
        .frame(maxHeight: 520)
        .fixedSize(horizontal: false, vertical: true)
        .pageCard(palette)
    }

    private func keys(_ proxy: ScrollViewProxy) -> some View {
        HeldKeys(keys: [
            HeldKey(input: UIKeyCommand.inputDownArrow) { move(by: 1, proxy) },
            HeldKey(input: UIKeyCommand.inputUpArrow) { move(by: -1, proxy) },
            HeldKey(input: "\r") {
                if let row = rows.first(where: { $0.id == picked }), row.canOpen { go(row) }
            },
        ])
    }

    private func move(by step: Int, _ proxy: ScrollViewProxy) {
        let here = rows.firstIndex { $0.id == picked } ?? (step > 0 ? -1 : rows.count)
        guard rows.indices.contains(here + step) else { return }
        picked = rows[here + step].id
        proxy.scrollTo(rows[here + step].id)
    }
}

private struct ChapterRowLabel: View {
    let row: ChapterRow
    let isPicked: Bool
    let palette: ReaderPalette

    @Environment(\.isControlHovered) private var isHovered

    var body: some View {
        HStack(spacing: 14) {
            Text(row.number)
                .font(Token.sans(13, 480))
                .monospacedDigit()
                .foregroundStyle(row.isCurrent ? palette.accent : palette.muted)
                .frame(minWidth: 20, alignment: .leading)
            Text(row.title)
                .font(Token.sans(15, row.isCurrent ? 540 : 340))
                .foregroundStyle(row.isCurrent ? palette.accent : row.canOpen ? palette.ink : palette.muted)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let detail = row.detail {
                Text(detail)
                    .textStyle(.footnote)
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
            }
        }
        .padding(.leading, 20 + CGFloat(row.depth) * 16)
        .padding(.trailing, 20)
        .padding(.vertical, 12)
        .frame(minHeight: 48)
        .background(isHovered || isPicked ? palette.fill : .clear)
        .background(row.isCurrent ? palette.accentFill.opacity(palette.isDark ? 0.2 : 0.08) : .clear)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.line).frame(height: Token.hairline)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(row.isCurrent ? [.isSelected] : [])
    }
}
