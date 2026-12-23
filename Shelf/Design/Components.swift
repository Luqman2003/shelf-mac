import SwiftUI

// The pieces every screen is built from, as the design's Final page draws
// them: black ink on a white canvas, rows ruled by hairlines, small grey
// capitals over each section, capsule buttons, round icon buttons washed
// in the accent, and the accent for whatever you can tap or have chosen.
// Screens compose these rather than restating colours and sizes.

// MARK: - Type

/// The small spaced capitals over a section: "ALL BOOKS · 12".
struct SectionLabel: View {
    let text: String
    var color: Color = Token.textMuted

    init(_ text: String, color: Color = Token.textMuted) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .textStyle(.eyebrow)
            .foregroundStyle(color)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A screen's large title, for screens that draw their own header.
struct ScreenTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .textStyle(.display)
            .foregroundStyle(Token.text)
            .lineLimit(2)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The header of a top-level screen: its large title and, at the right,
/// its round buttons. The tab roots draw this in place of a navigation
/// bar, as the design does.
struct ScreenHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            ScreenTitle(title)
            Spacer(minLength: 8)
            trailing
        }
        .frame(minHeight: Token.touchTarget)
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(_ title: String) {
        self.title = title
        self.trailing = EmptyView()
    }
}

// MARK: - Rules

/// A one-point rule across the width, at hairline strength.
struct Hairline: View {
    var color: Color = Token.border

    var body: some View {
        Rectangle().fill(color).frame(height: Token.hairline)
            .accessibilityHidden(true)
    }
}

// MARK: - Buttons

/// An underlined word in the accent, for the few places the design keeps
/// one because it has to stay quiet: a header's "See all", "More" after
/// a paragraph, a dialog's Cancel or Done. Anything else that acts is a
/// `HeaderPill`.
struct TextLink: View {
    let title: String
    var color: Color = Token.accent
    var size: CGFloat = 14
    let action: () -> Void

    init(_ title: String, color: Color = Token.accent, size: CGFloat = 14, action: @escaping () -> Void) {
        self.title = title
        self.color = color
        self.size = size
        self.action = action
    }

    var body: some View {
        Button(action: action) { Label(title: title, color: color, size: size) }
            .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.Radius.sm)))
    }

    private struct Label: View {
        let title: String
        let color: Color
        let size: CGFloat
        @Environment(\.isControlHovered) private var isHovered

        var body: some View {
            Text(title)
                .font(Token.sans(size, 480))
                .underline()
                .foregroundStyle(isHovered ? Token.text : color)
                .frame(minHeight: Token.touchTarget)
                .contentShape(Rectangle())
        }
    }
}

/// The round icon button: back, add, filter, more. Washed in the accent
/// by default, as the design draws nearly every one; `glass` over content
/// that scrolls under it.
struct RoundButton: View {
    enum Style { case wash, filled, quiet, glass }

    let systemImage: String
    let label: String
    var style: Style = .wash
    var size: CGFloat = 40
    /// Named after the label in its tooltip: "Back (⌘[)".
    var shortcut: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RoundGlyph(systemImage: systemImage, style: style, size: size)
                .contentShape(Circle().inset(by: min(0, (size - Token.touchTarget) / 2)))
        }
        .buttonStyle(.drawn(in: Circle()))
        .help(shortcut.map { "\(label) (\($0))" } ?? label)
        .accessibilityLabel(label)
    }
}

/// The circle a `RoundButton` draws, for places that are already a
/// button or a link (a `Menu`'s label, a `NavigationLink`).
struct RoundGlyph: View {
    let systemImage: String
    var style: RoundButton.Style = .wash
    var size: CGFloat = 40

    @Environment(\.isControlHovered) private var isHovered

    var body: some View {
        let glyph = Glyph(name: systemImage, size: size * 0.45, symbolSize: size * 0.42, weight: .medium)
            .foregroundStyle(foreground)
            .frame(width: size, height: size)
        if style == .glass {
            glyph.shelfGlass(in: Circle())
        } else {
            glyph.background(background, in: Circle())
        }
    }

    private var foreground: Color {
        switch style {
        case .wash: Token.onAccentWash
        case .filled: Token.onAccent
        case .quiet, .glass: Token.text
        }
    }

