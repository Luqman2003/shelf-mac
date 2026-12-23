import SwiftUI

// The cards of a flow's steps: choices, things to agree to, and tips.

/// One of a few choices as a card. No radio: the chosen one is told by its
/// accent border and its wash.
struct ChoiceCard<Content: View>: View {
    let isOn: Bool
    let choose: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        Button { withAnimation(.snappy(duration: 0.2), choose) } label: {
            CardLabel(isOn: isOn) { content }
        }
        .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.Radius.md)))
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }

    private struct CardLabel: View {
        let isOn: Bool
        @ViewBuilder let content: Content
        @Environment(\.isControlHovered) private var isHovered

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Token.Radius.md)
            content
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 16)
                .background(isOn ? Token.accentFill.opacity(0.06) : isHovered ? Token.hover : .clear, in: shape)
                .overlay {
                    shape.strokeBorder(isOn ? Token.accentFill : Token.border, lineWidth: isOn ? 1.5 : Token.hairline)
                }
                .contentShape(shape)
        }
    }
}

/// Something to read and tick before going on: "Posting rules".
struct Agreement: View {
    let icon: String
    let title: String
    let paragraphs: [String]
    let agree: String
    @Binding var isOn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 17))
                Text(title)
                    .font(Token.sans(15, 540))
                    .tracking(-0.14)
            }
            .foregroundStyle(Token.text)
            ForEach(paragraphs, id: \.self) { paragraph in
                Text(paragraph)
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button { isOn.toggle() } label: {
                HStack(spacing: 12) {
                    CheckMark(on: isOn)
                    Text(agree)
                        .textStyle(.subhead)
                        .foregroundStyle(Token.text)
                }
                .frame(minHeight: Token.touchTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .accessibilityAddTraits(isOn ? [.isSelected] : [])
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 16)
        .overlay(alignment: .top) { Hairline() }
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// A line of good news over a step's button, on the accent's wash.
struct TipCard: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        HStack(spacing: 14) {
            Glyph(name: icon, size: 20, symbolSize: 17, weight: .medium)
                .foregroundStyle(Token.onAccent)
                .frame(width: 40, height: 40)
                .background(Token.accentFill, in: Circle())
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
        }
        .padding(14)
        .background(Token.activeFill, in: RoundedRectangle(cornerRadius: Token.Radius.md))
        .accessibilityElement(children: .combine)
    }
}
