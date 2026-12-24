import ReadiumNavigator
import ReadiumShared
import SwiftUI

/// The page itself, and how it looks.
extension BookReader {
    @ViewBuilder
    var page: some View {
        if let error {
            failure(error)
        } else if tour {
            tourPage
        } else if let pages = comicPages {
            ComicReader(
                pages: pages,
                pager: pager,
                isVertical: comicFormat == .topToBottom,
                isRightToLeft: isRightToLeft,
                palette: chrome,
                gestures: gestures,
                onComment: groups.isEmpty ? nil : { comment(onPage: $0) }
            )
        } else if let publication, let offlineRules, !isComic {
            EPUBReader(
                publication: publication,
                offlineRules: offlineRules,
                initialLocation: savedLocator,
                preferences: preferences,
                layout: layout,
                canComment: !groups.isEmpty,
                controller: controller,
                gestures: gestures,
                onLocationChange: { located(at: $0) },
                onReport: { reported($0) },
                onImage: { openImage = $0 },
                onComment: { comment(on: $0) },
                onError: { error = $0 }
            )
            .cover(item: $openImage) { BookImageViewer(image: $0, publication: publication) }
        } else {
            VStack(spacing: 12) {
                ProgressView().tint(chrome.accent)
                if (store.work(id: work.id) ?? work).needsDownload {
                    Text("Downloading…").textStyle(.subhead).foregroundStyle(chrome.accent)
                }
            }
        }
    }

    /// The pages of a comic, once there are any: out of its file, or one at
    /// a time from the server it is read from.
    var comicPages: (any ComicPages)? {
        guard isComic else { return nil }
        return streamedPages(of: work) ?? publication.map(ArchivePages.init)
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: 14) {
            Text("Couldn’t open this book")
                .textStyle(.section)
                .foregroundStyle(chrome.ink)
            Text(message)
                .textStyle(.footnote)
                .foregroundStyle(chrome.muted)
                .multilineTextAlignment(.center)
            Button("Close") { dismiss() }
                .buttonStyle(.shelf)
        }
        .padding(24)
        .frame(width: 360)
        .pageCard(chrome, radius: Token.sheetRadius)
        .background { HeldKeys(keys: [HeldKey(input: "\r") { dismiss() }]) }
        .onEscape { dismiss() }
    }

    // MARK: Layout

    var format: ReadingFormat { isComic ? comicFormat : bookFormat }

    var scrolls: Bool { format == .continuous }

    /// Whether pages turn sideways, with one each side to click to.
    var turnsSideways: Bool { format == .leftToRight || format == .rightToLeft }

    /// Whether the next page is on the left.
    var isRightToLeft: Bool {
        if bookFormat == .rightToLeft, !isComic { return true }
        return isComic ? comicFormat == .rightToLeft : publication?.metadata.readingProgression == .rtl
    }

    var layout: PageLayout {
        PageLayout(area: area, margins: margins, wantsTwoPages: turnsSideways && (isComic ? isComicPaired : isBookPaired))
    }

    // MARK: Colors

    /// The page chosen: the app's theme's, when the reader matches it.
    var pageTheme: ReaderTheme {
        guard matchApp else { return chosenPage }
        return ReaderTheme.matching(Theme(rawValue: appTheme) ?? .auto, systemIsDark: colorScheme == .dark, dark: darkPage)
    }

    var palette: ReaderPalette { pageTheme.palette }

    /// What everything over the page is painted with: the page's own colors
    /// while a change to them is on its way.
    var chrome: ReaderPalette { appliedPalette ?? palette }

    /// Nil while the page follows the Mac, because asking for a scheme would
    /// hide which way the Mac has gone.
    var pageScheme: ColorScheme? {
        if matchApp, (Theme(rawValue: appTheme) ?? .auto) == .auto { return nil }
        return pageTheme.isDark ? .dark : .light
    }

    /// A page picked in Reading options. Matching the app, the app's theme
    /// changes with it, unless it already stands for that page (Auto on a
    /// dark Mac already reads on Dim or Black).
    func pick(_ theme: ReaderTheme) {
        if theme.isDark { darkPage = theme }
        guard matchApp else {
            chosenPage = theme
            return
        }
        let app = Theme(rawValue: appTheme) ?? .auto
        if ReaderTheme.matching(app, systemIsDark: colorScheme == .dark, dark: darkPage) != theme {
            Theme.current = theme.appTheme
            appTheme = theme.appTheme.rawValue
        }
    }

    func takeUpPalette() async {
        let chosen = palette
        if publication != nil, !isComic { await controller.settle(toBackground: chosen.bgHex) }
        guard !Task.isCancelled else { return }
        appliedPalette = chosen
        // The marks are mixed for the page they are on.
        applyHighlights()
    }

    // MARK: Readium's terms

    /// Everything Reading options controls, for a book of text.
    var preferences: EPUBPreferences {
        EPUBPreferences(
            backgroundColor: ReadiumNavigator.Color(hex: palette.bgHex),
            columnCount: layout.isTwoPages ? .two : .one,
            // A fixed-layout book's pages, whole.
            fit: .page,
            fontFamily: readerFont.family,
            fontSize: fontSize,
            lineHeight: lineHeight,
            pageMargins: layout.measure,
            // Both in rem, which follows the text size. Spaced: a gap of
            // just over half a line; indented: 2.3 em in, with a sliver
            // between paragraphs.
            paragraphIndent: paragraphs == .indented ? 2.3 : 0,
            paragraphSpacing: paragraphs == .spaced ? 0.55 * lineHeight : 0.35,
            // Readium ignores line height and more while the book's own
            // styles are in charge.
            publisherStyles: false,
            // Nil leaves it to the book, so one written right to left still
            // reads that way.
            readingProgression: bookFormat == .rightToLeft ? .rtl : nil,
            scroll: scrolls,
            // Only a fixed-layout book needs this for its two pages. Any
            // other loads the chapter again when it changes, and loses its
            // place.
            spread: layout.isTwoPages && publication?.metadata.layout == .fixed ? .always : .never,
            // Start rather than left, so that a book written right to left
            // keeps its own side.
            textAlign: paragraphs == .spaced ? .start : .justify,
            textColor: ReadiumNavigator.Color(hex: palette.inkHex),
            // Its scrollbars follow this and not the colors above.
            theme: palette.isDark ? .dark : .light
        )
    }
}