    private var background: Color {
        switch style {
        case .wash: isHovered ? Token.accentWashHover : Token.accentWash
        case .filled: isHovered ? Token.accentFill.mix(with: .white, by: 0.1) : Token.accentFill
        case .quiet: isHovered ? Token.border : Token.fill
        case .glass: .clear
        }
    }
}

/// The bell that opens Activity: a `RoundGlyph`, with the badge's pink
/// dot at its shoulder while something there is unread. For a place
/// that is already a link.
struct BellGlyph: View {
    var unread = false

    var body: some View {
        RoundGlyph(systemImage: "bell")
            .overlay(alignment: .topTrailing) {
                if unread {
                    Circle()
                        .fill(Token.badge)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().strokeBorder(Token.background, lineWidth: 2))
                        .offset(x: 1, y: -1)
                }
            }
            .contentShape(Circle())
            .accessibilityElement()
            .accessibilityLabel("Activity")
            .accessibilityValue(unread ? "New" : "")
    }
}

/// The 32-point circle at the start of a Settings row, with its glyph.
struct RowIcon: View {
    let systemImage: String

    var body: some View {
        Glyph(name: systemImage, size: 17, symbolSize: 15)
            .foregroundStyle(Token.onAccent)
            .frame(width: 32, height: 32)
            .background(Token.accentFill, in: Circle())
            .accessibilityHidden(true)
    }
}

/// An icon by name: one of the design handoff's line icons, kept in
/// Assets.xcassets/Icons as "icon-…" (24-point grid, round caps and
/// joins, no fill), or an SF Symbol for everything else. A line icon is
/// drawn at `size`, the whole 24-point grid; a symbol at `symbolSize`.
struct Glyph: View {
    let name: String
    var size: CGFloat = 20
    var symbolSize: CGFloat?
    var weight: Font.Weight = .regular

    static func isLineIcon(_ name: String) -> Bool { name.hasPrefix("icon-") }

    var body: some View {
        if Self.isLineIcon(name) {
            Image(name)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: name)
                .font(.system(size: symbolSize ?? size * 0.85, weight: weight))
        }
    }
}

/// A chip: a hairline capsule, or ink-filled when it is the one chosen.
struct Pill: View {
    let title: String
    var selected = false
    var count: Int?
    /// An applied tag: an x after the words, a click takes it off.
    var removable = false
    var action: (() -> Void)?

    var body: some View {
        if let action {
            Button(action: action) { PillLabel(title: title, selected: selected, count: count, removable: removable) }
                .buttonStyle(.drawn(in: Capsule()))
                .accessibilityAddTraits(selected ? [.isSelected] : [])
        } else {
            PillLabel(title: title, selected: selected, count: count, removable: removable)
        }
    }
}

/// The tags a page is narrowed to, each a click from gone.
struct AppliedTags: View {
    @Binding var tags: Set<String>

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(tags.sorted(), id: \.self) { tag in
                Pill(title: tag, selected: true, removable: true) {
                    withAnimation(.snappy) { _ = tags.remove(tag) }
                }
                .accessibilityLabel("Remove the \(tag) filter")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Applied tags")
    }
}

private struct PillLabel: View {
    let title: String
    let selected: Bool
    let count: Int?
    let removable: Bool

    @Environment(\.isControlHovered) private var isHovered

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            if let count {
                Text("\(count)").foregroundStyle(selected ? Token.onInverse.opacity(0.7) : Token.textMuted)
            }
            if removable {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
            }
        }
        .font(Token.sans(14, selected ? 480 : 340))
        .foregroundStyle(selected ? Token.onInverse : Token.text)
        .padding(.leading, 14)
        .padding(.trailing, removable ? 10 : 14)
        .frame(height: 32)
        .background(selected ? Token.text : isHovered ? Token.hover : .clear, in: Capsule())
        .overlay {
            if !selected {
                Capsule().strokeBorder(Token.rule, lineWidth: Token.hairline)
            }
        }
        .contentShape(Capsule())
    }
}

/// The design's small button: a 36-point capsule washed in its colour,
/// or accent-filled when it is the one the screen is for. "Edit",
/// "Install", "+ Suggest", "Copy code", "Rate": every action the design
/// once drew as an underlined word, except the quiet few `TextLink`
/// keeps.
struct HeaderPill: View {
    let title: String
    var systemImage: String?
    var prominent = false
    /// Pink, for an action that undoes something: "Update" over an old
    /// version, "Retry" after a failure.
    var danger = false
    /// 14 unless the design sets the words smaller: "Rate" under a
    /// Completed cover is 12.
    var fontSize: CGFloat?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Glyph(name: systemImage, size: 16, symbolSize: 13, weight: .medium)
                }
                Text(title)
            }
        }
        .buttonStyle(.shelf(danger ? .danger : prominent ? .primary : .secondary, fullWidth: false, height: 36, fontSize: fontSize, padding: 16))
        .frame(minHeight: Token.touchTarget)
    }
}

