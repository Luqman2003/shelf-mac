import SwiftUI
import UIKit

// A screen as the design lays one out: a header row with a round back button
// and the screen's own buttons, the large title under it, then sections, all
// scrolling together under the title bar. The navigation bar stays
// hidden; the design draws its header in the page.

/// A scrolling screen with the design's header.
struct ShelfPage<Content: View, Actions: View>: View {
    let title: String
    /// A tab's own screen: the title sits in the header row and there is
    /// no back button.
    var root = false
    /// Space between the title and each section.
    var spacing: CGFloat = 32
    /// The most its column takes: `Token.Width`.
    var width: CGFloat = Token.Width.column
    @ViewBuilder var actions: Actions
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                if root {
                    ScreenHeader(title: title) { actions }
                } else {
                    // The same on every page, however far apart its
                    // sections are, so the title does not move between them.
                    VStack(alignment: .leading, spacing: Token.Space.lg) {
                        PageHeader { actions }
                        ScreenTitle(title)
                    }
                }
                content
            }
            .pageColumn(width)
        }
        .shelfScreen()
        .dropdownHost()
    }
}

extension ShelfPage where Actions == EmptyView {
    init(title: String, root: Bool = false, spacing: CGFloat = 32, width: CGFloat = Token.Width.column, @ViewBuilder content: () -> Content) {
        self.title = title
        self.root = root
        self.spacing = spacing
        self.width = width
        self.actions = EmptyView()
        self.content = content()
    }
}

/// The header of a page opened from another one: Back at the left, the
/// page's own buttons at the right.
struct PageHeader<Actions: View>: View {
    /// What Back does, when it is not leaving the page.
    var back: (() -> Void)?
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 12) {
            BackButton(action: back)
            Spacer(minLength: 8)
            actions
        }
        .frame(minHeight: Token.touchTarget)
    }
}

/// The round back button, and what ⌘[ does while it is on screen.
struct BackButton: View {
    @Environment(\.dismiss) private var dismiss
    var action: (() -> Void)?

    var body: some View {
        RoundButton(systemImage: "chevron.left", label: "Back", shortcut: "⌘[", action: goBack)
            .menuCommand(.back, perform: goBack)
    }

    private func goBack() {
        if let action { action() } else { dismiss() }
    }
}

extension View {
    /// The one column a page's content sits in: everything on it starts
    /// and ends at the same two edges, and it stays centered in a window
    /// wider than `width`.
    func pageColumn(_ width: CGFloat = Token.Width.page) -> some View {
        frame(maxWidth: width, alignment: .leading)
            .padding(.horizontal, Token.pageGutter)
            .padding(.top, Token.Space.md)
            .padding(.bottom, Token.pageBottom)
            .frame(maxWidth: .infinity)
    }
}

/// How large covers are drawn, as Settings › Appearance stores it: the
/// iPhone's number of columns, which a window's width would make no sense of.
enum CoverSize: Int, CaseIterable {
    case large = 2, medium = 3, small = 4

    static let key = "library.columns"

    var label: String {
        switch self {
        case .large: "Large"
        case .medium: "Medium"
        case .small: "Small"
        }
    }

    /// The narrowest a cover gets before the grid drops a column.
    fileprivate var minimum: CGFloat {
        switch self {
        case .large: 200
        case .medium: 150
        case .small: 120
        }
    }
}

/// Covers in as many columns as fit.
struct CoverGrid<Content: View>: View {
    var size: CoverSize = .medium
    @ViewBuilder var content: Content

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: size.minimum), spacing: 20, alignment: .top)],
            spacing: 28
        ) { content }
    }
}

extension View {
    /// What every screen of the app does around its content: the canvas
    /// behind it, a soft edge where it scrolls under the title bar, and no
    /// navigation bar (the screen draws its own header).
    func shelfScreen() -> some View {
        modifier(ShelfScreen())
    }
}

private struct ShelfScreen: ViewModifier {
    func body(content: Content) -> some View {
        content
            // The system's own edge is a gray strip with a line under it.
            .scrollEdgeEffectHidden(true, for: .top)
            .overlay(alignment: .top) { titleBarEdge }
            .screenBackground()
            .toolbar(.hidden, for: .navigationBar)
    }

