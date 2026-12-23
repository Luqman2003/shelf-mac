import SwiftUI
import UIKit

/// Design tokens for Shelf. The look is the design's Final page, "Try 7 ·
/// Figma-inspired, liquid glass nav + colour", drawn on a Figma-inspired
/// design system:
/// https://claude.ai/code/artifact/a670b94b-287b-41b7-bcd5-6f531fe8c004
///
/// A white canvas and black ink, pill buttons, a sidebar, and one
/// colour: a purple accent you can change. Manrope stands in for the
/// system's figmaSans and is set at its fine weights (340 for reading,
/// 480 for buttons, 540 for titles). Book text is Newsreader.
///
/// Change a colour here and it changes everywhere. Nothing in the app
/// should hardcode a hex value.
///
/// Colours are UIKit dynamic providers resolved at draw time against the
/// current `Theme` and the Mac's light or dark setting, so no view
/// branches on either. Secondary ink is the theme's ink at an opacity,
/// the way the design draws it (`rgba(0,0,0,0.56)`), so it reads the same
/// on the canvas, on a purple wash and on a sheet.
enum Token {
    // MARK: Canvas and ink

    /// Behind every screen: draw it with `.screenBackground()`.
    static let background = themed { $0.canvas }
    /// Sheets, menus and cards lifted off the canvas. White on white in
    /// the light themes, where a shadow or a hairline does the lifting.
    static let card = themed { $0.surface }
    /// The reader's page, when the reader is set to match the app.
    static let readerBackground = themed { $0.canvas }

    static let text = themed { $0.ink }
    /// Captions, counts, the second line of a row: ink at 56%.
    static let textMuted = inked { $0.muted }
    /// Quiet glyphs: ink at 62%.
    static let textSoft = inked { $0.soft }

    /// Hairlines between rows: ink at 8%.
    static let border = inked { $0.line }
    /// Outlines: fields, chips, a switch's track, the dashed "add"
    /// circle: ink at 16%.
    static let rule = inked { $0.rule }
    /// Inset fields and quiet round buttons: ink at 5%.
    static let fill = inked { $0.fill }
    /// Behind a row or a plain button under the pointer.
    static let hover = inked { $0.hover }
    /// A selected row or menu item: the accent at 8%.
    static let activeFill = Color(UIColor { traits in
        UIColor(rgb: Accent.fill).withAlphaComponent(Theme.palette(traits).select)
    })

    // MARK: Accent

    /// Text and glyphs in the accent: links, a selected tab, a chosen
    /// option's label. The accent itself where it reads well enough on
    /// the canvas; lifted on dark (purple becomes #B49BFF, as the
    /// design's dark boards draw it) and deepened on light for the
    /// paler accents.
    static let accent = Color(UIColor { traits in
        UIColor(rgb: Accent.text(on: Theme.palette(traits)))
    })
    /// The accent as chosen, for fills: a primary button, a switch that
    /// is on, a progress bar, a selection ring. The same in light and
    /// dark, as the design draws it.
    static let accentFill = Color(UIColor { _ in UIColor(rgb: Accent.fill) })
    /// The accent washed thin: behind a secondary button or a selected
    /// chip. 10% on light, a third on dark.
    static let accentWash = Color(UIColor { traits in
        UIColor(rgb: Accent.fill).withAlphaComponent(Theme.palette(traits).wash)
    })
    /// `accentWash` under the pointer.
    static let accentWashHover = Color(UIColor { traits in
        UIColor(rgb: Accent.fill).withAlphaComponent(Theme.palette(traits).washHover)
    })
    /// Text and glyphs on `accentFill`: white, unless the accent is pale
    /// enough that black reads better.
    static let onAccent = Color(UIColor { _ in
        UIColor(rgb: Token.legibleInk(on: Accent.fill))
    })
    /// Text and glyphs on `accentWash`: the accent on light, white on
    /// dark, as the design's dark boards draw a secondary button.
    static let onAccentWash = Color(UIColor { traits in
        let palette = Theme.palette(traits)
        return UIColor(rgb: palette.isDark ? palette.ink : Accent.text(on: palette))
    })
    /// Text drawn on `text` used as a fill.
    static let onInverse = themed { $0.canvas }

    // MARK: Signals