extension HeaderPill {
    init(_ title: String, systemImage: String? = nil, prominent: Bool = false, danger: Bool = false, fontSize: CGFloat? = nil, action: @escaping () -> Void) {
        self.init(title: title, systemImage: systemImage, prominent: prominent, danger: danger, fontSize: fontSize, action: action)
    }
}

// MARK: - Choices

/// The design's switch: 44 by 26, the accent when on, a pale track when
/// off.
struct ShelfSwitchStyle: ToggleStyle {
    /// The size for a switch that rules a whole page.
    var large = false

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 14) {
                configuration.label
                Spacer(minLength: 8)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(configuration.isOn ? Token.accentFill : Token.rule)
                    Circle()
                        .fill(Color.white)
                        .frame(width: large ? 27 : 20, height: large ? 27 : 20)
                        .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
                        .padding(large ? 2 : 3)
                }
                .frame(width: large ? 51 : 44, height: large ? 31 : 26)
                .animation(.snappy(duration: 0.18), value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

/// A row with a switch, and a line under its name saying what it does.
struct ShelfToggle: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.body).foregroundStyle(Token.text)
                if let detail {
                    Text(detail).textStyle(.subhead).foregroundStyle(Token.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .toggleStyle(ShelfSwitchStyle())
        .frame(minHeight: 56)
    }
}

/// A round radio mark, the accent when chosen.
struct RadioMark: View {
    let on: Bool

    var body: some View {
        ZStack {
            Circle().strokeBorder(on ? Token.accentFill : Token.rule, lineWidth: on ? 1.5 : Token.hairline)
            if on { Circle().fill(Token.accentFill).padding(5) }
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}

/// A square check mark, for "I understand" and multi-pick lists.
struct CheckMark: View {
    let on: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 5)
            .strokeBorder(on ? Token.accentFill : Token.rule, lineWidth: on ? 1.5 : Token.hairline)
            .background(on ? Token.accentFill : .clear, in: RoundedRectangle(cornerRadius: 5))
            .overlay {
                if on {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Token.onAccent)
                }
            }
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)
    }
}

/// The design's slider: a 2-point track, the accent up to the value,
/// and a white 20-point knob.
struct ShelfSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0
    /// Read out with the value, as VoiceOver adjusts it.
    var spoken: (Double) -> String = { String(format: "%.1f", $0) }

    /// Whether the drag under way is sideways. A drag that starts on the
    /// slider and goes up or down is the page scrolling, and leaves the
    /// value alone.
    @State private var sideways: Bool?

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width - 20, 1)
            let fraction = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                Capsule().fill(Token.rule).frame(height: 2)
                Capsule().fill(Token.accentFill).frame(width: 10 + width * fraction, height: 2)
                Circle()
                    .fill(Color.white)
                    .frame(width: 20, height: 20)
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .offset(x: width * fraction)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { drag in
                        if sideways == nil {
                            sideways = abs(drag.translation.width) > abs(drag.translation.height)
                        }
                        guard sideways == true else { return }
                        set(at: drag.location.x, width: width)
                    }
                    .onEnded { _ in sideways = nil }
            )
            .simultaneousGesture(
                SpatialTapGesture().onEnded { tap in set(at: tap.location.x, width: width) }
            )
        }
        .frame(height: Token.touchTarget)
        .accessibilityElement()
        .accessibilityValue(spoken(value))
        .accessibilityAdjustableAction { direction in
            let by = step > 0 ? step : (range.upperBound - range.lowerBound) / 10
            set(value + (direction == .increment ? by : -by))
        }
    }

    private func set(at x: CGFloat, width: CGFloat) {
        let t = min(max((x - 10) / width, 0), 1)
        set(range.lowerBound + t * (range.upperBound - range.lowerBound))
    }

    private func set(_ new: Double) {
        var new = min(max(new, range.lowerBound), range.upperBound)
        if step > 0 { new = (new / step).rounded() * step }
        if abs(new - value) > 0.0001 { value = new }
    }
}

