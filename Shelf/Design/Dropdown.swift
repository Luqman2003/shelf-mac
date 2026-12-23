import SwiftUI

// The design's dropdown: a white card that opens under the value you
// clicked, with rows of 36 points and the chosen one washed in the accent.
// A "…" button and a right-click open the same card, with things to do in
// it. The system's menu is glass and set in the system font; this one is
// drawn as the Final page draws it.
//
// A page hosts the menus opened inside it (`dropdownHost()`, which
// `ShelfPage` applies): the button publishes where it is, and the host
// draws the card over everything on the page, under the button, and
// closes it on Esc or a click anywhere else.

/// The value at the end of a row, which opens the dropdown: "Grid ⇅".
struct DropdownButton<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    var short: ((Value) -> String)?
    /// Muted words at the end of each choice's row, saying what it is:
    /// "Covers stacked like cards". The card is drawn wider for them.
    var detail: ((Value) -> String)?

    @Environment(DropdownCenter.self) private var center: DropdownCenter?
    @State private var id = UUID()

    var body: some View {
        Button {
            guard let center else { return }
            if center.request?.id == id {
                center.close()
                return
            }
            var details: [Int: String] = [:]
            if let detail {
                for (index, option) in options.enumerated() { details[index] = detail(option.value) }
            }
            center.open(DropdownCenter.Request(
                id: id,
                labels: options.map(\.label),
                selected: options.firstIndex { $0.value == selection },
                details: details,
                stackedDetails: detail != nil,
                width: detail == nil ? 228 : 260,
                rowHeight: detail == nil ? DropdownCenter.rowHeight : DropdownCenter.tallRowHeight
            ) { index in
                selection = options[index].value
            })
        } label: {
            HStack(spacing: 5) {
                Text(current)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .medium))
            }
            .font(Token.sans(14, 340))
            .foregroundStyle(Token.textMuted)
            .padding(.horizontal, 8)
            .frame(minHeight: DropdownCenter.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.icon)
        .padding(.trailing, -8)
        .anchorPreference(key: DropdownAnchors.self, value: .bounds) { [id: $0] }
        .accessibilityLabel(title)
        .accessibilityValue(current)
        .accessibilityHint("Opens a list of choices")
    }

    private var current: String {
        if let short { return short(selection) }
        return options.first { $0.value == selection }?.label ?? ""
    }
}

/// One thing a "…" card can do.
struct DropdownAction {
    let label: String
    /// An SF Symbol at the row's end, where the design draws one.
    var systemImage: String?
    var destructive = false
    let run: () -> Void
}

/// A button that opens the same card with things to do rather than a
/// value to pick: the "…" at the end of a row.
struct DropdownMenuButton<Label: View>: View {
    let title: String
    let actions: [DropdownAction]
    /// Small spaced capitals over the rows, naming what they act on:
    /// "HANAMI PRESS" over an extension's Uninstall.
    var header: String?
    /// The whole row opens the menu, not a button at its end.
    var isRow = false
    var style = DropdownMenuStyle.standard
    let label: Label

    @Environment(DropdownCenter.self) private var center: DropdownCenter?
    @State private var id = UUID()

    init(title: String, actions: [DropdownAction], header: String? = nil, isRow: Bool = false, style: DropdownMenuStyle = .standard, @ViewBuilder label: () -> Label) {
        self.title = title
        self.actions = actions
        self.header = header
        self.isRow = isRow
        self.style = style
        self.label = label()
    }

    var body: some View {
        if isRow {
            button.buttonStyle(.row)
        } else {
            button.buttonStyle(.drawn(in: Circle())).help(title)
        }
    }

    private var button: some View {
        Button {
            guard let center else { return }
            if center.request?.id == id {
                center.close()
            } else {
                center.open(.menu(id: id, header: header, style: style, actions: actions))
            }
        } label: {
            label.contentShape(Rectangle())
        }
        .anchorPreference(key: DropdownAnchors.self, value: .bounds) { [id: $0] }
        .accessibilityLabel(title)
    }
}

extension DropdownMenuButton where Label == MoreGlyph {
    init(title: String, actions: [DropdownAction], header: String? = nil, style: DropdownMenuStyle = .standard) {
        self.init(title: title, actions: actions, header: header, style: style) { MoreGlyph() }
    }
}

/// The two looks of a card of things to do.
enum DropdownMenuStyle {
    /// A rule above the first row that removes something.
    case standard
    /// A cover's: narrower, with no rule.
    case cover