    /// Destructive actions: remove, leave, disband. The design's pink.
    static let danger = Color(hex: 0xFF2F8E)
    /// The red of "Leave group" and "Remove from group" in the group
    /// menus, which the design sets apart from the pink.
    static let remove = Color(hex: 0xE5484D)
    /// Behind a destructive pill: the pink at 10%.
    static let dangerWash = Color(UIColor { traits in
        UIColor(rgb: 0xFF2F8E).withAlphaComponent(Theme.isDark(traits) ? 0.2 : 0.1)
    })
    /// `dangerWash` under the pointer.
    static let dangerWashHover = Color(UIColor { traits in
        UIColor(rgb: 0xFF2F8E).withAlphaComponent(Theme.isDark(traits) ? 0.3 : 0.16)
    })
    /// A commented passage in the text, as Settings previews it: a
    /// tint behind it, or under its lower part.
    static let markHighlight = inked { $0.line }
    static let markHalf = inked { $0.isDark ? 0.34 : 0.2 }
    /// The dot beside a source that answered, and "already read".
    static let online = Color(hex: 0x00E08C)
    /// Words that say something worked. The design's green is for dots
    /// and glyphs; set as text on white it needs to be deeper.
    static let success = adaptive(light: 0x087A48, dark: 0x00E08C)
    static let successBackground = Color(hex: 0x00E08C).opacity(0.14)
    /// A suggestion about to expire, a connection that needs attention.
    static let warning = adaptive(light: 0x9A5B00, dark: 0xF5B83D)
    static let warningWash = Color(hex: 0xF5B83D).opacity(0.16)
    /// Unread counts: the design's pink dot.
    static let badge = Color(hex: 0xFF2F8E)
    static let onBadge = Color(hex: 0xFFFFFF)
    /// What dims a screen under a dialog or a panel.
    static let scrim = Color.black.opacity(0.28)

    // MARK: Identity

    /// You are a colour: one of these sixteen, picked once. Members and
    /// groups use the same set. Stored by index (0–15), on the Mac and
    /// on the club server.
    static let identity: [Color] = Identity.all.map { Color(hex: $0.hex) }

    // MARK: Shape
    //
    // The design system's radius scale. Buttons and chips are capsules;
    // round buttons are circles.

    enum Radius {
        /// Link decoration.
        static let xs: CGFloat = 2
        /// Fields and menu items.
        static let sm: CGFloat = 6
        /// Covers, menus, image frames.
        static let md: CGFloat = 8
        /// Large panels.
        static let lg: CGFloat = 24
        static let xl: CGFloat = 32
    }

    /// Cards and the theme previews in Settings.
    static let cardRadius: CGFloat = 10
    static let coverRadius: CGFloat = Radius.md
    static let fieldRadius: CGFloat = Radius.sm
    static let menuRadius: CGFloat = Radius.md
    /// The top corners of a sheet.
    static let sheetRadius: CGFloat = 20

    // MARK: Space
    //
    // An 8-point scale, with 20 at the screen's edges as the Final draws
    // every screen.

    enum Space {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
        static let xl: CGFloat = 32
        static let xxl: CGFloat = 48
    }

    /// Either side of a page.
    static let pageGutter: CGFloat = 32
    /// Inside sheets, cards and panels.
    static let gutter: CGFloat = 20
    /// The least room a control answers the pointer in.
    static let touchTarget: CGFloat = 44
    /// A full pill button.
    static let buttonHeight: CGFloat = 44
    /// The system's title bar, and the room kept for it in full screen.
    static let titleBar: CGFloat = 32
    static let hairline: CGFloat = 1
    /// Left clear under the last row of a page.
    static let pageBottom: CGFloat = 64

    /// The most a column of content takes, whatever the window's width.
    enum Width {
        /// Library, Discover, Groups, Profile.
        static let page: CGFloat = 1280
        /// A book, a series, a group: a 240 cover, 48, and a `column`.
        static let detail: CGFloat = 968
        /// Settings, servers, lists.
        static let column: CGFloat = 680
        /// A paragraph, and one page of a book.
        static let text: CGFloat = 640
        /// Joining, starting, first launch, and sheets.
        static let flow: CGFloat = 480
        /// The comments beside a book.
        static let panel: CGFloat = 380
        static let dialog: CGFloat = 360
    }

    // MARK: Type
    //
    // Manrope is one variable font; a weight is a point on its axis, so
    // the design's 340, 480 and 540 are set exactly rather than rounded
    // to the nearest named weight. Faces are made once per size and
    // weight and kept.

    static let sansFace = "Manrope-ExtraLight"
    static let serifFace = "Newsreader16pt-Regular"