extension View {
    /// The edge of a choice drawn as a tile: a hairline, or the accent
    /// at two points when it is the one chosen.
    func choiceOutline(_ selected: Bool, radius: CGFloat = Token.cardRadius, dashed: Bool = false) -> some View {
        overlay {
            RoundedRectangle(cornerRadius: radius)
                .strokeBorder(
                    selected ? Token.accentFill : Token.rule,
                    style: StrokeStyle(lineWidth: selected ? 2 : Token.hairline, dash: dashed && !selected ? [4, 3] : [])
                )
        }
    }

    /// The ring around a chosen swatch or theme card: a gap of canvas,
    /// then two points of `color`.
    func selectionRing(_ selected: Bool, color: Color = Token.accentFill, gap: CGFloat, radius: CGFloat? = nil) -> some View {
        overlay {
            if selected {
                Group {
                    if let radius {
                        RoundedRectangle(cornerRadius: radius + gap + 1)
                            .strokeBorder(color, lineWidth: 2)
                    } else {
                        Circle().strokeBorder(color, lineWidth: 2)
                    }
                }
                .padding(-(gap + 2))
                .allowsHitTesting(false)
            }
        }
    }
}

// MARK: - Identity

/// You, a member or a group: a circle of one of the sixteen identity
/// colours with white initials, as the design draws members.
struct ColourDot: View {
    let index: Int
    var initials: String?
    var size: CGFloat = 34
    /// A canvas-coloured ring, for dots that overlap in a stack.
    var ringed = false
    /// This is you: your photo stands in for the colour once you have
    /// picked one, so changing it changes every place you are drawn.
    var isYou = false
    /// Their photo on the group's server.
    var photo: FaceRef?

    init(index: Int, initials: String? = nil, size: CGFloat = 34, ringed: Bool = false, isYou: Bool = false, photo: FaceRef? = nil) {
        self.index = index
        self.initials = initials
        self.size = size
        self.ringed = ringed
        self.isYou = isYou
        self.photo = photo
    }

    init(_ face: Face, size: CGFloat = 34, ringed: Bool = false) {
        self.init(index: face.index, initials: face.initials, size: size, ringed: ringed, isYou: face.isYou, photo: face.photo)
    }

    var body: some View {
        if let photo {
            FacePhoto(ref: photo) { dot }
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay {
                    if ringed { Circle().strokeBorder(Token.background, lineWidth: 2) }
                }
                .accessibilityHidden(true)
        } else if isYou, let photo = ProfilePhoto.shared.image {
            Image(uiImage: photo)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay {
                    if ringed { Circle().strokeBorder(Token.background, lineWidth: 2) }
                }
                .accessibilityHidden(true)
        } else {
            dot
        }
    }

    private var dot: some View {
        Circle()
            .fill(Identity.color(index))
            .frame(width: size, height: size)
            .overlay {
                if let initials, size >= 22, !initials.isEmpty {
                    Text(initials)
                        .font(Token.sans((size / 3).rounded(), 540))
                        .foregroundStyle(.white)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                        .padding(2)
                }
            }
            .overlay {
                if ringed { Circle().strokeBorder(Token.background, lineWidth: 2) }
            }
            .accessibilityHidden(true)
    }

    /// "Maya Ortiz" → "MO", "maya" → "MA".
    static func initials(_ name: String) -> String {
        let words = name.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "_" }).filter { !$0.isEmpty }
        if words.count >= 2 { return String(words[0].prefix(1) + words[1].prefix(1)).uppercased() }
        return String(name.trimmingCharacters(in: .whitespaces).prefix(2)).uppercased()
    }
}

/// You, large, where your photo is chosen: Settings › Profile and
/// first launch. Your photo with a camera badge, as the design draws
/// it; your colour and initials until there is one. A tap picks a photo.
struct ProfileAvatar: View {
    let index: Int
    let name: String
    let action: () -> Void

    var body: some View {
        CameraAvatar(
            label: ProfilePhoto.shared.image == nil ? "No photo yet" : "Your photo",
            action: action
        ) { YouDot(index: index, name: name, size: 96) }
    }
}

/// A photo just chosen and not sent anywhere yet, or what stands in for
/// one.
struct PhotoCircle<Empty: View>: View {
    let image: UIImage?
    let size: CGFloat
    @ViewBuilder var empty: Empty