    fileprivate var width: CGFloat { self == .cover ? 210 : 228 }
}

/// The "…" itself, for a row's end or under a cover.
struct MoreGlyph: View {
    /// A book's page has its own colors, whatever the app's theme.
    var ink = Token.text
    var hover = Token.border

    @Environment(\.isControlHovered) private var isHovered

    var body: some View {
        Image(systemName: "ellipsis")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(ink)
            .frame(width: 28, height: 28)
            .background(isHovered ? hover : .clear, in: Circle())
    }
}

extension View {
    /// Opens the menu of what is under the pointer on a right-click. Give
    /// it the same actions as the "…" beside it: nothing is found by
    /// right-click alone.
    func rightClickMenu(_ actions: [DropdownAction], style: DropdownMenuStyle = .standard) -> some View {
        modifier(RightClickMenu(actions: actions, style: style))
    }
}

extension View {
    /// Runs `action` on a right-click, with where in the window it was.
    func onRightClick(perform action: @escaping (CGPoint) -> Void) -> some View {
        gesture(RightClick(action: action))
    }
}

extension View {
    /// Offers a "…" menu's actions on the thing itself, for VoiceOver.
    func accessibilityMenu(_ actions: [DropdownAction]) -> some View {
        accessibilityActions {
            ForEach(actions.indices, id: \.self) { index in
                Button(actions[index].label, action: actions[index].run)
            }
        }
    }
}

private struct RightClickMenu: ViewModifier {
    let actions: [DropdownAction]
    let style: DropdownMenuStyle
    @Environment(DropdownCenter.self) private var center: DropdownCenter?

    func body(content: Content) -> some View {
        content.onRightClick { point in
            center?.open(.menu(id: UUID(), at: point, style: style, actions: actions))
        }
    }
}

/// A click of the pointer's other button, or of the only one with Control
/// down, and where in the window it was.
private struct RightClick: UIGestureRecognizerRepresentable {
    let action: (CGPoint) -> Void

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let click = UITapGestureRecognizer()
        click.buttonMaskRequired = .secondary
        return click
    }

    func handleUIGestureRecognizerAction(_ click: UITapGestureRecognizer, context: Context) {
        action(context.converter.location(in: .global))
    }
}

/// Which dropdown is open on a page, if any.
@Observable
final class DropdownCenter {
    static let rowHeight: CGFloat = 36
    /// A row with a second line.
    static let tallRowHeight: CGFloat = 52

    struct Request {
        let id: UUID
        /// Where in the window to open, for a right-click. Otherwise it
        /// opens at the button with this `id`.
        var point: CGPoint?
        let labels: [String]
        let selected: Int?
        /// Rows that remove something, set in the danger colour.
        var destructive: Set<Int> = []
        /// Muted text at a row's end: "Newest ↓", "Gothic ›".
        var details: [Int: String] = [:]
        /// Rows washed in the accent like the chosen one, when several
        /// are chosen at once: the tags a list is filtered by.
        var highlighted: Set<Int> = []
        /// Small spaced capitals over a group of rows ("TYPE", "SORT
        /// BY"), not themselves a choice.
        var headers: Set<Int> = []
        /// Rows with a rule above them, starting a group of their own.
        var dividers: Set<Int> = []
        /// Rows that leave the card open when chosen: ticking one of
        /// several, or a row that opens another card in its place.
        var keepsOpen: Set<Int> = []
        /// SF Symbols at the ends of rows: the shelf's "…" draws one on
        /// every row.
        var icons: [Int: String] = [:]
        /// Rows that end in a small switch, on or off: "Show NSFW".
        /// Choosing one flips it and leaves the card open.
        var switches: [Int: Bool] = [:]
        /// SF Symbols before a row's label: the reader's reading formats
        /// lead with the way the pages go.
        var leadingIcons: [Int: String] = [:]
        /// Each detail on its own line under the label, for a sentence
        /// rather than a count: Reading now's "One big cover, a row
        /// below" beside "Cover rail" cut both short.
        var stackedDetails = false
        var width: CGFloat = 228
        var rowHeight = DropdownCenter.rowHeight
        let choose: (Int) -> Void

        /// Whether a row can be chosen: everything but a group's name.
        func canChoose(_ index: Int) -> Bool {
            labels.indices.contains(index) && !headers.contains(index)
        }

        /// How tall the card is drawn, for placing it.
        var height: CGFloat {
            return CGFloat(labels.count) * rowHeight
                + CGFloat(dividers.count) * 13 + 12
        }
    }

