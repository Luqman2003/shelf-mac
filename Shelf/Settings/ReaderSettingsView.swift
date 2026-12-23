import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings › Reader: how books are set, as the Final's Reader page
/// draws it.
///
/// A preview at the top, in the chosen face, size, spacing and margins,
/// with the two looks (Comfortable, Compact) as buttons in its corner and
/// "Custom" once the settings are neither. Under it three tabs: Text
/// (size and face), Layout (margins and line spacing) and Comments (how
/// a commented passage is marked, and whether they show at all). Reading
/// solo, the Comments tab is gone. Last, whether the reader keeps a theme
/// of its own.
///
/// The same keys the reader reads, so its own ⋯ panel and this page
/// always agree.
struct ReaderSettingsView: View {
    @AppStorage("social") private var social = true
    @AppStorage("reader.font") private var font = ReaderFont.newsreader
    @AppStorage("reader.fontSize") private var fontSize = ReaderSettings.defaultFontSize
    @AppStorage("reader.lineHeight") private var lineHeight = ReaderSettings.defaultLineHeight
    @AppStorage("reader.margins") private var margins = ReadingLook.comfortable.margins
    @AppStorage("reader.paragraphs") private var paragraphs = ReadingLook.comfortable.paragraphs
    @AppStorage("reader.lookPicked") private var lookPicked = false
    @AppStorage("reader.showComments") private var showComments = true
    @AppStorage("reader.commentMarker") private var marker = CommentMarker.halfHighlight
    @AppStorage("reader.matchApp") private var matchApp = true
    @AppStorage("reader.page") private var chosenPage = ReaderTheme.light
    @AppStorage("reader.darkPage") private var darkPage = ReaderTheme.dim
    @AppStorage("theme") private var appTheme = Theme.auto.rawValue
    @Environment(\.colorScheme) private var colorScheme
    @Environment(PlaceSync.self) private var places

    @State private var tab = Tab.text
    @State private var added: [CustomFonts.Added] = CustomFonts.all()
    @State private var addingFont = false
    @State private var fontProblem: String?
    @State private var removing: CustomFonts.Added?

    private enum Tab: String, CaseIterable, Identifiable {
        case text, layout, comments
        var id: String { rawValue }
        var label: String {
            switch self {
            case .text: "Text"
            case .layout: "Layout"
            case .comments: "Comments"
            }
        }
    }

    private var tabs: [Tab] { social ? Tab.allCases : [.text, .layout] }
    /// Comments, left open, goes back to Text once groups are off.
    private var shownTab: Tab { tabs.contains(tab) ? tab : .text }
    private var look: ReadingLook? {
        ReadingLook.matching(fontSize: fontSize, lineHeight: lineHeight, margins: margins)
    }

