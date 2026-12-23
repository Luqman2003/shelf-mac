import SwiftUI

// What the page of a book and the page of a series share: how the window's
// width lays them out, and the parts both are made of.

/// What heads the page.
struct TitleHeading {
    let title: String
    /// Over the title: where it is from, or who you read it with.
    let eyebrow: String
    let author: String?
    /// "Manga", printed on the cover when there is no artwork.
    let kind: String
    let artworkURL: URL?
    /// "4.5 · Friday Readers".
    let rating: String?
    /// "Reading · 28% · 12 chapters".
    let status: String
}

/// A cover with what to do with it, and everything else about the title.
/// A wide window has room for the two side by side; a narrow one stacks
/// them as the iPhone does.
struct TitlePage<HeaderButtons: View, Actions: View, Details: View>: View {
    let heading: TitleHeading
    @ViewBuilder let headerButtons: HeaderButtons
    /// The buttons and the note after them, told whether they are in the
    /// narrow column under the cover, which each of them fills.
    @ViewBuilder let actions: (_ fillsColumn: Bool) -> Actions
    @ViewBuilder let details: Details

    /// The window width two columns need.
    private static var twoColumns: CGFloat { 1000 }

    var body: some View {
        GeometryReader { window in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    PageHeader { headerButtons }
                    if window.size.width >= Self.twoColumns { columns } else { stacked }
                }
                .pageColumn(Token.Width.detail)
            }
        }
        .shelfScreen()
        .dropdownHost()
    }

    private var columns: some View {
        HStack(alignment: .top, spacing: Token.Space.xxl) {
            VStack(spacing: 12) {
                cover
                    .frame(width: 240, height: 360)
                    .padding(.bottom, 12)
                actions(true)
            }
            .frame(width: 240)
            LazyVStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    words(titleSize: 32)
                    HStack(spacing: 8) { progress }
                        .padding(.top, 10)
                }
                details
            }
            .frame(maxWidth: Token.Width.column)
        }
    }

    private var stacked: some View {
        LazyVStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .top, spacing: 24) {
                cover.frame(width: 160, height: 240)
                VStack(alignment: .leading, spacing: 6) {
                    words(titleSize: 26)
                    Spacer(minLength: 0)
                    progress
                }
                .frame(minHeight: 240, alignment: .topLeading)
            }
            HStack(spacing: 12) { actions(false) }
            details
        }
    }

    private var cover: some View {
        CoverTile(
            title: heading.title,
            kindLabel: heading.kind,
            author: heading.author,
            artworkURL: heading.artworkURL,
            seed: coverSeed(heading.title)
        )
    }

    @ViewBuilder
    private func words(titleSize: CGFloat) -> some View {
        SectionLabel(heading.eyebrow)
            .lineLimit(2)
        Text(heading.title)
            .font(Token.sans(titleSize, 540))
            .tracking(-0.9)
            .foregroundStyle(Token.text)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
        if let author = heading.author {
            Text(author)
                .textStyle(.body)
                .foregroundStyle(Token.textMuted)
        }
    }

    @ViewBuilder
    private var progress: some View {
        if let rating = heading.rating {
            Text("\(Text("★").foregroundStyle(Token.accent)) \(rating)")
                .textStyle(.subhead)
                .foregroundStyle(Token.text)
        }
        Text(heading.status)
            .textStyle(.subhead)
            .foregroundStyle(Token.textMuted)
    }
}

/// The note after a title's buttons: that it is in your library, that it
/// needs a connection, or why adding it failed.
struct TitleNote: View {
    let text: String
    var isProblem = false
    /// Under the buttons it is centered on them; beside them it is not.
    let isCentered: Bool

    var body: some View {
        Text(text)
            .textStyle(.subhead)
            .foregroundStyle(isProblem ? Token.danger : Token.textMuted)
            .multilineTextAlignment(isCentered ? .center : .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// What the catalog says a title is about: three lines, and the rest on
/// request.
struct Blurb: View {
    let text: String

    @State private var isOpen = false

    /// Three lines of the column hold about this many letters.
    private var isCut: Bool { text.count > 240 || text.count(where: \.isNewline) > 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Catalogs write blurbs in Markdown more often than not:
            // bold and italics are drawn, not shown as asterisks.
            Text(AttributedString.blurb(text))
                .textStyle(.body)
                .foregroundStyle(Token.text)
                .lineLimit(isOpen ? nil : 3)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if isCut {
                TextLink(isOpen ? "Less" : "More") {
                    withAnimation(.snappy) { isOpen.toggle() }
                }
            }
        }
    }
}

// MARK: - Chapters

/// "Chapters · 12", and which end of them comes first.
struct ChapterListHeader: View {
    let count: Int
    @Binding var oldestFirst: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            SectionLabel("Chapters · \(count.formatted())")
            Spacer()
            Button {
                oldestFirst.toggle()
            } label: {
                Text(oldestFirst ? "↑↓ Oldest first" : "↑↓ Newest first")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.text)
                    .padding(.vertical, 4)
            }
            .buttonStyle(HoverFillButtonStyle(overhang: 8))
            .accessibilityLabel(oldestFirst ? "Oldest first. Show newest first" : "Newest first. Show oldest first")
        }
    }
}

/// One chapter: its number, its name and how far you are in it.
struct ChapterLine: View {
    let number: String
    /// Wide enough for the list's longest number, so every title starts
    /// in one column.
    var numberWidth: CGFloat = 20
    let title: String
    /// How deep it sits in the book's contents.
    var depth = 0
    var state: String?
    var isRead = false
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 16) {
                Text(number)
                    .textStyle(.caption)
                    .foregroundStyle(Token.textMuted)
                    .monospacedDigit()
                    .lineLimit(1)
                    .frame(width: numberWidth, alignment: .leading)
                Text(title)
                    .textStyle(.body)
                    .foregroundStyle(isRead ? Token.textMuted : Token.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let state {
                    Text(state)
                        .textStyle(.caption)
                        .foregroundStyle(Token.textMuted)
                        .monospacedDigit()
                }
            }
            .padding(.leading, CGFloat(min(depth, 2)) * 16)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { Hairline() }
        }
        .buttonStyle(.row)
    }
}
