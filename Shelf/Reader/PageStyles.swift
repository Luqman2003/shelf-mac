import ReadiumNavigator
import ReadiumShared
import UIKit

/// The rules and scripts every chapter's page is given: how comments are
/// marked, how a chapter opens, how wide the text runs.
enum PageStyles {
    /// How a commented passage is drawn, for each of Settings › Reader's
    /// markers, plus the open one: the passage whose comments are up is
    /// filled in and ringed, as the design draws it beside the panel.
    ///
    /// Our own rather than Readium's defaults, because those apply one
    /// opacity to every tint, and a dark page needs a stronger one. Here
    /// the tint carries its own.
    static func templates() -> [Decoration.Style.Id: HTMLDecorationTemplate] {
        func css(_ color: UIColor?, alpha: CGFloat? = nil) -> String {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            (color ?? .systemPurple).getRed(&r, green: &g, blue: &b, alpha: &a)
            return "rgba(\(Int(r * 255)), \(Int(g * 255)), \(Int(b * 255)), \(alpha ?? a))"
        }
        func config(_ decoration: Decoration) -> Decoration.Style.HighlightConfig {
            decoration.style.config as? Decoration.Style.HighlightConfig ?? .init()
        }
        func open(_ tint: UIColor?) -> String {
            "background-color: \(css(tint)) !important; box-shadow: 0 0 0 2px \(css(tint));"
        }
        let stylesheet = """
        .shelf-mark { margin: 0 -1px; padding: 0 2px 0 0; border-radius: 3px; box-sizing: border-box; }
        .shelf-under { margin: 0 -1px; padding: 0 2px 0 0; box-sizing: border-box; border-bottom: 2px solid transparent; }
        """
        return [
            .highlight: HTMLDecorationTemplate(layout: .boxes, element: { decoration in
                let config = config(decoration)
                let style = config.isActive ? open(config.tint) : "background-color: \(css(config.tint)) !important;"
                return "<div class=\"shelf-mark\" style=\"\(style)\"/>"
            }, stylesheet: stylesheet),
            .underline: HTMLDecorationTemplate(layout: .boxes, element: { decoration in
                let config = config(decoration)
                let style = config.isActive
                    ? open(config.tint)
                    : "border-bottom-color: \(css(config.tint, alpha: 1)) !important;"
                return "<div class=\"\(config.isActive ? "shelf-mark" : "shelf-under")\" style=\"\(style)\"/>"
            }, stylesheet: stylesheet),
            .halfHighlight: HTMLDecorationTemplate(layout: .boxes, element: { decoration in
                let config = config(decoration)
                let style = config.isActive
                    ? open(config.tint)
                    : "background: linear-gradient(to bottom, transparent 58%, \(css(config.tint)) 58%) !important;"
                return "<div class=\"shelf-mark\" style=\"\(style)\"/>"
            }, stylesheet: stylesheet),
        ]
    }

    /// Puts the page's own rules into a chapter.
    ///
    /// They have to be there before Readium goes to a place in the chapter.
    /// Without `textWidth` the text is one word wide, and the place it finds
    /// is pages away from the real one.
    static func rules(for publication: Publication, insets: UIEdgeInsets) -> String {
        let css = selection + textWidth + chapterHeadings + lonePictures(insets)
            + (textRunsRightToLeft(publication) ? "" : rightToLeftPages)
        return """
        (function () {
          var style = document.createElement("style");
          style.textContent = `\(css)`;
          (document.head || document.documentElement).appendChild(style);
        })();
        """
    }

