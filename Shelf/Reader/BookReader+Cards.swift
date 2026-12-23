import SwiftUI

/// The cards that open over the page: Chapters, Reading options, and the one
/// at the end of a chapter.
extension BookReader {
    func toggle(_ card: Card) {
        withAnimation(fade) { self.card = self.card == card ? nil : card }
    }

    func closeCard() {
        withAnimation(fade) { card = nil }
    }

    /// Chapters over the progress card, Reading options over ···, their
    /// right edges in line.
    @ViewBuilder
    var cards: some View {
        if let card {
            let footWidth = min(560, area.width - 40 - 52)
            let footRight = (area.width - footWidth - 52) / 2
            Group {
                switch card {
                case .chapters:
                    ChaptersCard(palette: chrome, rows: chapterRows, close: closeCard) { row in
                        closeCard()
                        openChapterRow(row)
                    }
                    .padding(.trailing, footRight + 52)
                case .options:
                    options
                        .padding(.trailing, footRight)
                }
            }
            .padding(.top, 20)
            .padding(.bottom, 20 + (card == .chapters ? 64 : 54) + 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .transition(.opacity)
        }
    }

    private var options: some View {
        ViewThatFits(in: .vertical) {
            optionsPanel
            ScrollView { optionsPanel }.scrollBounceBehavior(.basedOnSize)
        }
        .frame(width: ReadingOptionsPanel.width)
        .pageCard(chrome)
    }

    private var optionsPanel: some View {
        ReadingOptionsPanel(
            isComic: isComic,
            format: isComic ? $comicFormat : $bookFormat,
            fontSize: $fontSize,
            font: $readerFont,
            margins: $margins,
            theme: pageTheme,
            pickTheme: pick,
            matchApp: Binding(
                get: { matchApp },
                set: { on in
                    // Turning it off keeps the page that is showing.
                    if !on { chosenPage = pageTheme }
                    matchApp = on
                }
            ),
            showComments: $showComments,
            openComments: groups.isEmpty ? nil : {
                closeCard()
                openPageComments()
            },
            isPaired: isComic ? $isComicPaired : $isBookPaired,
            canPair: turnsSideways && area.width >= PageLayout.twoPageWidth,
            social: social,
            palette: chrome
        )
    }

    @ViewBuilder
    var endCard: some View {
        if let end {
            ChapterEndCard(end: end, palette: chrome) { openNeighbor(end.way) }
                .swipesLikePage(gestures)
                .transition(.opacity)
        }
    }
}
