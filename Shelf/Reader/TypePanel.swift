import SwiftUI

/// Reading options: everything about how the page looks, in the card over
/// ···.
///
/// How the pages go; then the page's color, face, size and margins (a comic
/// has only its color); then two pages side by side. Under a rule, matching
/// the app and, with groups, the comments.
///
/// Every value is kept and applies to every book. Each change reaches the
/// page as it is made, so this is a preview rather than a form.
struct ReadingOptionsPanel: View {
    let isComic: Bool
    @Binding var format: ReadingFormat
    @Binding var fontSize: Double
    @Binding var font: ReaderFont
    @Binding var margins: PageMargins
    /// The page on screen now, whichever way it was arrived at.
    let theme: ReaderTheme
    let pickTheme: (ReaderTheme) -> Void
    @Binding var matchApp: Bool
    @Binding var showComments: Bool
    /// Opens the comments on the page showing. Nil when no group is
    /// reading this book.
    let openComments: (() -> Void)?
    @Binding var isPaired: Bool
    /// Whether two pages would fit side by side, in this format and at this
    /// width.
    let canPair: Bool
    /// Comments are a group thing: reading solo, the switch is gone.
    let social: Bool
    let palette: ReaderPalette

    static let width: CGFloat = 248

    private let added = CustomFonts.all()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            formatList
            rule
            themes
            if !isComic {
                fonts
                size
                marginChoices
            }
            switchRow("Two pages side by side", isOn: $isPaired)
                .disabled(!canPair)
                .opacity(canPair ? 1 : 0.4)
            rule
            switchRow("Match app theme", isOn: $matchApp)
            if social {
                switchRow("Show comments", isOn: $showComments)
                if let openComments {
                    Button(action: openComments) {
                        HStack {
                            Text("Comments on this page")
                                .font(Token.sans(14, 400))
                                .foregroundStyle(palette.ink)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.muted)
                        }
                        .padding(.horizontal, 4)
                        .frame(minHeight: 34)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: 9, style: .continuous)))
                }
            }
        }
        .padding(12)
        .frame(width: Self.width)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Reading options")
    }

    private var rule: some View {
        Rectangle().fill(palette.line).frame(height: 1).padding(.vertical, 2)
    }

    /// The gray track the design sets its choices in.
    private func track(_ content: some View, radius: CGFloat = 12) -> some View {
        content
            .padding(3)
            .background(palette.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// The chosen segment of a track: a raised white chip.
    @ViewBuilder
    private func chip(_ on: Bool) -> some View {
        if on {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(palette.surface)
                .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
        }
    }

    // MARK: Format

    /// One row a format, the chosen one tinted in the accent.
    private var formatList: some View {
        VStack(spacing: 0) {
            ForEach(ReadingFormat.options(comic: isComic)) { option in
                let on = option == format
                Button {
                    format = option
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: option.systemImage)
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(option.label)
                                .font(Token.sans(14, on ? 540 : 400))
                            if option == ReadingFormat.standard(comic: isComic) {
                                Text("Default")
                                    .font(Token.sans(11, 400))
                                    .foregroundStyle(palette.muted)
                            }
                        }
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .foregroundStyle(on ? palette.accent : palette.ink)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 34)
                    .background(on ? palette.accentFill.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: 9, style: .continuous)))
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
        .padding(.horizontal, -4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Reading format")
    }

    // MARK: Theme

    /// The pages, each a little page with three lines of text.
    private var themes: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: ReaderTheme.allCases.count), spacing: 6) {
            ForEach(ReaderTheme.allCases) { option in
                let on = option == theme
                let swatch = option.palette
                Button {
                    pickTheme(option)
                } label: {
                    VStack(spacing: 3) {
                        GeometryReader { geometry in
                            VStack(alignment: .leading, spacing: 3) {
                                Capsule().fill(swatch.ink).frame(width: geometry.size.width * 0.55, height: 2)
                                Capsule().fill(swatch.ink.opacity(0.4)).frame(width: geometry.size.width * 0.9, height: 2)
                                Capsule().fill(swatch.ink.opacity(0.4)).frame(width: geometry.size.width * 0.75, height: 2)
                            }
                            .frame(maxHeight: .infinity)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(height: 30)
                        .background(swatch.bg, in: RoundedRectangle(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8).strokeBorder(Color.black.opacity(0.16), lineWidth: 1)
                        }
                        // Ringed in the accent, two points out.
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(palette.accentFill, lineWidth: 2)
                                    .padding(-4)
                            }
                        }
                        Text(option.label)
                            .font(Token.sans(10, on ? 540 : 400))
                            .foregroundStyle(on ? palette.accent : palette.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: 9, style: .continuous)))
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
        .padding(.top, 4)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Theme")
    }

    // MARK: Text

    /// "Aa" in each face. Fonts added in Settings › Reader come after
    /// the app's own, and past five the row scrolls.
    private var fonts: some View {
        let options = ReaderFont.builtIn + added.map { ReaderFont.custom($0.family) }
        let segments = ForEach(options) { option in
            let on = font == option
            Button {
                font = option
            } label: {
                Text("Aa")
                    .font(option.font(18, weight: 500))
                    .foregroundStyle(on ? palette.accent : palette.ink.opacity(0.7))
                    .frame(maxWidth: options.count > 5 ? nil : .infinity)
                    .frame(width: options.count > 5 ? 40 : nil, height: 40)
                    .background { chip(on) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: 9, style: .continuous)))
            .accessibilityLabel(option.label)
            .accessibilityAddTraits(on ? [.isSelected] : [])
        }
        return Group {
            if options.count > 5 {
                track(ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 4) { segments } })
            } else {
                track(HStack(spacing: 4) { segments })
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Font")
    }

    /// A small A, six dots, a large A: one of six sizes at a time.
    private var size: some View {
        let lit = ReaderSettings.litSteps(fontSize)
        let count = ReaderSettings.sizeSteps.count
        return track(
            HStack(spacing: 8) {
                sizeButton(larger: false)
                HStack(spacing: 7) {
                    ForEach(0 ..< count, id: \.self) { index in
                        Circle()
                            .fill(index < lit ? palette.accentFill : palette.ink.opacity(0.18))
                            .frame(width: 6, height: 6)
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement()
                .accessibilityLabel("Text size \(lit) of \(count), \(ReaderSettings.pointsLabel(fontSize).replacingOccurrences(of: "pt", with: "points"))")
                sizeButton(larger: true)
            }
        )
    }

    private func sizeButton(larger: Bool) -> some View {
        let next = ReaderSettings.sizeStep(from: fontSize, larger: larger)
        return Button {
            guard let next else { return }
            fontSize = next
        } label: {
            Text("A")
                .font(Token.serifFont(larger ? 21 : 13, weight: 500))
                .foregroundStyle(palette.ink)
                .frame(width: 52, height: 36)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: 9, style: .continuous)))
        .disabled(next == nil)
        .opacity(next == nil ? 0.4 : 1)
        .accessibilityLabel(larger ? "Larger text" : "Smaller text")
    }

    /// Narrow, Normal and Wide, each a page with its lines set in from
    /// the edge by that much.
    private var marginChoices: some View {
        track(
            HStack(spacing: 3) {
                ForEach(PageMargins.allCases) { option in
                    let on = margins == option
                    Button {
                        margins = option
                    } label: {
                        MarginGlyph(margins: option)
                            .foregroundStyle(on ? palette.accent : palette.ink.opacity(0.6))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background { chip(on) }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: 9, style: .continuous)))
                    .accessibilityLabel("\(option.label) margins")
                    .accessibilityAddTraits(on ? [.isSelected] : [])
                }
            }
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Page margins")
    }

    // MARK: Switches

    private func switchRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 10) {
                Text(title)
                    .font(Token.sans(14, 400))
                    .foregroundStyle(palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ReaderSwitch(isOn: isOn.wrappedValue, palette: palette)
            }
            .padding(.horizontal, 4)
            .frame(minHeight: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: 9, style: .continuous)))
        .accessibilityLabel(title)
        .accessibilityValue(isOn.wrappedValue ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// The design's switch, 44 by 26, in the page's palette.
struct ReaderSwitch: View {
    let isOn: Bool
    let palette: ReaderPalette

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule().fill(isOn ? palette.accentFill : palette.rule)
            Circle()
                .fill(Color.white)
                .frame(width: 20, height: 20)
                .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
                .padding(3)
        }
        .frame(width: 44, height: 26)
        .animation(.snappy(duration: 0.18), value: isOn)
        .accessibilityHidden(true)
    }
}

/// A page 28 by 16 with three lines of text, set in from its sides by
/// the margin it stands for: Settings › Reader's and Reading options'
/// margin buttons.
struct MarginGlyph: View {
    let margins: PageMargins

    private var inset: CGFloat {
        switch margins {
        case .narrow: 2
        case .normal: 5
        case .wide: 8
        }
    }

    var body: some View {
        VStack(spacing: 2) {
            ForEach(0 ..< 3, id: \.self) { _ in
                Rectangle().frame(height: 1.5)
            }
        }
        .padding(.horizontal, inset + 1.5)
        .frame(width: 28, height: 16)
        .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(lineWidth: 1.5) }
        .accessibilityHidden(true)
    }
}