    private(set) var request: Request?
    /// The row under the pointer, or the one the arrow keys are on.
    var highlighted: Int?

    func open(_ request: Request) {
        highlighted = nil
        withAnimation(.easeOut(duration: 0.18)) { self.request = request }
    }

    func close() {
        withAnimation(.easeIn(duration: 0.1)) { request = nil }
    }

    func choose(_ index: Int) {
        guard let request, request.canChoose(index) else { return }
        if !request.keepsOpen.contains(index) { close() }
        request.choose(index)
    }

    /// The arrow keys: the next row that can be chosen, round the ends.
    func moveHighlight(by step: Int) {
        guard let request, request.labels.indices.contains(where: request.canChoose) else { return }
        let count = request.labels.count
        var index = highlighted ?? (step > 0 ? -1 : count)
        repeat { index = (index + step + count) % count } while !request.canChoose(index)
        highlighted = index
    }
}

extension DropdownCenter.Request {
    /// A card of things to do.
    static func menu(id: UUID, at point: CGPoint? = nil, header: String? = nil, style: DropdownMenuStyle, actions: [DropdownAction]) -> Self {
        let offset = header == nil ? 0 : 1
        var icons: [Int: String] = [:]
        for (index, action) in actions.enumerated() { icons[index + offset] = action.systemImage }
        let destructive = actions.indices.filter { actions[$0].destructive }.map { $0 + offset }
        let ruled = style == .standard ? destructive.first.flatMap { $0 > offset ? $0 : nil } : nil
        return Self(
            id: id,
            point: point,
            labels: (header.map { [$0.uppercased()] } ?? []) + actions.map(\.label),
            selected: nil,
            destructive: Set(destructive),
            headers: header == nil ? [] : [0],
            dividers: ruled.map { [$0] } ?? [],
            icons: icons,
            width: style.width
        ) { index in
            actions[index - offset].run()
        }
    }
}

struct DropdownAnchors: PreferenceKey {
    static let defaultValue: [UUID: Anchor<CGRect>] = [:]

