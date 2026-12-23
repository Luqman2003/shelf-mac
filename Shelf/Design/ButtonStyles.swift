import SwiftUI

// How everything you can click answers the pointer and the keyboard. One
// style per kind of control, so no screen draws a hover or a focus ring
// of its own:
//
//   .shelf(…)          a pill
//   .drawn(in:)        a control that draws its own hover: a round button,
//                      a chip, a word (see `isControlHovered`)
//   .row               a row of a list, lit from edge to edge
//   .icon              a small icon or a word with nothing behind it
//   .cover             a book's cover, which lifts

// MARK: - State

/// What the pointer and the keyboard are doing to a control.
struct ControlState {
    let isHovered: Bool
    let isPressed: Bool
    /// Focused from the keyboard. A click does not focus a button.
    let isFocused: Bool

    /// Every control fades by the same amount while it is held down.
    var opacity: Double { isPressed ? 0.72 : 1 }
}

extension EnvironmentValues {
    /// Whether the control this is drawn in is under the pointer, for a
    /// label that changes its own fill or ink.
    @Entry var isControlHovered = false
}

/// Follows the pointer and focus for a button style, which cannot keep
/// state itself.
private struct ControlStateReader<Content: View>: View {
    let configuration: ButtonStyleConfiguration
    @ViewBuilder let content: (ControlState) -> Content

    @State private var isInside = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        let isHovered = isInside && isEnabled
        content(ControlState(isHovered: isHovered, isPressed: configuration.isPressed, isFocused: isFocused))
            .environment(\.isControlHovered, isHovered)
            .onHover { isInside = $0 }
            // The ring is ours, in the accent.
            .focusEffectDisabled()
    }
}

extension View {
    /// The ring around what the keyboard is on: two points of accent, two
    /// points outside the shape.
    func focusRing(_ isFocused: Bool, in shape: some InsettableShape) -> some View {
        overlay {
            if isFocused {
                shape.inset(by: -3)
                    .stroke(Token.accent, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
    }
}

// MARK: - Pills

/// The app's buttons, all capsules. `primary` is the one thing a screen
/// is for: the accent, filled. `secondary` is the accent washed thin.
/// `quiet` is ink washed thin, `outline` a hairline capsule, and `danger`
/// the pink washed thin, for remove, leave and disband.
struct ShelfButtonStyle: ButtonStyle {
    /// `danger` is the pink wash with pink words; `destructive` is the
    /// solid pink a dialog's Remove is drawn in.
    enum Kind { case primary, secondary, quiet, outline, danger, destructive }

    var kind: Kind = .primary
    var fullWidth = true
    var height: CGFloat = Token.buttonHeight
    /// The design sets a few small buttons smaller still: the 36-point
    /// Continue and Join on a group's book cards are 11.
    var fontSize: CGFloat?
    /// Space either side of the words: 20, or 16 on a 36-point pill.
    var padding: CGFloat = 20

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        ControlStateReader(configuration: configuration) { state in
            configuration.label
                .font(Token.sans(fontSize ?? (height < 40 ? 14 : 16), 480))
                .tracking(-0.14)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(foreground)
                .padding(.horizontal, padding)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .frame(height: height)
                .background(background(isHovered: state.isHovered), in: Capsule())
                .overlay {
                    if kind == .outline {
                        Capsule().strokeBorder(Token.rule, lineWidth: Token.hairline)
                    }
                }
                .opacity(isEnabled ? state.opacity : 0.35)
                .focusRing(state.isFocused, in: Capsule())
                .contentShape(Capsule())
        }
    }

    private var foreground: Color {
        switch kind {
        case .primary, .destructive: Token.onAccent
        case .secondary: Token.onAccentWash
        case .quiet, .outline: Token.text
        case .danger: Token.danger
        }
    }

    private func background(isHovered: Bool) -> Color {
        switch kind {
        case .primary: isHovered ? Token.accentFill.mix(with: .white, by: 0.1) : Token.accentFill
        case .destructive: isHovered ? Token.danger.mix(with: .white, by: 0.1) : Token.danger
        case .secondary: isHovered ? Token.accentWashHover : Token.accentWash
        case .danger: isHovered ? Token.dangerWashHover : Token.dangerWash
        case .quiet: isHovered ? Token.border : Token.fill
        case .outline: isHovered ? Token.hover : .clear
        }
    }
}

extension ButtonStyle where Self == ShelfButtonStyle {
    static var shelf: ShelfButtonStyle { ShelfButtonStyle() }
    static func shelf(_ kind: ShelfButtonStyle.Kind, fullWidth: Bool = true, height: CGFloat = Token.buttonHeight, fontSize: CGFloat? = nil, padding: CGFloat = 20) -> ShelfButtonStyle {
        ShelfButtonStyle(kind: kind, fullWidth: fullWidth, height: height, fontSize: fontSize, padding: padding)
    }
}

// MARK: - Controls that draw themselves

/// For a label that is already the whole control and reads
/// `isControlHovered` for its own hover. Adds only the press and the ring.
struct DrawnButtonStyle<Outline: InsettableShape>: ButtonStyle {
    let outline: Outline

    func makeBody(configuration: Configuration) -> some View {
        ControlStateReader(configuration: configuration) { state in
            configuration.label
                .opacity(state.opacity)
                .focusRing(state.isFocused, in: outline)
        }
    }
}

extension ButtonStyle {
    static func drawn<Outline: InsettableShape>(in outline: Outline) -> DrawnButtonStyle<Outline> where Self == DrawnButtonStyle<Outline> {
        DrawnButtonStyle(outline: outline)
    }
}

// MARK: - Rows and icons

/// Nothing behind it until the pointer is over it, then the hover wash.
struct HoverFillButtonStyle: ButtonStyle {
    /// How far the wash reaches past the label on each side, so a row's
    /// words stay on the page's edge and the wash hangs outside it.
    let overhang: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Token.Radius.md)
        ControlStateReader(configuration: configuration) { state in
            configuration.label
                .opacity(state.opacity)
                .background {
                    shape
                        .fill(state.isHovered ? Token.hover : .clear)
                        .focusRing(state.isFocused, in: shape)
                        .padding(.horizontal, -overhang)
                }
        }
    }
}

