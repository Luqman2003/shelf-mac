import ReadiumNavigator
import SwiftUI
import UIKit

/// The colors a reading theme is made of.
///
/// Readium ships three themes — light, dark and sepia — and paints the
/// page from its own constants. That is enough for a page and not for a
/// screen: the bars, the scrubber and the cards sit on the same
/// surface and have to agree with it, and "sepia" says nothing about
/// what color a muted label should be.
///
/// So the palette is ours and the page is told what to paint.
/// `EPUBPreferences` takes `backgroundColor` and `textColor` directly.
struct ReaderPalette: Equatable {
    let bg: SwiftUI.Color
    /// Cards lifted off the page, and the comments panel.
    let surface: SwiftUI.Color
    let ink: SwiftUI.Color
    /// Captions and counts: ink at 56% (62% on the dark pages).
    let muted: SwiftUI.Color
    /// Hairlines between rows, and the unfilled part of the progress line.
    let line: SwiftUI.Color
    /// Outlines: a font tile, a switch that is off.
    let rule: SwiftUI.Color
    /// Inset fields: the comment box, a quiet round button.
    let fill: SwiftUI.Color
    /// The accent for words and glyphs, lifted on the dark pages so it
    /// still reads.
    let accent: SwiftUI.Color
    /// The accent as chosen, for fills: the progress line, Send, the
    /// ring round the chosen theme.
    let accentFill: SwiftUI.Color
    /// Text drawn *on* `accentFill`.
    let onAccent: SwiftUI.Color

    /// Whether this palette is a dark one.
    ///
    /// Readium still has a `theme` of its own, and leaving it on light
    /// while painting a dark background leaves its own furniture — the
    /// text selection tint, the scrollbar — on the wrong side.
    let isDark: Bool

    /// The page and its ink as CSS hex, for handing to Readium.
    ///
    /// Kept alongside rather than derived: a SwiftUI `Color` does not
    /// give its components back without going through UIKit and a
    /// colour space, and the value we want is the one that was written
    /// down here in the first place.
    let bgHex: String
    let inkHex: String

    /// A commented passage, under the lower part of the line, or all of
    /// it when the passage is open. The accent at 22%, as drawn, or as
    /// much more as it takes to show on this page.
    let markTint: UIColor
    /// The same, for the underline marker: a thin line, so it is opaque
    /// and has to stand out more.
    let markLine: UIColor
}

/// A reading theme: the Final's four (Light, E-ink, Dim, Black). Paper
/// is gone; a page saved as Paper reads as Light.
///
/// "Match app theme" ties the page to the app's own theme (see
/// `BookReader.pageTheme`); with it off, the one chosen here stays.
enum ReaderTheme: String, CaseIterable, Identifiable {
    case light, eink, dim, black

    var id: String { rawValue }

    var label: String {
        switch self {
        case .light: "Light"
        case .eink: "E-ink"
        case .dim: "Dim"
        case .black: "Black"
        }
    }

    var isDark: Bool { self == .dim || self == .black }

    /// The app theme a page of this kind matches, for "Match app theme":
    /// picking Dim in the reader turns the app dark.
    var appTheme: Theme {
        switch self {
        case .light: .light
        case .eink: .eReader
        case .dim: .dim
        case .black: .dark
        }
    }

    /// Page, card and ink. Light takes the app's own; E-ink, Dim and Black are the Final's
    /// swatches. E-ink's card is the comments panel's, a shade lighter
    /// than its grey-green page.
    private var colours: (bg: UInt32, surface: UInt32, ink: UInt32) {
        switch self {
        case .light: (0xFFFFFF, 0xFFFFFF, 0x17181A)
        case .eink: (0xDCDEDA, 0xE6E8E4, 0x2A2C2B)
        case .dim: (0x26272B, 0x313236, 0xE9E9E6)
        case .black: (0x000000, 0x1C1C1E, 0xD8D8D8)
        }
    }