    static func reduce(value: inout [UUID: Anchor<CGRect>], nextValue: () -> [UUID: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Draws the dropdowns opened anywhere inside this view.
    func dropdownHost() -> some View {
        modifier(DropdownHost())
    }
}

/// Where a menu's card goes: under its button with their right edges level,
/// or above it when there is no room below for the whole card. Taller than
/// either, it takes the larger. A right-click's card, whose opener has no
/// size, opens from the pointer down and to the right.
struct DropdownPlacement {
    let opener: CGRect
    let page: CGSize

    /// Kept clear between the card and the page's edges.
    private static let inset: CGFloat = 12

    func frame(for card: CGSize) -> CGRect {
        let isAtPointer = opener.isEmpty
        let gap: CGFloat = isAtPointer ? 0 : 8
        let below = page.height - Self.inset - (opener.maxY + gap)
        let above = opener.minY - gap - Self.inset
        let opensBelow = card.height <= below || below >= above
        let height = min(card.height, max(opensBelow ? below : above, 0))
        let x = isAtPointer ? opener.minX : opener.maxX - card.width
        return CGRect(
            x: max(min(x, page.width - card.width - Self.inset), Self.inset),
            y: opensBelow ? opener.maxY + gap : opener.minY - gap - height,
            width: card.width,
            height: height
        )
    }
}

private struct DropdownHost: ViewModifier {
    @State private var center = DropdownCenter()
    @FocusState private var cardHasFocus: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .environment(center)
            .overlayPreferenceValue(DropdownAnchors.self) { anchors in
                if let request = center.request {
                    layer(request, anchors[request.id])
                }
            }
    }

    private func layer(_ request: DropdownCenter.Request, _ anchor: Anchor<CGRect>?) -> some View {
        ZStack {
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture { center.close() }
                .accessibilityHidden(true)
                // Gone at once on close, not faded: a click just after
                // choosing should reach the page.
                .transition(.asymmetric(insertion: .opacity, removal: .identity))
            GeometryReader { proxy in
                if let opener = opener(of: request, anchor, in: proxy) {
                    let place = DropdownPlacement(opener: opener, page: proxy.size)
                        .frame(for: CGSize(width: request.width, height: request.height))
                    card(request, scrolls: place.height < request.height)
                        .frame(width: place.width, height: place.height)
                        .offset(x: place.minX, y: place.minY)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
                }
            }
        }
        .onEscape { center.close() }
        .menuLayer()
    }

    /// What the card opens at: a button, or for a right-click an empty
    /// frame where the pointer is.
    private func opener(of request: DropdownCenter.Request, _ anchor: Anchor<CGRect>?, in proxy: GeometryProxy) -> CGRect? {
        if let point = request.point {
            let origin = proxy.frame(in: .global).origin
            return CGRect(origin: CGPoint(x: point.x - origin.x, y: point.y - origin.y), size: .zero)
        }
        return anchor.map { proxy[$0] }
    }

    private func card(_ request: DropdownCenter.Request, scrolls: Bool) -> some View {
        ScrollView { rows(request) }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDisabled(!scrolls)
            .padding(6)
            .floatingCard()
            .focusable()
            .focusEffectDisabled()
            .focused($cardHasFocus)
            .onAppear { cardHasFocus = true }
            .onKeyPress(.downArrow) { move(by: 1) }
            .onKeyPress(.upArrow) { move(by: -1) }
            .onKeyPress(keys: [.return, .space]) { _ in
                guard let row = center.highlighted else { return .ignored }
                center.choose(row)
                return .handled
            }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
    }

    private func move(by step: Int) -> KeyPress.Result {
        center.moveHighlight(by: step)
        return .handled
    }

    private func rows(_ request: DropdownCenter.Request) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(request.labels.enumerated()), id: \.offset) { index, label in
                let on = index == request.selected || request.highlighted.contains(index)
                if request.dividers.contains(index) {
                    Rectangle()
                        .fill(Token.border)
                        .frame(height: Token.hairline)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                }
                if request.headers.contains(index) {
                    Text(label)
                        .textStyle(.eyebrow)
                        .foregroundStyle(Token.textMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .frame(height: request.rowHeight)
                        .accessibilityAddTraits(.isHeader)
                } else {
                    Button {
                        center.choose(index)
                    } label: {
                        HStack(spacing: 10) {
                            if let icon = request.leadingIcons[index] {
                                Image(systemName: icon)
                                    .font(.system(size: 15, weight: .regular))
                                    .foregroundStyle(on ? Token.accent : Token.text)
                                    .frame(width: 20)
                            }
                            if request.stackedDetails {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(label)
                                        .font(Token.sans(15, on ? 540 : 340))
                                        .foregroundStyle(on ? Token.accent : Token.text)
                                        .lineLimit(1)
                                    if let detail = request.details[index] {
                                        Text(detail)
                                            .font(Token.sans(13, 340))
                                            .foregroundStyle(Token.textMuted)
                                            .lineLimit(2)
                                            .minimumScaleFactor(0.9)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                Text(label)
                                    .font(Token.sans(15, on ? 540 : 340))
                                    .foregroundStyle(on ? Token.accent : request.destructive.contains(index) ? Token.danger : Token.text)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            if !request.stackedDetails, let detail = request.details[index] {
                                Text(detail)
                                    .font(Token.sans(13, 340))
                                    .foregroundStyle(Token.textMuted)
                                    .lineLimit(1)
                            }
                            if let icon = request.icons[index] {
                                Image(systemName: icon)
                                    .font(.system(size: 15, weight: .regular))
                                    .foregroundStyle(request.destructive.contains(index) ? Token.danger : Token.text)
                                    .frame(width: 20)
                            }
                            if let on = request.switches[index] {
                                MenuSwitch(isOn: on)
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(height: request.rowHeight)
                        .background(
                            on ? Token.activeFill : center.highlighted == index ? Token.hover : .clear,
                            in: RoundedRectangle(cornerRadius: Token.Radius.sm)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .onHover { isInside in
                        if isInside { center.highlighted = index } else if center.highlighted == index { center.highlighted = nil }
                    }
                    .accessibilityAddTraits(on || request.switches[index] == true ? [.isSelected] : [])
                }
            }
        }
    }
}

/// The small switch at the end of a dropdown row, 36 by 22, as the
/// extensions' "Show NSFW" draws it. The row is the button; this only
/// shows which way it is.
private struct MenuSwitch: View {
    let isOn: Bool

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? Token.accentFill : Token.rule)
            Circle()
                .fill(Color.white)
                .frame(width: 16, height: 16)
                .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
                .padding(3)
        }
        .frame(width: 36, height: 22)
        .animation(.snappy(duration: 0.18), value: isOn)
        .accessibilityHidden(true)
    }
}