    var body: some View {
        ShelfPage(title: "Reader") {
            PageSection(title: "Appearance") {
                VStack(alignment: .leading, spacing: 14) {
                    preview
                    tabBar
                    switch shownTab {
                    case .text:
                        VStack(alignment: .leading, spacing: 12) {
                            size
                            fonts
                        }
                    case .layout:
                        VStack(alignment: .leading, spacing: 12) {
                            marginChoices
                            spacing
                        }
                    case .comments:
                        VStack(alignment: .leading, spacing: 12) {
                            markers
                                .disabled(!showComments)
                                .opacity(showComments ? 1 : 0.4)
                            ToggleRow(title: "Show comments", detail: "From your groups, right in the text", isOn: $showComments)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                SectionLabel("Reader theme")
                ShelfToggle(
                    title: "Separate from app theme",
                    detail: matchApp
                        ? "The reader follows the app’s current theme"
                        : "Themes you pick while reading stay in the reader",
                    isOn: separate
                )
                .frame(minHeight: 60)
                // Separate, the reader's own theme is picked right here.
                // Always there, and folded shut under the toggle rather
                // than taken away: a removed view slid up over the toggle
                // as it went. Folding, its height closes from the bottom
                // and the rows under it follow.
                readerThemes
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(height: matchApp ? 0 : nil, alignment: .top)
                    .clipped()
                    .opacity(matchApp ? 0 : 1)
                    .allowsHitTesting(!matchApp)
                    .accessibilityHidden(matchApp)
            }
            .padding(.top, 18)
            .overlay(alignment: .top) { Hairline() }
            .animation(.smooth(duration: 0.3), value: matchApp)

            PageSection(title: "Reading place") {
                ToggleRow(title: "Keep your place on your server", detail: placeDetail, isOn: Binding(
                    get: { places.isOn },
                    set: { on in Task { await places.setOn(on) } }
                ))
            }
        }
        .fileImporter(isPresented: $addingFont, allowedContentTypes: Self.fontTypes) { result in
            switch result {
            case let .success(url):
                do {
                    let new = try CustomFonts.add(from: url)
                    added = CustomFonts.all()
                    font = .custom(new.family)
                } catch {
                    fontProblem = error.localizedDescription
                }
            case let .failure(error):
                fontProblem = error.localizedDescription
            }
        }
        .messageDialog("Couldn’t add that font", message: $fontProblem)
        .shelfDialog(item: $removing) { gone in
            DialogText(
                title: "Remove \(gone.family)?",
                message: "Books using this font will switch to Newsreader. Your original file stays where it is."
            )
            DialogButtons(confirm: "Remove font", destructive: true) { remove(gone) }
        }
    }

    private func remove(_ gone: CustomFonts.Added) {
        if case let .custom(family) = font, family == gone.family { font = .newsreader }
        CustomFonts.remove(gone)
        added = CustomFonts.all()
    }

    private static let fontTypes: [UTType] = [.font] + ["ttf", "otf"].compactMap { UTType(filenameExtension: $0) }

    /// "Separate from app theme" is "Match app theme" turned round.
    /// Turning it on keeps the page the reader is showing now.
    private var separate: Binding<Bool> {
        Binding(
            get: { !matchApp },
            set: { on in
                if on {
                    let app = Theme(rawValue: appTheme) ?? .auto
                    chosenPage = ReaderTheme.matching(app, systemIsDark: colorScheme == .dark, dark: darkPage)
                }
                matchApp = !on
            }
        )
    }

    private var placeDetail: String {
        if places.isOn {
            return "Books from a Shelf server you sign in to open where you left off on your other devices. Whoever runs the server could see what you read, how far and when."
        }
        if places.isDeleting { return "Your places will be deleted when Shelf can reach your server." }
        return "Your places are deleted from your server. Turn this off on your other devices too, or they’ll go on sending theirs."
    }

    // MARK: Reader theme

    /// Every page the reader can wear, each a little page with three
    /// lines of text, as the reader's own panel draws them. The one in
    /// use is ringed in the accent.
    private var readerThemes: some View {
        HStack(spacing: 10) {
            ForEach(ReaderTheme.allCases) { option in
                let on = option == chosenPage
                let swatch = option.palette
                Button {
                    if option.isDark { darkPage = option }
                    chosenPage = option
                } label: {
                    VStack(spacing: 6) {
                        GeometryReader { geometry in
                            VStack(alignment: .leading, spacing: 4) {
                                Capsule().fill(swatch.ink).frame(width: geometry.size.width * 0.55, height: 2.5)
                                Capsule().fill(swatch.ink.opacity(0.4)).frame(width: geometry.size.width * 0.9, height: 2.5)
                                Capsule().fill(swatch.ink.opacity(0.4)).frame(width: geometry.size.width * 0.75, height: 2.5)
                            }
                            .frame(maxHeight: .infinity)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(height: 44)
                        .background(swatch.bg, in: RoundedRectangle(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8).strokeBorder(Color.black.opacity(0.16), lineWidth: 1)
                        }
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(Token.accentFill, lineWidth: 2)
                                    .padding(-4)
                            }
                        }
                        Text(option.label)
                            .font(Token.sans(12, on ? 540 : 400))
                            .foregroundStyle(on ? Token.accent : Token.text)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.Radius.md)))
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Reader theme")
    }

    // MARK: Preview

    /// The look's name and its two buttons, over a passage set the way a
    /// book will be, its second sentence marked as a commented one.
    private var preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(look.map { $0 == .comfortable ? "\($0.label) · Default" : $0.label } ?? "Custom")
                    .textStyle(.eyebrow)
                    .foregroundStyle(Token.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentTransition(.opacity)
                presetButtons
            }
            .padding(.horizontal, 8 - margins.previewInset)
            .padding(.top, -4)

            MarkedParagraph(
                plain: "So she was considering in her own mind whether the pleasure of making a daisy-chain would be worth the trouble, ",
                marked: "when suddenly a White Rabbit with pink eyes ran close by her.",
                font: font,
                size: CGFloat(ReaderSettings.points(fontSize)),
                lineHeight: lineHeight,
                indented: paragraphs == .indented,
                marker: social && showComments ? marker : nil
            )
            .accessibilityLabel("Sample text")
        }
        .padding(.top, 12)
        .padding(.horizontal, margins.previewInset)
        .padding(.bottom, 16)
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Token.border, lineWidth: 1)
        }
        .animation(.snappy(duration: 0.2), value: margins)
        .animation(.snappy(duration: 0.2), value: fontSize)
        .animation(.snappy(duration: 0.2), value: lineHeight)
    }

    private var presetButtons: some View {
        HStack(spacing: 2) {
            ForEach(ReadingLook.allCases) { option in
                let on = look == option
                Button {
                    fontSize = option.points / 16
                    lineHeight = option.lineHeight
                    margins = option.margins
                    paragraphs = option.paragraphs
                    lookPicked = true
                } label: {
                    ReadingLookGlyph(look: option)
                        .frame(width: 24, height: 24)
                        .foregroundStyle(on ? Token.accent : Token.textMuted)
                        .frame(width: 44, height: 34)
                        .segment(on, radius: 8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.icon)
                .help(option.label)
                .accessibilityLabel(option.label)
                .accessibilityHint(option.detail)
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
        .segmentTrack(radius: 10, padding: 2)
    }

    // MARK: Tabs

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(tabs) { option in
                let on = shownTab == option
                Button {
                    withAnimation(.snappy(duration: 0.18)) { tab = option }
                } label: {
                    Text(option.label)
                        .font(Token.sans(14, on ? 540 : 400))
                        .foregroundStyle(on ? Token.text : Token.textMuted)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .segment(on, radius: 9)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.icon)
                .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
            }
        }
        .segmentTrack(radius: 12, padding: 3)
    }

    // MARK: Text

    private var size: some View {
        HStack(spacing: 14) {
            Text("A").font(Token.sans(14, 340))
            ShelfSlider(
                value: $fontSize,
                range: ReaderSettings.fontSizeRange,
                step: ReaderSettings.fontSizeStep,
                spoken: { ReaderSettings.pointsLabel($0).replacingOccurrences(of: "pt", with: "points") }
            )
            .accessibilityLabel("Text size")
            Text("A").font(Token.sans(23, 340))
            Text(ReaderSettings.pointsLabel(fontSize))
                .font(Token.sans(14, 340))
                .monospacedDigit()
                .frame(minWidth: 48, alignment: .trailing)
        }
        .foregroundStyle(Token.text)
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
    }

    private var fonts: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
            ForEach(ReaderFont.builtIn + added.map { ReaderFont.custom($0.family) }) { option in
                fontTile(option)
            }
            Button { addingFont = true } label: {
                VStack(spacing: 4) {
                    Image(systemName: "plus").font(.system(size: 17, weight: .regular))
                    Text("Add font").font(Token.sans(10, 400))
                }
                .foregroundStyle(Token.textMuted)
                .frame(maxWidth: .infinity)
                .frame(height: 64)
                .choiceOutline(false, dashed: true)
                .contentShape(Rectangle())
            }
            .buttonStyle(.icon)
        }
    }

    private func fontTile(_ option: ReaderFont) -> some View {
        let on = font == option
        let custom = added.first { ReaderFont.custom($0.family) == option }
        return Button {
            font = option
        } label: {
            VStack(spacing: 3) {
                // On one baseline across the row, whatever each face's
                // own line height: the faces differ a lot there.
                Text("Aa")
                    .font(option.font(21, weight: 500))
                    .alignmentGuide(.bottom) { $0[.firstTextBaseline] }
                    .frame(height: 24, alignment: .bottom)
                Text(option.label)
                    .font(Token.sans(10, on ? 540 : 400))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 4)
            }
            .foregroundStyle(on ? Token.accent : Token.text)
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .choiceOutline(on)
            .contentShape(Rectangle())
        }
        .buttonStyle(.icon)
        .accessibilityLabel(option.label)
        .accessibilityAddTraits(on ? [.isSelected] : [])
        .fontMenu(custom.map { gone in { removing = gone } })
    }

    // MARK: Layout

    private var marginChoices: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Margins").font(Token.sans(15, 440)).foregroundStyle(Token.text)
            HStack(spacing: 6) {
                ForEach(PageMargins.allCases) { option in
                    let on = margins == option
                    Button {
                        margins = option
                    } label: {
                        VStack(spacing: 5) {
                            MarginGlyph(margins: option)
                            Text(option.label).font(Token.sans(12, 500))
                        }
                        .foregroundStyle(on ? Token.accent : Token.textMuted)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .segment(on, radius: 9)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.icon)
                    .accessibilityLabel("\(option.label) margins")
                    .accessibilityAddTraits(on ? [.isSelected] : [])
                }
            }
            .segmentTrack(radius: 12, padding: 3)
        }
    }

    private var spacing: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text("Line spacing").font(Token.sans(15, 440)).foregroundStyle(Token.text)
                Spacer()
                Text(ReaderSettings.lineHeightLabel(lineHeight))
                    .font(Token.sans(14, 340))
                    .monospacedDigit()
                    .foregroundStyle(Token.textMuted)
            }
            HStack(spacing: 14) {
                LineSpacingGlyph(loose: false)
                ShelfSlider(
                    value: $lineHeight,
                    range: ReaderSettings.lineHeightRange,
                    step: ReaderSettings.lineHeightStep,
                    spoken: { ReaderSettings.lineHeightLabel($0).replacingOccurrences(of: "×", with: " times") }
                )
                .accessibilityLabel("Line spacing")
                LineSpacingGlyph(loose: true)
            }
            .foregroundStyle(Token.text)
            .frame(minHeight: 44)
        }
    }

    // MARK: Comments

    private var markers: some View {
        HStack(spacing: 8) {
            ForEach(CommentMarker.allCases) { option in
                let on = marker == option
                Button {
                    marker = option
                } label: {
                    VStack(spacing: 6) {
                        MarkedSample(marker: option)
                        Text(option.label)
                            .font(Token.sans(10, on ? 540 : 400))
                            .foregroundStyle(on ? Token.accent : Token.text)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 62)
                    .choiceOutline(on)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.icon)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Comment marker")
    }
}

private extension View {
    /// A font you added can be removed: an × on hover, and a right-click.
    @ViewBuilder
    func fontMenu(_ remove: (() -> Void)?) -> some View {
        if let remove {
            let actions = [DropdownAction(label: "Remove font", systemImage: "trash", destructive: true, run: remove)]
            revealOnHover {
                CloseButton(help: "Remove font", action: remove)
            }
            .rightClickMenu(actions)
            .accessibilityMenu(actions)
        } else {
            self
        }
    }

    /// The tinted track a row of segments sits in.
    func segmentTrack(radius: CGFloat, padding: CGFloat) -> some View {
        self.padding(padding)
            .background(Token.fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// A segment: the card colour, lifted, when it is the chosen one.
    func segment(_ on: Bool, radius: CGFloat) -> some View {
        background {
            if on {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Token.card)
                    .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
            }
        }
    }
}

/// Three lines, close together or far apart: either end of the line
/// spacing slider.
private struct LineSpacingGlyph: View {
    let loose: Bool

    var body: some View {
        Canvas { context, size in
            let unit = size.width / 24
            var lines = Path()
            for y in loose ? [5.0, 12, 19] : [9.0, 12, 15] {
                lines.move(to: CGPoint(x: 4 * unit, y: y * unit))
                lines.addLine(to: CGPoint(x: 20 * unit, y: y * unit))
            }
            context.stroke(lines, with: .foreground, style: StrokeStyle(lineWidth: 1.8 * unit, lineCap: .round))
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}

/// "a passage", marked one of the three ways.
private struct MarkedSample: View {
    let marker: CommentMarker

    var body: some View {
        let text = Text("a passage").font(Token.serifFont(17)).foregroundStyle(Token.text)
        switch marker {
        case .highlight:
            text.padding(.horizontal, 1).background(Token.markHighlight)
        case .underline:
            text.underline(color: Token.text)
        case .halfHighlight:
            text.background(alignment: .bottom) {
                GeometryReader { proxy in
                    Token.markHalf
                        .frame(height: proxy.size.height * 0.4)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
    }
}

/// A paragraph in a reader face whose second part is marked as a
/// commented passage. SwiftUI's text cannot tint the lower part of a
/// line that wraps, so this is TextKit, drawing the half highlight
/// itself.
private struct MarkedParagraph: UIViewRepresentable {
    let plain: String
    let marked: String
    let font: ReaderFont
    let size: CGFloat
    var lineHeight: Double = 1.6
    /// Indented and justified, or flush and ragged right.
    var indented = false
    let marker: CommentMarker?

    func makeUIView(context: Context) -> UITextView {
        let storage = NSTextStorage()
        let layout = MarkLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)

        let view = UITextView(frame: .zero, textContainer: container)
        view.isEditable = false
        view.isSelectable = false
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if let layout = view.layoutManager as? MarkLayoutManager {
            layout.marker = marker
            layout.marked = NSRange(location: (plain as NSString).length, length: (marked as NSString).length)
            let tint = marker == .highlight ? Token.markHighlight : Token.markHalf
            layout.tint = UIColor(tint).resolvedColor(with: view.traitCollection)
        }
        view.attributedText = text(for: view.traitCollection)
        view.setNeedsDisplay()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 350
        let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: ceil(fitted.height))
    }

    private func text(for traits: UITraitCollection) -> NSAttributedString {
        let face = uiFont
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = lineHeight * face.pointSize / face.lineHeight
        paragraph.alignment = indented ? .justified : .natural
        paragraph.firstLineHeadIndent = indented ? 2.3 * face.pointSize : 0
        paragraph.hyphenationFactor = 1
        let ink = UIColor(Token.text).resolvedColor(with: traits)
        let base: [NSAttributedString.Key: Any] = [.font: face, .foregroundColor: ink, .paragraphStyle: paragraph]

        let result = NSMutableAttributedString(string: plain, attributes: base)
        var mark = base
        // The two tints are drawn by the layout manager, hugging the
        // words; an underline is the text system's own.
        if marker == .underline {
            mark[.underlineStyle] = NSUnderlineStyle.single.rawValue
            mark[.underlineColor] = ink
        }
        result.append(NSAttributedString(string: marked, attributes: mark))
        return result
    }

    private var uiFont: UIFont {
        switch font.resolved {
        case .newsreader: Token.serifUIFont(size)
        case .literata: UIFont(name: "Literata-Regular", size: size) ?? Token.serifUIFont(size)
        case .atkinson: UIFont(name: "AtkinsonHyperlegible-Regular", size: size) ?? Token.serifUIFont(size)
        case .courier: UIFont(name: "CourierPrime-Regular", size: size) ?? Token.serifUIFont(size)
        case .georgia: UIFont(name: "Georgia", size: size) ?? Token.serifUIFont(size)
        case let .custom(family):
            CustomFonts.all().first { $0.family == family }.flatMap { UIFont(name: $0.postScriptName, size: size) }
                ?? Token.serifUIFont(size)
        }
    }
}

/// Draws the tint behind a marked passage the way the design does: over
/// each line's words only (not out to the margin where a line breaks),
/// the full height of the type for a highlight, or its lower 40% for a
/// half highlight.
private final class MarkLayoutManager: NSLayoutManager {
    var marker: CommentMarker?
    var marked = NSRange(location: 0, length: 0)
    var tint = UIColor.clear

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard marker == .highlight || marker == .halfHighlight, marked.length > 0,
              let storage = textStorage, NSMaxRange(marked) <= storage.length,
              let font = storage.attribute(.font, at: marked.location, effectiveRange: nil) as? UIFont
        else { return }
        let text = storage.string as NSString
        let glyphs = glyphRange(forCharacterRange: marked, actualCharacterRange: nil)
        let ascent = font.ascender, descent = abs(font.descender)
        tint.setFill()
        enumerateLineFragments(forGlyphRange: glyphs) { rect, _, container, lineGlyphs, _ in
            var chars = self.characterRange(forGlyphRange: NSIntersectionRange(lineGlyphs, glyphs), actualGlyphRange: nil)
            while chars.length > 0,
                  let last = UnicodeScalar(text.character(at: NSMaxRange(chars) - 1)),
                  CharacterSet.whitespacesAndNewlines.contains(last) {
                chars.length -= 1
            }
            guard chars.length > 0 else { return }
            let piece = self.glyphRange(forCharacterRange: chars, actualCharacterRange: nil)
            let bounds = self.boundingRect(forGlyphRange: piece, in: container)
            let baseline = rect.minY + self.location(forGlyphAt: piece.location).y
            let top = self.marker == .halfHighlight ? baseline - ascent + 0.6 * (ascent + descent) : baseline - ascent
            UIBezierPath(rect: CGRect(
                x: bounds.minX + origin.x,
                y: top + origin.y,
                width: bounds.width,
                height: baseline + descent - top
            )).fill()
        }
    }
}