    var palette: ReaderPalette {
        let c = colours
        let ink = SwiftUI.Color(hex: c.ink)
        // The accent for words is the app's, worked out against the app
        // theme this page stands for, so it reads on it.
        let accentText = Accent.text(on: appTheme.palette(dark: isDark))
        // E-ink's grey page needs its captions and rules as strong as a
        // dark page's to read, as the design draws them.
        let strong = isDark || self == .eink
        let mark = Accent.mark(on: c.bg, ink: c.ink, isDark: isDark)
        return ReaderPalette(
            bg: SwiftUI.Color(hex: c.bg),
            surface: SwiftUI.Color(hex: c.surface),
            ink: ink,
            muted: ink.opacity(strong ? 0.62 : 0.56),
            line: ink.opacity(isDark ? 0.16 : self == .eink ? 0.14 : 0.10),
            rule: ink.opacity(strong ? 0.28 : 0.16),
            fill: ink.opacity(strong ? 0.07 : 0.05),
            accent: SwiftUI.Color(hex: accentText),
            accentFill: SwiftUI.Color(hex: Accent.fill),
            onAccent: SwiftUI.Color(hex: Token.legibleInk(on: Accent.fill)),
            isDark: isDark,
            bgHex: String(format: "#%06X", c.bg),
            inkHex: String(format: "#%06X", c.ink),
            markTint: UIColor(rgb: mark.colour).withAlphaComponent(mark.strength),
            markLine: UIColor(rgb: Accent.line(on: c.bg, ink: c.ink))
        )
    }

    /// The page the app's theme stands for, when the reader matches it.
    /// Light reads on Light, Dim on Dim, E-reader on E-ink, Dark on
    /// whichever dark page you last chose (Dim until you choose).
    static func matching(_ app: Theme, systemIsDark: Bool, dark: ReaderTheme) -> ReaderTheme {
        switch app {
        case .light: .light
        case .dim: .dim
        case .eReader: .eink
        case .dark: dark
        case .auto: systemIsDark ? dark : .light
        }
    }
}

/// How the pages go, chosen from the ⋯ panel. A book of
/// words and a comic each keep their own.
enum ReadingFormat: String, CaseIterable, Identifiable {
    case leftToRight, rightToLeft, topToBottom, continuous

    var id: String { rawValue }

    var label: String {
        switch self {
        case .leftToRight: "Left to right"
        case .rightToLeft: "Right to left"
        case .topToBottom: "Top to bottom"
        case .continuous: "Continuous scroll"
        }
    }

    var systemImage: String {
        switch self {
        case .leftToRight: "arrow.right"
        case .rightToLeft: "arrow.left"
        case .topToBottom: "arrow.down"
        case .continuous: "arrow.down.to.line"
        }
    }

    /// What a book offers, in the menu's order. A novel has no vertical
    /// pages; a manga reads right to left first.
    static func options(comic: Bool) -> [ReadingFormat] {
        comic ? [.rightToLeft, .leftToRight, .topToBottom, .continuous] : [.leftToRight, .rightToLeft, .continuous]
    }

    static func standard(comic: Bool) -> ReadingFormat {
        comic ? .rightToLeft : .leftToRight
    }

    /// The format saved before there was a menu, read once from the old
    /// switches: "reader.scroll" for books, and the comic's direction
    /// and continuous switches.
    static func saved(comic: Bool) -> ReadingFormat {
        let defaults = UserDefaults.standard
        if comic {
            if defaults.bool(forKey: "reader.comic.vertical") { return .continuous }
            if defaults.object(forKey: "reader.comic.rightToLeft") != nil,
               !defaults.bool(forKey: "reader.comic.rightToLeft") {
                return .leftToRight
            }
            return .rightToLeft
        }
        return defaults.bool(forKey: "reader.scroll") ? .continuous : .leftToRight
    }
}

/// The numbers behind the reader's text settings, and the two looks a
/// first reader picks between.
///
/// Every value is a `@AppStorage` key so the reader, its ⋯ panel and
/// Settings › Reader always agree: "reader.fontSize" (a share of
/// Readium's 16-point page), "reader.lineHeight", "reader.margins" and
/// "reader.paragraphs".
enum ReaderSettings {
    /// 13 to 32 points. The design's slider stops at 24; the top end is
    /// kept for people who need the larger sizes.
    static let fontSizeRange: ClosedRange<Double> = 13.0 / 16 ... 2.0
    /// Half a point.
    static let fontSizeStep = 0.5 / 16

    static let lineHeightRange: ClosedRange<Double> = 1.0 ... 1.8
    static let lineHeightStep = 0.05

    /// A first reader gets Comfortable.
    static let defaultFontSize = ReadingLook.comfortable.points / 16
    static let defaultLineHeight = ReadingLook.comfortable.lineHeight

    /// Readium's text sizes are a share of the page's own, 16 points.
    /// To the half point, as the design labels them.
    static func points(_ fontSize: Double) -> Double { (16 * fontSize * 2).rounded() / 2 }

    /// "19 pt", "14.5 pt".
    static func pointsLabel(_ fontSize: Double) -> String {
        let p = points(fontSize)
        return p == p.rounded() ? "\(Int(p)) pt" : String(format: "%.1f pt", p)
    }