    var body: some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .accessibilityHidden(true)
        } else {
            empty
        }
    }
}

/// A 96-point face with the camera on its edge, to choose a photo.
struct CameraAvatar<Face: View>: View {
    let label: String
    let action: () -> Void
    @ViewBuilder var face: Face

    var body: some View {
        Button(action: action) {
            face
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "camera")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Token.onAccent)
                        .frame(width: 32, height: 32)
                        .background(Token.accentFill, in: Circle())
                        .overlay { Circle().strokeBorder(Token.background, lineWidth: 3) }
                }
        }
        .buttonStyle(.drawn(in: Circle()))
        .accessibilityLabel(label)
        .accessibilityHint("Choose a photo")
    }
}

/// The groups reading a book, marked on its cover as the design does:
/// each group's colour with its initials, overlapping from the cover's
/// bottom-left corner, ringed in white to lift them off the artwork.
struct GroupMarks: View {
    let groups: [Membership]
    /// 24 on a Reading now card, 20 under a shelf cover.
    var size: CGFloat = 20
    /// White on a cover; the page's own colour where there is none.
    var rim: Color = .white

    var body: some View {
        HStack(spacing: size >= 24 ? -8 : -6) {
            ForEach(groups) { membership in
                GroupFace(membership: membership, size: size)
                    .overlay(Circle().strokeBorder(rim, lineWidth: 1.5))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Reading with \(ListFormatter.localizedString(byJoining: groups.map(\.clubName)))")
    }
}

/// A group's photo, or its colour with small initials: the marks on
/// covers and in the reader's menus.
struct GroupFace: View {
    let membership: Membership
    let size: CGFloat

    var body: some View {
        FacePhoto(ref: membership.face.photo) {
            Text(ColourDot.initials(membership.clubName))
                .font(Token.sans(size >= 28 ? 10 : size >= 24 ? 9 : 8, 540))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: size, height: size)
                .background(Identity.color(membership.face.index))
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

/// Five stars as the Final sets them: the ★ glyph, the stars given in
/// the accent and the rest in the rule colour. A half star is the left
/// half of one.
struct StarGlyphs: View {
    let rating: Double
    var size: CGFloat = 13
    var color: Color = Token.accent

    var body: some View {
        HStack(spacing: 1) {
            ForEach(1 ... 5, id: \.self) { n in
                let fill = rating >= Double(n) ? 1 : rating >= Double(n) - 0.5 ? 0.5 : 0
                Text("★")
                    .font(Token.sans(size, 400))
                    .foregroundStyle(Token.rule)
                    .overlay {
                        if fill > 0 {
                            Text("★")
                                .font(Token.sans(size, 400))
                                .foregroundStyle(color)
                                .mask(alignment: .leading) {
                                    GeometryReader { proxy in
                                        Rectangle().frame(width: proxy.size.width * fill)
                                    }
                                }
                        }
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(rating))
    }

    /// "4.5 stars", "1 star".
    static func spoken(_ rating: Double) -> String {
        let whole = rating.rounded(.down) == rating
        let number = whole ? "\(Int(rating))" : String(format: "%.1f", rating)
        return rating == 1 ? "1 star" : "\(number) stars"
    }
}

/// The people in a group, or reading a book, as overlapping colour
/// dots: 18 points, each ringed in the canvas and tucked 5 under the
/// last, as the Groups list draws them.
struct MemberDots: View {
    let faces: [Face]
    var size: CGFloat = 18
    var limit = 6

    var body: some View {
        HStack(spacing: -5) {
            ForEach(Array(faces.prefix(limit).enumerated()), id: \.offset) { _, face in
                ColourDot(face, size: size)
                    .background(Circle().fill(Token.background).padding(-2))
            }
        }
        .padding(.leading, 2)
        .accessibilityHidden(true)
    }
}

extension ClubMember {
    /// Their colour, or one that follows from their name when they
    /// never picked one (or the server predates colours).
    var colorIndex: Int { color ?? Identity.fallback(for: displayName) }
}

extension GroupBook.Reader {
    var colorIndex: Int { color ?? Identity.fallback(for: displayName) }
}

// MARK: - Books

/// A 2:3 cover. Shows artwork when the catalog has it, filling the box;
/// otherwise the design's "no cover found" (V10, Soft color): a flat,
/// soft tint with its matching dark ink, picked from the title so each
/// coverless book differs but keeps its own. The author sits top left in
/// small capitals, a solid ink dot top right, the title at the foot. Under
/// 60 points wide there is no room for words: just the tint, and the dot
/// at the bottom left.
struct CoverTile: View {
    let title: String
    let kindLabel: String
    var author: String?
    var artworkURL: URL?
    /// Kept for callers; the tint now follows the title.
    var seed: Int = 0
    /// Groups' marks sit at the bottom left: the title moves up clear
    /// of them.
    var badged = false

    var body: some View {
        // The empty colour is what decides the size, and the artwork
        // is painted into it. The obvious shape — artwork in a stack
        // with an aspect ratio on the outside — lets the image size
        // the stack instead, so a landscape cover comes out wider than
        // its column and paints over whatever is beside it. A comic's
        // cover is the first page of the file, and plenty of those are
        // a scanlator's landscape credits page.
        Color.clear
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .overlay {
                if artworkURL != nil {
                    CatalogImage(url: artworkURL) { placeholder }
                } else {
                    placeholder
                }
            }
            .clipShape(.rect(cornerRadius: Token.coverRadius))
            .overlay {
                // A white cover on a white canvas needs an edge.
                RoundedRectangle(cornerRadius: Token.coverRadius)
                    .strokeBorder(Color.black.opacity(0.08), lineWidth: Token.hairline)
            }
    }

    private var placeholder: some View {
        let tint = Self.tint(for: title)
        let ink = Color(hex: tint.ink)
        return GeometryReader { proxy in
            let width = proxy.size.width
            let inset = width * 0.09
            let dot = max(width * 0.095, 4)
            ZStack(alignment: .topLeading) {
                Color(hex: tint.fill)
                if width < 60 {
                    Circle()
                        .fill(ink)
                        .frame(width: dot, height: dot)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(inset)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .top, spacing: inset * 0.6) {
                            Text((author ?? kindLabel).uppercased())
                                .font(Token.sans(max(width * 0.0715, 5), 540))
                                .tracking(0.6)
                                .foregroundStyle(ink.opacity(0.8))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Circle()
                                .fill(ink)
                                .frame(width: dot, height: dot)
                        }
                        Spacer(minLength: 0)
                        Text(title)
                            .font(Token.sans(max(width * 0.122, 7), 540))
                            .tracking(-0.2)
                            .foregroundStyle(ink)
                            .lineLimit(4)
                            .minimumScaleFactor(0.7)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, badged ? 28 : 0)
                    }
                    .padding(inset)
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// Soft tints and their inks. The first is the design's own, as
    /// Alice in Wonderland wears it.
    static let tints: [(fill: UInt32, ink: UInt32)] = [
        (0xDCE4E1, 0x2F4A43), (0xE6DFD4, 0x54422E), (0xE1DDEA, 0x3F3558), (0xEADBD8, 0x6A3530),
        (0xDCE2EB, 0x2E425E), (0xE7E4D2, 0x4F4927), (0xE9DCE4, 0x5C2E4A), (0xD9E5DA, 0x2E4D33),
    ]

    /// The same tint for a title every time: its letters hashed (FNV-1a)
    /// into the set.
    static func tint(for title: String) -> (fill: UInt32, ink: UInt32) {
        var hash: UInt32 = 2_166_136_261
        for byte in title.lowercased().utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        return tints[Int(hash % UInt32(tints.count))]
    }
}

/// A thin progress bar: the accent over a pale trough.
struct ProgressTrack: View {
    let fraction: Double
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Token.border)
                Capsule().fill(Token.accentFill)
                    .frame(width: max(proxy.size.width * min(max(fraction, 0), 1), fraction > 0 ? height * 2 : 0))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

// MARK: - Surfaces

/// A panel lifted off the canvas by a hairline.
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .panel()
    }
}

/// The empty state: what is missing, why it matters, one way forward.
struct EmptyHint: View {
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            Text(title)
                .textStyle(.title)
                .foregroundStyle(Token.text)
                .multilineTextAlignment(.center)
            Text(message)
                .textStyle(.subhead)
                .foregroundStyle(Token.textMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.shelf(.primary, fullWidth: false))
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, Token.gutter)
    }
}

/// A one-line notice: offline, failed, saved. Quiet, with an optional
/// way to try again.
struct Notice: View {
    let text: String
    var systemImage: String = "exclamationmark.circle"
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: systemImage).font(.system(size: 13))
            Text(text).textStyle(.subhead).frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle, let action {
                HeaderPill(actionTitle, action: action)
                    .padding(.vertical, -6)
            }
        }
        .foregroundStyle(Token.textMuted)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Token.fill, in: RoundedRectangle(cornerRadius: Token.fieldRadius))
    }
}