    /// How wide the text runs, and the room either side of it.
    ///
    /// ReadiumCSS works both out for a phone or a tablet, from margins that
    /// grow with the setting. Here the setting is the text's own width in
    /// points (`PageLayout.measure`), and the margins are what is left. On
    /// two pages each column is as wide as its text and half the gap on
    /// either side of it: `PageLayout.bookWidth` sees to the rest.
    static let textWidth = """

    :root:root[style*="readium-"] body { max-width: none !important; padding: 0 max(\(Int(PageLayout.edge))px, (100vw - var(--USER__pageMargins) * 1px) / 2) !important; }
    @media (max-width: \(Int(PageLayout.narrowWidth) - 1)px) { :root:root[style*="readium-"] body { padding: 0 \(Int(PageLayout.narrowEdge))px !important; } }
    :root:root[style*="--USER__colCount: 2"] body { padding: 0 \(Int(PageLayout.gap / 2))px !important; }
    """

    /// Words being selected, in the color a comment marks them with.
    ///
    /// ReadiumCSS has one pale blue for every page, and on E-ink's gray
    /// it cannot be seen. A rule for each page, so changing the theme
    /// with the book open changes this with it.
    static var selection: String {
        ReaderTheme.allCases.map { theme in
            let palette = theme.palette
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            palette.markTint.getRed(&r, green: &g, blue: &b, alpha: &a)
            let tint = "rgba(\(Int(r * 255)), \(Int(g * 255)), \(Int(b * 255)), \(a))"
            return """

            :root[style*="backgroundColor: \(palette.bgHex)" i] ::selection { background-color: \(tint) !important; }
            """
        }.joined()
    }

    /// A chapter's title as the Final sets it: in the text's own face,
    /// semibold, centred, 26 points over 19-point text (1.37 times it,
    /// so it follows the size) with a line and a half of space under.
    ///
    /// Strong on purpose. ReadiumCSS gives headings its own sizes, and
    /// books bring theirs; without `!important` a scraped novel's title
    /// comes out at twice the text in a bold the design never uses.
    ///
    /// The opening paragraph (marked by `chapterOpening`) starts with a
    /// first letter two lines deep and the rest of its first three words
    /// in small caps. The design draws the letter 75 points over 31-point
    /// lines, so it is sized in `lh` (the paragraph's line height) rather
    /// than the text's size: on tighter lines a letter sized from the
    /// text runs three lines deep. Its box is held under that one line
    /// (`height: 0.9lh`): WebKit otherwise sizes it to the font's full
    /// ascent and descent, a third line again, and a full `1lh` still
    /// reaches the third at some sizes, because WebKit rounds the text's
    /// lines down to whole points but not `lh`. The paragraph is never
    /// shorter than the letter (`min-height`), or when a chapter opens
    /// on a single line the next paragraph would wrap around it too.
    static let chapterHeadings = """

    :is(h1, h2) { font-family: inherit !important; font-size: 1.37em !important; font-weight: 600 !important; line-height: 1.2 !important; text-align: center !important; margin: 0.23em 0 1.42em !important; }
    .shelf-capped { min-height: 2lh !important; }
    .shelf-lead { position: absolute !important; font-size: 0 !important; }
    .shelf-dropcap { float: left !important; font-family: inherit !important; font-size: 2.42lh !important; font-weight: 600 !important; font-style: normal !important; line-height: 1.86lh !important; height: 0.9lh !important; margin: 0.03em 0.05em 0 0 !important; padding: 0 !important; }
    .shelf-smallcaps { font-variant: small-caps !important; letter-spacing: 0.016em !important; }
    """