    /// "1.6×", "1.15×".
    static func lineHeightLabel(_ lineHeight: Double) -> String {
        var s = String(format: "%.2f", lineHeight)
        if s.hasSuffix("0") { s.removeLast() }
        return s + "×"
    }

    /// One point larger or smaller, inside the range.
    static func step(_ fontSize: Double, by points: Int) -> Double {
        let next = (Self.points(fontSize) + Double(points)) / 16
        return min(max(next, fontSizeRange.lowerBound), fontSizeRange.upperBound)
    }

    /// The ⋯ panel's six sizes, in points: its A buttons go from one to
    /// the next, and its dots say which one you are at. Compact is the
    /// first and Comfortable the fourth. Settings › Reader's slider still
    /// reaches every half point between 13 and 32.
    static let sizeSteps: [Double] = [14.5, 16, 17.5, 19, 21, 24]

    /// How many of the six dots are lit: the steps at or under the size
    /// now. A size between two steps lights the lower one.
    static func litSteps(_ fontSize: Double) -> Int {
        sizeSteps.filter { $0 <= points(fontSize) }.count
    }

    /// The next of the six sizes up or down from the size now, or nil at
    /// either end. From a size between two steps, the nearer one that
    /// way.
    static func sizeStep(from fontSize: Double, larger: Bool) -> Double? {
        let now = points(fontSize)
        let next = larger ? sizeSteps.first { $0 > now } : sizeSteps.last { $0 < now }
        return next.map { $0 / 16 }
    }
}

/// How much of the page the text leaves either side of it.
enum PageMargins: String, CaseIterable, Identifiable {
    case narrow, normal, wide

    var id: String { rawValue }

    var label: String {
        switch self {
        case .narrow: "Narrow"
        case .normal: "Normal"
        case .wide: "Wide"
        }
    }

    /// The widest a line of text may be, on one page.
    var measure: CGFloat {
        switch self {
        case .narrow: 640
        case .normal: 600
        case .wide: 540
        }
    }

    /// The same, on each of two pages.
    var twoPageMeasure: CGFloat {
        switch self {
        case .narrow: 560
        case .normal: 520
        case .wide: 480
        }
    }

    /// How far the Settings preview pads its sample, as drawn.
    var previewInset: CGFloat {
        switch self {
        case .narrow: 8
        case .normal: 20
        case .wide: 34
        }
    }
}

/// How one paragraph is set off from the next: a gap and ragged right
/// (Comfortable), or an indent and justified (Compact). It comes with
/// the look; there is no control of its own.
enum ParagraphStyle: String {
    case spaced, indented
}

/// The two looks: Settings › Reader's preset buttons and the picker a
/// first-time reader sees.
enum ReadingLook: String, CaseIterable, Identifiable {
    case comfortable, compact

    var id: String { rawValue }

    var label: String {
        switch self {
        case .comfortable: "Comfortable"
        case .compact: "Compact"
        }
    }

    /// Under the label in the first-open picker.
    var short: String {
        switch self {
        case .comfortable: "Default · bigger text"
        case .compact: "More per page"
        }
    }

    var detail: String {
        switch self {
        case .comfortable: "Larger text, more space between lines"
        case .compact: "Smaller text, more on each page"
        }
    }

    var points: Double {
        switch self {
        case .comfortable: 19
        case .compact: 14.5
        }
    }

    var lineHeight: Double {
        switch self {
        case .comfortable: 1.6
        case .compact: 1.15
        }
    }

    var margins: PageMargins {
        switch self {
        case .comfortable: .narrow
        case .compact: .normal
        }
    }

    var paragraphs: ParagraphStyle {
        switch self {
        case .comfortable: .spaced
        case .compact: .indented
        }
    }

    /// The look these settings are, if they are one: size, spacing and
    /// margins all match. Anything else is "Custom".
    static func matching(fontSize: Double, lineHeight: Double, margins: PageMargins) -> ReadingLook? {
        allCases.first {
            ReaderSettings.points(fontSize) == $0.points
                && abs(lineHeight - $0.lineHeight) < 0.01
                && margins == $0.margins
        }
    }
}

/// How a passage someone commented on looks in the text.
enum CommentMarker: String, CaseIterable, Identifiable {
    case highlight, underline, halfHighlight

    var id: String { rawValue }

    var label: String {
        switch self {
        case .highlight: "Highlight"
        case .underline: "Underline"
        case .halfHighlight: "Half highlight"
        }
    }
}