extension ButtonStyle where Self == HoverFillButtonStyle {
    static var row: HoverFillButtonStyle { HoverFillButtonStyle(overhang: 12) }
    static var icon: HoverFillButtonStyle { HoverFillButtonStyle(overhang: 0) }
}

// MARK: - Covers

extension View {
    /// Lifts a cover or a group's tile off the page while the control it is
    /// drawn in is under the pointer. For a label with words under its
    /// cover, put this on the cover alone and give the button `.drawn(in:)`.
    func coverLift(radius: CGFloat = Token.coverRadius) -> some View {
        modifier(CoverLift(shape: RoundedRectangle(cornerRadius: radius)))
    }
}

/// E-reader has no depth to show, so there the cover is outlined instead.
private struct CoverLift: ViewModifier {
    let shape: RoundedRectangle

    @Environment(\.isControlHovered) private var isHovered
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isFlat = Theme.current == .eReader
        let isLifted = isHovered && !isFlat
        content
            .background {
                shape
                    .fill(Token.card)
                    .shadow(color: .black.opacity(isLifted ? 0.18 : 0), radius: 10, y: 10)
            }
            .overlay {
                if isHovered, isFlat {
                    shape.strokeBorder(Token.text, lineWidth: Token.hairline)
                }
            }
            .offset(y: isLifted && !reduceMotion ? -2 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isLifted)
    }
}

/// A button that is a cover and nothing else.
struct CoverButtonStyle: ButtonStyle {
    var radius: CGFloat = Token.coverRadius

    func makeBody(configuration: Configuration) -> some View {
        ControlStateReader(configuration: configuration) { state in
            configuration.label
                .coverLift(radius: radius)
                .opacity(state.opacity)
                .focusRing(state.isFocused, in: RoundedRectangle(cornerRadius: radius))
        }
    }
}

extension ButtonStyle where Self == CoverButtonStyle {
    static var cover: CoverButtonStyle { CoverButtonStyle() }
    static func cover(radius: CGFloat) -> CoverButtonStyle { CoverButtonStyle(radius: radius) }
}