    /// Manrope at an exact weight, 200–800.
    static func sans(_ size: CGFloat, _ weight: CGFloat) -> Font {
        Font(uiFont(size, weight: weight) as CTFont)
    }

    /// Manrope at a SwiftUI weight: regular is the design's 340,
    /// medium its 480, semibold its 540.
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        sans(size, axisWeight(weight))
    }

    /// Titles: Manrope 540.
    static func heading(_ size: CGFloat) -> Font {
        sans(size, 540)
    }

    /// Newsreader: a book's own words, quoted or on a placeholder cover.
    static func serif(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font(serifUIFont(size, weight: weight == .regular ? 400 : axisWeight(weight)) as CTFont)
    }

    /// Newsreader at an exact weight, 200–800.
    static func serifFont(_ size: CGFloat, weight: CGFloat = 400) -> Font {
        Font(serifUIFont(size, weight: weight) as CTFont)
    }

    /// Any face the app has, by PostScript name, at an exact weight when
    /// it is a variable font: the reader's fonts on their tiles.
    static func face(_ name: String, _ size: CGFloat, weight: CGFloat? = nil) -> Font {
        if let weight, let face = variable(name, size: size, axes: [wght: weight]) {
            return Font(face as CTFont)
        }
        return .custom(name, fixedSize: size)
    }

    /// UIKit faces, for the navigation bar and anything else SwiftUI
    /// does not style.
    static func uiFont(_ size: CGFloat, weight: CGFloat = 340) -> UIFont {
        variable(sansFace, size: size, axes: [wght: weight])
            ?? .systemFont(ofSize: size, weight: weight >= 520 ? .semibold : weight >= 450 ? .medium : .regular)
    }

    static func serifUIFont(_ size: CGFloat, weight: CGFloat = 400) -> UIFont {
        variable(serifFace, size: size, axes: [wght: weight, opsz: min(max(size, 6), 72)])
            ?? UIFont(name: "Georgia", size: size) ?? .systemFont(ofSize: size)
    }

    private static let wght = 0x7767_6874 // 'wght'
    private static let opsz = 0x6F70_737A // 'opsz'
    private static let faces = NSCache<NSString, UIFont>()

    private static func variable(_ name: String, size: CGFloat, axes: [Int: CGFloat]) -> UIFont? {
        let key = "\(name) \(size) \(axes.sorted { $0.key < $1.key }.map { "\($0.value)" }.joined(separator: " "))" as NSString
        if let face = faces.object(forKey: key) { return face }
        guard UIFont(name: name, size: size) != nil else { return nil }
        let descriptor = UIFontDescriptor(fontAttributes: [
            .name: name,
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): axes,
        ])
        let face = UIFont(descriptor: descriptor, size: size)
        faces.setObject(face, forKey: key)
        return face
    }

    private static func axisWeight(_ weight: Font.Weight) -> CGFloat {
        switch weight {
        case .ultraLight, .thin: 200
        case .light: 300
        case .medium: 480
        case .semibold: 540
        case .bold: 700
        case .heavy, .black: 800
        default: 340
        }
    }

    // MARK: Contrast

    /// Relative luminance of an sRGB hex colour, 0 (black) to 1 (white).
    static func luminance(_ hex: UInt32) -> Double {
        func channel(_ shift: UInt32) -> Double {
            let c = Double((hex >> shift) & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }

    /// WCAG contrast ratio between two colours, 1 to 21.
    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// White or black, whichever reads better on `fill`.
    static func legibleInk(on fill: UInt32) -> UInt32 {
        contrast(0xFFFFFF, fill) >= contrast(0x000000, fill) ? 0xFFFFFF : 0x000000
    }
}

/// The design's type roles, at the sizes the Final page sets them.
/// `Text("Settings").textStyle(.display)`.
enum TextStyle {
    /// A screen's large title: 32, 540, drawn tight.
    case display
    /// A heading over a part of a tab's screen, "Reading now": 20, 540.
    case section
    /// A bottom sheet's title, under its eyebrow: 19, 540.
    case sheetTitle
    /// A section or sheet title: 18, 540.
    case title
    /// A row's or a book's title: 16, 540.
    case headline
    /// Body copy: 16, 340.
    case body
    /// Menu items and secondary rows: 15, 340.
    case callout
    /// Descriptions and footers: 14, 340, loosely led.
    case subhead
    /// Meta: 13, 340.
    case footnote
    /// Small labels under a cover: 12, 540.
    case caption
    /// Pill buttons: 16, 480.
    case button
    /// Spaced capitals over a section: 11, 500, "ALL BOOKS · 12".
    case eyebrow

    var font: Font {
        switch self {
        case .display: Token.sans(32, 540)
        case .section: Token.sans(20, 540)
        case .sheetTitle: Token.sans(19, 540)
        case .title: Token.sans(18, 540)
        case .headline: Token.sans(16, 540)
        case .body: Token.sans(16, 340)
        case .callout: Token.sans(15, 340)
        case .subhead: Token.sans(14, 340)
        case .footnote: Token.sans(13, 340)
        case .caption: Token.sans(12, 540)
        case .button: Token.sans(16, 480)
        case .eyebrow: Token.sans(11, 500)
        }
    }

    /// Letter-spacing in points: tight on display sizes, a hair tight
    /// on body sizes, open on the small capitals.
    var tracking: CGFloat {
        switch self {
        case .display: -0.9
        case .section: -0.2
        case .sheetTitle, .title, .headline, .body, .button: -0.14
        case .eyebrow: 1.2
        default: 0
        }
    }

    /// Extra space between lines, over Manrope's own leading, to reach
    /// the design's line heights (1.45 on descriptions).
    var lineSpacing: CGFloat {
        switch self {
        case .subhead: 2
        case .callout: 1
        default: 0
        }
    }

    var uppercased: Bool { self == .eyebrow }
}

extension View {
    /// Sets a run of text in one of the design's type roles.
    func textStyle(_ style: TextStyle) -> some View {
        font(style.font)
            .tracking(style.tracking)
            .lineSpacing(style.lineSpacing)
            .textCase(style.uppercased ? .uppercase : nil)
    }
}

/// The sixteen identity colours, with names for VoiceOver.
enum Identity {
    struct Swatch: Identifiable {
        let index: Int
        let name: String
        let hex: UInt32
        var id: Int { index }
        var color: Color { Color(hex: hex) }
    }

    static let all: [Swatch] = [
        (0xB5523B, "Rust"), (0xC9793A, "Persimmon"), (0xC9A23A, "Ochre"), (0x8E9A3E, "Moss"),
        (0x5E8A5A, "Leaf"), (0x3F7F74, "Teal"), (0x3E7C93, "Sea"), (0x4A6A9C, "Indigo"),
        (0x5D5A9E, "Iris"), (0x7E5A93, "Wisteria"), (0x9A577A, "Plum"), (0xB0596A, "Rose"),
        (0x8A6A55, "Walnut"), (0x6E7B83, "Slate"), (0x4E5A52, "Pine"), (0x6B8FB0, "Sky"),
    ].enumerated().map { Swatch(index: $0.offset, name: $0.element.1, hex: $0.element.0) }

    /// The swatch for a stored index. Out-of-range values wrap rather
    /// than crash: a newer server may one day offer more.
    static func swatch(_ index: Int) -> Swatch {
        all[((index % all.count) + all.count) % all.count]
    }

    static func color(_ index: Int) -> Color { swatch(index).color }

    /// A stable colour for someone who has not picked one, from their
    /// name, so they keep it between launches.
    static func fallback(for name: String) -> Int {
        var hash: UInt32 = 2_166_136_261
        for byte in name.lowercased().utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        return Int(hash % UInt32(all.count))
    }
}

/// The app's look. Light is the design's white canvas and black ink;
/// Dark follows the design's dark boards; Dim is the softer dark of the
/// reader's Dim page; E-reader is white and black with nothing translucent, for e-ink and
/// for the highest contrast; Auto follows the Mac between Light and
/// Dark.
enum Theme: String, CaseIterable, Identifiable {
    case auto, light, dark, dim, eReader = "ereader"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: "Auto"
        case .light: "Light"
        case .dark: "Dark"
        case .dim: "Dim"
        case .eReader: "E-reader"
        }
    }

    var detail: String {
        switch self {
        case .auto: "Light or Dark, following your Mac"
        case .light: "White, with black ink"
        case .dark: "Dark, for reading at night"
        case .dim: "A softer dark, easy on the eyes"
        case .eReader: "Black and white, nothing translucent"
        }
    }

    /// What the system draws its own parts in: sheets' grabbers, the
    /// keyboard, alerts. Nil follows the Mac.
    var scheme: ColorScheme? {
        switch self {
        case .auto: nil
        case .dark, .dim: .dark
        case .light, .eReader: .light
        }
    }

    struct Palette {
        let canvas, surface, ink: UInt32
        var isDark = false
        /// How much ink each role carries, as an opacity.
        var muted = 0.56, soft = 0.62, line = 0.08, rule = 0.16, fill = 0.05, hover = 0.04
        /// How much accent: behind a secondary button, behind the same
        /// under the pointer, behind a selected row.
        var wash = 0.10, washHover = 0.16, select = 0.08

        /// For Increase Contrast: quiet ink and hairlines as strong as
        /// E-reader draws them, unless the theme's are stronger already.
        var highContrast: Palette {
            var palette = self
            palette.muted = max(muted, 0.72)
            palette.soft = max(soft, 0.8)
            palette.line = max(line, 0.22)
            palette.rule = max(rule, 0.5)
            return palette
        }
    }

    func palette(dark: Bool) -> Palette {
        switch self {
        case .auto: (dark ? Theme.dark : Theme.light).palette(dark: dark)
        case .light: Palette(canvas: 0xFFFFFF, surface: 0xFFFFFF, ink: 0x000000)
        // The design's dark boards: ink and accent washes at about three
        // times their light strength, so they still show on a dark ground.
        case .dark: Palette(canvas: 0x141517, surface: 0x1F2023, ink: 0xF1F1EE, isDark: true,
                            muted: 0.62, soft: 0.66, line: 0.16, rule: 0.28, fill: 0.08, hover: 0.07,
                            wash: 0.32, washHover: 0.42, select: 0.2)
        // The reader's Dim page (ReaderTheme.dim), with Dark's strengths.
        case .dim: Palette(canvas: 0x26272B, surface: 0x313236, ink: 0xE9E9E6, isDark: true,
                           muted: 0.62, soft: 0.66, line: 0.16, rule: 0.28, fill: 0.08, hover: 0.07,
                           wash: 0.32, washHover: 0.42, select: 0.2)
        case .eReader: Palette(canvas: 0xFFFFFF, surface: 0xFFFFFF, ink: 0x000000,
                               muted: 0.72, soft: 0.8, line: 0.22, rule: 0.5, fill: 0.06, hover: 0.06)
        }
    }

    /// The palette colours resolve against.
    static func palette(_ traits: UITraitCollection) -> Palette {
        let palette = current.palette(dark: isDark(traits))
        return traits.accessibilityContrast == .high ? palette.highContrast : palette
    }

    private static let defaultsKey = "theme"

    /// Read on every colour resolve, so it lives in memory and is only
    /// written to defaults when it changes.
    static var current: Theme = Theme.stored() {
        didSet { UserDefaults.standard.set(current.rawValue, forKey: defaultsKey) }
    }

    /// The saved theme. Before the redesign there were seven themes,
    /// each with a light and a dark version, and a separate
    /// Auto/Light/Dark switch; those settle on the nearest theme instead
    /// of resetting.
    private static func stored() -> Theme {
        let defaults = UserDefaults.standard
        let raw = defaults.string(forKey: defaultsKey) ?? ""
        if let theme = Theme(rawValue: raw) { return theme }
        let migrated: Theme = switch (raw, defaults.string(forKey: "appearance")) {
        // Paper is gone; it was a light theme, so it settles on Light.
        case ("paper", _): .light
        case ("mono", _): .eReader
        case (_, "light"): .light
        case (_, "dark"): .dark
        default: .auto
        }
        defaults.set(migrated.rawValue, forKey: defaultsKey)
        defaults.removeObject(forKey: "appearance")
        return migrated
    }

    /// Whether colours resolve against the dark palette.
    static func isDark(_ traits: UITraitCollection) -> Bool {
        switch current {
        case .auto: traits.userInterfaceStyle == .dark
        case .dark, .dim: true
        case .light, .eReader: false
        }
    }

    /// A blend of two hex colours, `t` of the way from `a` to `b`.
    static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
        func ch(_ v: UInt32, _ shift: UInt32) -> Double { Double((v >> shift) & 0xFF) }
        func m(_ shift: UInt32) -> UInt32 { UInt32((ch(a, shift) * (1 - t) + ch(b, shift) * t).rounded()) << shift }
        return m(16) | m(8) | m(0)
    }
}