    /// The canvas over what has scrolled under the title bar, fading out at
    /// its foot. E-reader draws no fades.
    private var titleBarEdge: some View {
        let foot = Theme.current == .eReader ? Token.background : Token.background.opacity(0)
        let fade = Gradient(stops: [.init(color: Token.background, location: 0.6), .init(color: foot, location: 1)])
        return GeometryReader { proxy in
            LinearGradient(gradient: fade, startPoint: .top, endPoint: .bottom)
                .frame(height: proxy.safeAreaInsets.top)
                .offset(y: -proxy.safeAreaInsets.top)
        }
        .frame(height: 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// With the navigation bar hidden, UIKit also turns off the swipe from
/// the left edge that goes back. Every screen in the app hides the bar
/// (the design draws its own header), so the gesture is turned back on
/// here, for any stack deeper than its root.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}

// MARK: - Rows

/// A section of a page: the small capitals over a column of rows, and an
/// optional line of explanation under them.
struct PageSection<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                SectionLabel(title)
                    .padding(.bottom, 10)
            }
            VStack(alignment: .leading, spacing: 0) { content }
            if let footer {
                Text(footer)
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
        }
    }
}

/// A row that goes somewhere: the accent circle with its glyph, a name,
/// and a chevron, ruled underneath.
struct LinkRow<Destination: View>: View {
    let title: String
    var icon: String?
    var detail: String?
    @ViewBuilder var destination: Destination

    var body: some View {
        NavigationLink {
            destination
        } label: {
            RowLabel(title: title, icon: icon, detail: detail, chevron: true)
        }
        .buttonStyle(.row)
    }
}

/// A row that does something rather than going somewhere.
struct ActionRow: View {
    let title: String
    var icon: String?
    var detail: String?
    /// A line under the title, where `detail` sits at the row's end.
    var subtitle: String?
    var chevron = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RowLabel(title: title, icon: icon, detail: detail, subtitle: subtitle, chevron: chevron)
        }
        .buttonStyle(.row)
    }
}

/// The inside of a link or action row.
struct RowLabel: View {
    let title: String
    var icon: String?
    var detail: String?
    var subtitle: String?
    var chevron = true

    var body: some View {
        HStack(spacing: 14) {
            if let icon { RowIcon(systemImage: icon) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .textStyle(.body)
                    .foregroundStyle(Token.text)
                if let subtitle {
                    Text(subtitle)
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let detail {
                Text(detail)
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .lineLimit(1)
            }
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Token.textMuted)
            }
        }
        .padding(.vertical, subtitle == nil ? 0 : 8)
        .frame(minHeight: subtitle == nil ? 56 : 64)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// A row with a switch, ruled underneath.
struct ToggleRow: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool

    var body: some View {
        ShelfToggle(title: title, detail: detail, isOn: $isOn)
            .padding(.vertical, detail == nil ? 0 : 8)
            .frame(minHeight: detail == nil ? 56 : 64)
            .overlay(alignment: .bottom) { Hairline() }
    }
}

/// One of a few choices, with a line saying what it means and the
/// round mark at its end, ruled underneath.
struct RadioRow: View {
    let title: String
    var detail: String?
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).textStyle(.body).foregroundStyle(Token.text)
                    if let detail {
                        Text(detail)
                            .textStyle(.subhead)
                            .foregroundStyle(Token.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                RadioMark(on: on)
            }
            .padding(.vertical, detail == nil ? 0 : 8)
            .frame(minHeight: detail == nil ? 56 : 64)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { Hairline() }
        }
        .buttonStyle(.row)
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }
}

/// A row whose value opens the design's dropdown: "Columns ...... 3 ⇅".
struct DropdownRow<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    /// What the closed row shows, when it differs from the option's
    /// label ("3" rather than "3 columns").
    var short: ((Value) -> String)?
    /// What each choice is, in the open card.
    var detail: ((Value) -> String)?

    var body: some View {
        HStack(spacing: 14) {
            Text(title)
                .textStyle(.body)
                .foregroundStyle(Token.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            DropdownButton(title: title, selection: $selection, options: options, short: short, detail: detail)
        }
        .frame(minHeight: 56)
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// "Design ........ @obadill": a label, a dotted leader, a value.
struct LeaderRow: View {
    let label: String
    let value: String
    /// Read out letter by letter, so 0 and O have to look different.
    var isCode = false

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 8) {
            Text(label).font(Token.sans(15, 400))
            Line()
                .stroke(Token.rule, style: StrokeStyle(lineWidth: 1.5, dash: [1.5, 3]))
                .frame(height: 1.5)
            Text(value)
                .font(isCode ? .system(size: 14, design: .monospaced) : Token.sans(15, 540))
                .lineLimit(isCode ? 1 : nil)
                .fixedSize(horizontal: isCode, vertical: false)
        }
        .foregroundStyle(Token.text)
        .frame(minHeight: 40)
        .accessibilityElement(children: .combine)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
    }
}

