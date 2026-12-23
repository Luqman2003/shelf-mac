import SwiftUI

// The comments panel's small menus, drawn in the page's colors: which group
// to show, which to post to, and what to attach.

/// A group's color with its initials.
struct GroupDot: View {
    let group: Membership
    let size: CGFloat
    var rim: Color?

    var body: some View {
        GroupFace(membership: group, size: size)
            .overlay {
                if let rim { Circle().strokeBorder(rim, lineWidth: 2) }
            }
            .accessibilityHidden(true)
    }
}

/// Picks one of your groups, or all of them.
struct GroupMenu: View {
    let title: String
    let groups: [Membership]
    let chosen: Membership.ID?
    /// The first row's name, when choosing them all is possible.
    var allTitle: String?
    var footnote: String?
    let palette: ReaderPalette
    let choose: (Membership.ID?) -> Void

    var body: some View {
        MenuCard(width: 248, palette: palette) {
            Text(title)
                .textStyle(.eyebrow)
                .foregroundStyle(palette.muted)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            if let allTitle {
                MenuRow(title: allTitle, isOn: chosen == nil, palette: palette) { choose(nil) } icon: {
                    HStack(spacing: -8) {
                        ForEach(groups.prefix(3)) { GroupDot(group: $0, size: 22, rim: palette.surface) }
                    }
                }
            }
            ForEach(groups) { group in
                MenuRow(title: group.clubName, isOn: chosen == group.id, palette: palette) { choose(group.id) } icon: {
                    GroupDot(group: group, size: 24)
                }
            }
            if let footnote {
                palette.line
                    .frame(height: Token.hairline)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 8)
                Text(footnote)
                    .font(Token.sans(12, 340))
                    .foregroundStyle(palette.muted)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
            }
        }
    }
}

struct MenuCard<Content: View>: View {
    let width: CGFloat
    let palette: ReaderPalette
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(6)
            .frame(width: width)
            .pageCard(palette)
            .fixedSize()
    }
}

/// A choice in a menu: the chosen one washed in the accent and ticked.
struct MenuRow<Icon: View>: View {
    let title: String
    var isOn = false
    let palette: ReaderPalette
    let action: () -> Void
    @ViewBuilder var icon: Icon

    var body: some View {
        Button(action: action) { MenuRowLabel(title: title, isOn: isOn, palette: palette, icon: icon) }
            .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: 10)))
            .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}

private struct MenuRowLabel<Icon: View>: View {
    let title: String
    let isOn: Bool
    let palette: ReaderPalette
    let icon: Icon

    @Environment(\.isControlHovered) private var isHovered

    var body: some View {
        HStack(spacing: 10) {
            icon.frame(minWidth: 28, alignment: .leading)
            Text(title)
                .font(Token.sans(15, isOn ? 540 : 340))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isOn {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
            }
        }
        .foregroundStyle(isOn ? palette.accent : palette.ink)
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(
            isOn ? palette.accent.opacity(0.08) : isHovered ? palette.fill : .clear,
            in: RoundedRectangle(cornerRadius: 10)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}
