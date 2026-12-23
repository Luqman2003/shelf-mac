import SwiftUI

// What a pointer uncovers. The iPhone holds a finger on a cover for its
// menu and swipes between things; here the cover shows a "…" and the row
// of things its arrows while the pointer, or the keyboard, is on them.

extension View {
    /// Lays `control` over this view, shown while the pointer or the
    /// keyboard is on either of them.
    func revealOnHover<Control: View>(
        alignment: Alignment = .topTrailing,
        @ViewBuilder control: () -> Control
    ) -> some View {
        modifier(RevealOnHover(alignment: alignment, control: control()))
    }

    /// Gives a cover its menu: a "…" on it, the same menu on a
    /// right-click, and each thing in it as a VoiceOver action.
    @ViewBuilder
    func coverMenu(_ title: String, _ actions: [DropdownAction]) -> some View {
        if actions.isEmpty {
            self
        } else {
            revealOnHover {
                DropdownMenuButton(title: title, actions: actions, style: .cover) { MoreOnCover() }
                    .padding(Token.Space.xs)
            }
            .rightClickMenu(actions, style: .cover)
            .accessibilityMenu(actions)
        }
    }
}

private struct RevealOnHover<Control: View>: ViewModifier {
    let alignment: Alignment
    let control: Control

    @State private var isHovered = false
    @FocusState private var contentHasFocus: Bool
    @FocusState private var controlHasFocus: Bool

    func body(content: Content) -> some View {
        content
            .focused($contentHasFocus)
            .overlay(alignment: alignment) {
                // Hidden rather than taken away: a menu it has opened
                // still hangs from it.
                control
                    .focused($controlHasFocus)
                    .opacity(isHovered || contentHasFocus || controlHasFocus ? 1 : 0)
            }
            .onHover { isHovered = $0 }
    }
}

/// The "…" on a picture, readable on any cover and in every theme.
struct MoreOnCover: View {
    @Environment(\.isControlHovered) private var isHovered

    var body: some View {
        Image(systemName: "ellipsis")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(.black.opacity(isHovered ? 0.5 : 0.28), in: Circle())
            .contentShape(Circle())
    }
}