/// What ⌘R says about new chapters. An answer goes after a few seconds;
/// a problem stays until it is tried again.
struct ChapterCheckNotice: View {
    @Binding var check: ChapterCheck?
    let retry: () -> Void

    var body: some View {
        switch check {
        case nil: EmptyView()
        case .failed: Notice(text: check?.text ?? "", actionTitle: "Try again", action: retry)
        case .looking: Notice(text: check?.text ?? "", systemImage: "arrow.clockwise")
        case .found:
            Notice(text: check?.text ?? "", systemImage: "checkmark")
                .task {
                    try? await Task.sleep(for: .seconds(4))
                    if !Task.isCancelled { withAnimation(.snappy) { check = nil } }
                }
        }
    }
}

/// A nudge with one thing to do, on a wash of the accent: "At the end?
/// Rate it while it’s fresh", or a group's "How was it?". A mark leads
/// it: the accent's star, or the group's colour.
struct PromptCard<Mark: View>: View {
    let title: String
    let message: String
    let action: String
    let run: () -> Void
    @ViewBuilder var mark: Mark

    var body: some View {
        HStack(spacing: 14) {
            mark
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .textStyle(.headline)
                    .foregroundStyle(Token.text)
                Text(message)
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            HeaderPill(action, prominent: true, action: run)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Token.activeFill, in: RoundedRectangle(cornerRadius: Token.Radius.md))
    }
}