/// The accent: purple by default, one of the design's four other
/// colours, or a colour of your own from "Add a colour".
enum Accent {
    struct Option: Identifiable {
        let id: String
        let name: String
        let hex: UInt32
    }

    static let presets: [Option] = [
        Option(id: "purple", name: "Purple", hex: 0x6F36FF),
        Option(id: "orange", name: "Orange", hex: 0xFF7A1A),
        Option(id: "green", name: "Green", hex: 0x12B76A),
        Option(id: "pink", name: "Pink", hex: 0xFF2F8E),
        Option(id: "blue", name: "Blue", hex: 0x2E7BFF),
    ]

    static let defaultID = "purple"
    private static let defaultsKey = "accent"

    /// A preset's id, or a colour of your own as six hex digits.
    static var current: String = stored() {
        didSet { UserDefaults.standard.set(current, forKey: defaultsKey) }
    }

    /// Anything that is neither a preset nor a colour (an accent from a
    /// build before the redesign) falls back to purple.
    private static func stored() -> String {
        let raw = UserDefaults.standard.string(forKey: defaultsKey) ?? defaultID
        return hex(for: raw) == nil ? defaultID : raw
    }

    /// The custom colour, when the current accent is one.
    static var custom: UInt32? {
        presets.contains { $0.id == current } ? nil : hex(for: current)
    }