    /// Marks a chapter's opening paragraph for `chapterHeadings`: the
    /// first real paragraph under the chapter's title gets its first
    /// letter and the rest of its first three words wrapped in spans.
    ///
    /// A script, because CSS can neither skip the lines a scraped novel
    /// often puts under its title ("Chapter 5: Part III", "Part 1") nor
    /// stop small caps after three words. Those lines are told from
    /// prose by how they end, not by length: many chapters open on a
    /// short sentence, and skipping it put the letter partway down the
    /// page. A one-line opening gets the letter like any other, and an
    /// opening quotation mark is enlarged with its letter: leaving those
    /// plain made the letter seem to come and go between chapters. Only
    /// a paragraph that starts with something else, such as a number or
    /// Japanese, is left as it is.
    ///
    /// Only a title near the top of the file counts, so a heading
    /// halfway down a chapter marks nothing.
    ///
    /// The indent is taken off in the element's own style: Readium's
    /// rule for indented paragraphs is `!important` and more specific
    /// than a class, so from the stylesheet the indent stayed, as a gap
    /// between the letter and its word.
    static let chapterOpening = #"""
    (function () {
      var root = document.documentElement;
      if (!document.body || root.dataset.shelfOpening) return;
      root.dataset.shelfOpening = "1";
      var heading = document.body.querySelector("h1, h2");
      if (!heading) return;
      var range = document.createRange();
      range.setStart(document.body, 0);
      range.setEndBefore(heading);
      if (range.toString().trim().length > 200) return;
      function isTitleLine(text) {
        if (text.length >= 60 || /^["'“‘«]/.test(text)) return false;
        if (!/\p{L}/u.test(text)) return true;
        if (/^(chapter|part|volume|vol\.?|book|act|episode|scene|section)\s+[\divxlc]+\b/i.test(text)) return true;
        if (/^(prologue|epilogue|interlude|foreword|afterword)\W*$/i.test(text)) return true;
        return !/[.!?…—。！？]["'”’»)\]]*$/.test(text);
      }
      var paragraphs = document.body.querySelectorAll("p"), seen = 0, p = null;
      for (var i = 0; i < paragraphs.length && seen < 6; i++) {
        var candidate = paragraphs[i], text = candidate.textContent.trim();
        if (!text || !(heading.compareDocumentPosition(candidate) & Node.DOCUMENT_POSITION_FOLLOWING)) continue;
        seen++;
        if (!isTitleLine(text)) { p = candidate; break; }
      }
      if (!p) return;
      var walker = document.createTreeWalker(p, NodeFilter.SHOW_TEXT), node;
      while ((node = walker.nextNode()) && !/\S/.test(node.data)) {}
      if (!node) return;
      var match = node.data.match(/^(\s*)(["'“‘«(\[]?[\p{Script=Latin}\p{Script=Greek}\p{Script=Cyrillic}])(\S*(?:\s+\S+){0,2})/u);
      if (!match) return;
      var cap = document.createElement("span");
      cap.className = "shelf-dropcap";
      cap.textContent = match[2];
      var small = document.createElement("span");
      small.className = "shelf-smallcaps";
      small.textContent = match[3];
      var rest = document.createTextNode(node.data.slice(match[0].length));
      var parent = node.parentNode;
      if (match[1]) {
        // Kept, but out of the line: comments find their place by the
        // page's text, and hard spaces here would open the same gap,
        // even at no size, since justified lines stretch every space.
        var lead = document.createElement("span");
        lead.className = "shelf-lead";
        lead.textContent = match[1];
        parent.insertBefore(lead, node);
      }
      parent.insertBefore(cap, node);
      if (match[3]) parent.insertBefore(small, node);
      parent.insertBefore(rest, node);
      parent.removeChild(node);
      p.classList.add("shelf-capped");
      p.style.setProperty("text-indent", "0", "important");
    })();
    """#

    /// A page that is only a picture, such as a cover, a title page or a
    /// light novel's colour plate, in the middle of the page rather than
    /// at its top.
    ///
    /// A grid, because WebKit ignores `align-content` on a plain block
    /// inside columns, and Readium's pages are columns. The boxes around
    /// the picture give up their heights and their space above and below:
    /// covers often come in one as tall as the screen, which would leave
    /// nothing to centre. Their widths stay, since books size pictures
    /// by them.
    ///
    /// In continuous scroll the web view runs the full height of the
    /// screen and the margins for the bars are the scroll view's, which
    /// `vh` does not know about: without taking them off, the picture
    /// sits low and the page scrolls with nothing more to show.
    ///
    /// Only where ReadiumCSS is at work. It leaves out a fixed-layout
    /// book, which has already placed its own pictures. The script
    /// cannot check this: Readium marks the root after it runs.
    static func lonePictures(_ insets: UIEdgeInsets) -> String {
        let root = #":root.shelf-picture[style*="readium-"]"#
        return """

        \(root) body { display: grid !important; grid-template-columns: minmax(0, 1fr) !important; align-content: center !important; height: auto !important; min-height: 100vh !important; text-align: center !important; }
        \(root)[style*="readium-scroll-on"] body { min-height: calc(100vh - \(Int(insets.top + insets.bottom))px) !important; }
        \(root) body :has(img, svg) { height: auto !important; min-height: 0 !important; margin-block: 0 !important; padding-block: 0 !important; }
        \(root) body > :is(img, svg) { justify-self: center !important; }
        \(root) body :is(img, svg) { max-height: 100vh !important; break-inside: avoid !important; }
        """
    }

    /// Marks a chapter file that holds one picture and no words, for
    /// `lonePictures`. A script, because CSS cannot ask whether an element
    /// has text.
    ///
    /// Words inside an SVG do not count: covers are often wrapped in one,
    /// with a `title` that is never drawn.
    static let lonePicture = #"""
    (function () {
      var root = document.documentElement, body = document.body;
      if (!body || body.querySelectorAll("img, svg").length !== 1) return;
      var walker = document.createTreeWalker(body, NodeFilter.SHOW_TEXT), node;
      while ((node = walker.nextNode())) {
        if (/\S/.test(node.data) && !node.parentElement.closest("svg, script, style")) return;
      }
      root.classList.add("shelf-picture");
    })();
    """#

    /// Takes the space from under the last thing in a chapter.
    ///
    /// With two pages side by side, space that does not fit on the last page
    /// makes an empty one after it. Readium counts that page, adds a blank
    /// one to make the count even, sees no change, takes it away again, and
    /// so on for good, putting the page back where it was each time: no page
    /// of the chapter could be turned.
    static let chapterEnding = #"""
    (function () {
      var last = document.body && document.body.lastElementChild;
      for (; last; last = last.lastElementChild) {
        last.style.setProperty("margin-bottom", "0", "important");
        last.style.setProperty("padding-bottom", "0", "important");
      }
    })();
    """#

    /// "Right to left" for a book written left to right: the pages turn
    /// the other way, and the text stays as it was written.
    ///
    /// Readium has one switch for both. A right-to-left progression puts
    /// `dir="rtl"` on the page's `html` and `body` and loads ReadiumCSS's
    /// right-to-left sheets, which right-align the headings and justify
    /// the text; English then reads with its full stops at the wrong end
    /// ("The Harbour .1"). The pages are columns of `html`, so it is
    /// `html`'s direction that turns them, and Readium asks the same
    /// question when it scrolls. The body can go back to left to right
    /// without either noticing. `:where` keeps these rules as weak as
    /// the ones they undo, so a book's own centred heading still wins.
    static let rightToLeftPages = """

    :where(:root[dir="rtl"]) body { direction: ltr !important; text-align: start; }
    :root[dir="rtl"][style*="--USER__textAlign: start"] { text-align: left !important; }
    :where(:root[dir="rtl"]) :is(h1, h2, h3, h4, h5, h6) { text-align: start; }
    """

    /// Whether the book's own text runs right to left, as its metadata
    /// says: Arabic, Hebrew, Persian and the like. Those keep everything
    /// Readium does for them.
    static func textRunsRightToLeft(_ publication: Publication) -> Bool {
        if publication.metadata.readingProgression == .rtl { return true }
        let scripts: Set<String> = ["ar", "arc", "ckb", "dv", "fa", "he", "iw", "ku", "ps", "sd", "ug", "ur", "yi"]
        return publication.metadata.languages.contains { tag in
            let language = tag.lowercased().prefix { $0 != "-" && $0 != "_" }
            return scripts.contains(String(language))
        }
    }
}

extension Decoration.Style.Id {
    /// A tint under the lower part of the line: the design's default.
    static let halfHighlight: Self = "halfHighlight"
}