extension Text {
    /// A field's placeholder, muted and taken as written: an address in
    /// it stays plain text rather than turning into a link.
    static func prompt(_ text: String) -> Text {
        Text(verbatim: text).foregroundStyle(Token.textMuted)
    }
}

/// A labeled field: the small capitals over a hairline box.
struct LabeledField<Field: View>: View {
    let label: String
    @ViewBuilder var field: Field

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(label)
            field
                .font(Token.sans(16, 340))
                .foregroundStyle(Token.text)
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .fieldBackground()
        }
    }
}

extension View {
    /// Gives a field the keyboard when it appears: the first field of a
    /// form, so you can type at once and Return has somewhere to go.
    func focusedOnAppear() -> some View {
        modifier(FocusedOnAppear())
    }
}

private struct FocusedOnAppear: ViewModifier {
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            .onAppear { isFocused = true }
    }
}

// MARK: - Steps

/// One step of a flow: joining a group, starting one, first launch. A
/// narrow column with a round back button and "Join a group · 1 of 2" over
/// it, one question, and the one button under it, which Return presses.
struct FlowStep<Content: View, Foot: View>: View {
    let step: String
    var showsBack = true
    /// What back does, when it is not leaving the screen: a step drawn
    /// in place of the one before it.
    var back: (() -> Void)?
    let button: String
    var enabled = true
    var busy = false
    var spacing: CGFloat = 24
    let next: () -> Void
    @ViewBuilder var content: Content
    /// Just over the button: first launch's tip.
    @ViewBuilder var foot: Foot

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                ZStack {
                    HStack {
                        if showsBack { BackButton(action: back) }
                        Spacer()
                    }
                    SectionLabel(step)
                        .lineLimit(1)
                        .padding(.horizontal, 64)
                }
                .frame(minHeight: Token.touchTarget)

                content
                VStack(spacing: 8) {
                    foot
                    nextButton
                }
                .padding(.top, max(0, Token.Space.xl - spacing))
            }
            .pageColumn(Token.Width.flow)
        }
        .shelfScreen()
        // Return in a field goes to the field, not to the button's shortcut.
        .onSubmit {
            if enabled, !busy { next() }
        }
    }

    private var nextButton: some View {
        Button(action: next) {
            if busy {
                ProgressView().tint(Token.onAccent)
            } else {
                Text(button)
            }
        }
        .buttonStyle(.shelf(.primary))
        .disabled(!enabled || busy)
        .returnShortcut()
    }
}

extension FlowStep where Foot == EmptyView {
    init(
        step: String, showsBack: Bool = true, back: (() -> Void)? = nil,
        button: String, enabled: Bool = true, busy: Bool = false, spacing: CGFloat = 24,
        next: @escaping () -> Void, @ViewBuilder content: () -> Content
    ) {
        self.init(
            step: step, showsBack: showsBack, back: back, button: button, enabled: enabled,
            busy: busy, spacing: spacing, next: next, content: content, foot: { EmptyView() }
        )
    }
}

/// A step's question, and the line under it. Centred on first launch,
/// as drawn; against the left edge in the group flows.
struct StepTitle: View {
    let title: String
    var message: String?
    var centered = false
    /// Between the title and the line: 13 centred and 10 at the left
    /// edge, unless a step is drawn otherwise ("Make it yours" is 10).
    var spacing: CGFloat?

    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: spacing ?? (centered ? 13 : 10)) {
            Text(title)
                .font(Token.sans(30, 540))
                .tracking(-0.9)
                .foregroundStyle(Token.text)
                .multilineTextAlignment(centered ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let message {
                Text(message)
                    .textStyle(centered ? .callout : .subhead)
                    .foregroundStyle(Token.textMuted)
                    .multilineTextAlignment(centered ? .center : .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    }
}