/// The accent's star in a filled circle, leading a prompt to rate.
struct StarMark: View {
    var body: some View {
        Image(systemName: "star")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Token.onAccent)
            .frame(width: 32, height: 32)
            .background(Token.accentFill, in: Circle())
    }
}

/// Loading: a spinner with a line saying what for.
struct LoadingLine: View {
    var text = "Fetching…"

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().tint(Token.textMuted)
            Text(text).textStyle(.subhead).foregroundStyle(Token.textMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

extension View {
    /// A panel: the card surface with a hairline edge, no shadow. The
    /// design lifts with lines, not depth.
    func panel(radius: CGFloat = Token.cardRadius) -> some View {
        background(Token.card, in: RoundedRectangle(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(Token.border, lineWidth: Token.hairline)
            }
    }

    /// What floats over a page: a menu, a dialog, a sheet. White, a soft
    /// shadow, and a line where the shadow alone would not show.
    func floatingCard(radius: CGFloat = Token.menuRadius) -> some View {
        modifier(FloatingCard(radius: radius))
    }

    /// A field: a hairline outline, rounded small.
    func fieldBackground(radius: CGFloat = Token.fieldRadius) -> some View {
        overlay {
            RoundedRectangle(cornerRadius: radius)
                .strokeBorder(Token.rule, lineWidth: Token.hairline)
        }
    }
}

private struct FloatingCard: ViewModifier {
    let radius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        let isFlat = Theme.current == .eReader
        content
            // The card casts the shadow, not each row's words.
            .background {
                shape
                    .fill(Token.card)
                    .shadow(color: .black.opacity(isFlat ? 0 : 0.18), radius: 24, y: 10)
            }
            .overlay {
                if isFlat || colorScheme == .dark {
                    shape.strokeBorder(isFlat ? Token.rule : Token.border, lineWidth: Token.hairline)
                        .allowsHitTesting(false)
                }
            }
    }
}

/// A count of comments you have not read: on the Groups tab, a group's
/// row, a book card and the reader's comments button. The design's pink,
/// so it means one thing everywhere.
struct UnreadBadge: View {
    let count: Int
    /// The Groups list's size: 20 high, 11-point figures. The small one
    /// sits on a tab or a button.
    var large = false

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(Token.sans(large ? 11 : 10, large ? 540 : 700).monospacedDigit())
            .foregroundStyle(Token.onBadge)
            .padding(.horizontal, large ? 6 : 5)
            .frame(minWidth: large ? 20 : 17, minHeight: large ? 20 : 17)
            .background(Token.badge, in: Capsule())
            .accessibilityHidden(true)
    }
}