    static func hex(for id: String) -> UInt32? {
        if let preset = presets.first(where: { $0.id == id }) { return preset.hex }
        guard id.count == 6 else { return nil }
        return UInt32(id, radix: 16)
    }

    /// The accent as chosen.
    static var fill: UInt32 { hex(for: current) ?? 0x6F36FF }

    /// The accent for text and glyphs on `palette`'s canvas: at least
    /// 4.5:1, which small type needs.
    static func text(on palette: Theme.Palette) -> UInt32 {
        let fill = fill
        if palette.isDark {
            // The design's dark boards lift purple to #B49BFF; other
            // colours are lifted the same way, about halfway to white.
            if fill == 0x6F36FF { return 0xB49BFF }
            return reach(4.5, from: Theme.mix(fill, 0xFFFFFF, 0.48), toward: 0xFFFFFF, on: palette.canvas)
        }
        return reach(4.5, from: fill, toward: palette.ink, on: palette.canvas)
    }

    /// The accent laid over words to mark them: a colour, and how much of
    /// it. Enough to see against the page, and never so much that the
    /// words under it drop below 4.5:1.
    ///
    /// The accent itself where it can do both, else the version of it
    /// that small type uses on the page: purple on a dark page darkens
    /// the words faster than it shows.
    static func mark(on page: UInt32, ink: UInt32, isDark: Bool) -> (colour: UInt32, strength: Double) {
        let lifted = text(on: Theme.Palette(canvas: page, surface: page, ink: ink, isDark: isDark))
        for colour in [fill, lifted] {
            for strength in stride(from: 0.22, through: 0.62, by: 0.04) {
                let under = Theme.mix(page, colour, strength)
                if Token.contrast(under, page) >= 1.4,
                   Token.contrast(Theme.mix(ink, colour, strength), under) >= 4.5 {
                    return (colour, strength)
                }
            }
        }
        // An accent close to the page's own colour: ink always shows.
        return (ink, 0.22)
    }

    /// The accent as a line on a page: 3:1, which a mark that is not
    /// words needs.
    static func line(on page: UInt32, ink: UInt32) -> UInt32 {
        reach(3, from: fill, toward: ink, on: page)
    }

    /// `colour`, moved toward `target` in small steps until it has
    /// `ratio` contrast on `canvas`.
    private static func reach(_ ratio: Double, from colour: UInt32, toward target: UInt32, on canvas: UInt32) -> UInt32 {
        var t = 0.0
        while t < 1 {
            let candidate = Theme.mix(colour, target, t)
            if Token.contrast(candidate, canvas) >= ratio { return candidate }
            t += 0.05
        }
        return target
    }

    static func id(for color: Color) -> String {
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ v: CGFloat) -> UInt32 { UInt32((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "%06X", byte(r) << 16 | byte(g) << 8 | byte(b))
    }
}

private extension Token {
    static func themed(_ pick: @escaping (Theme.Palette) -> UInt32) -> Color {
        Color(UIColor { traits in
            UIColor(rgb: pick(Theme.palette(traits)))
        })
    }

    /// The theme's ink at one of its opacities.
    static func inked(_ amount: @escaping (Theme.Palette) -> Double) -> Color {
        Color(UIColor { traits in
            let palette = Theme.palette(traits)
            return UIColor(rgb: palette.ink).withAlphaComponent(amount(palette))
        })
    }

    /// A colour with its own light and dark values, independent of the
    /// theme: the signal colours, which have to stay recognisable.
    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            UIColor(rgb: Theme.isDark(traits) ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension Color {
    /// `Color(hex: 0x6F36FF)` — keeps token definitions readable.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
