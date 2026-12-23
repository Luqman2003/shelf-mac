import SwiftUI

/// The search box of a page: outlined, 320 wide where there is room, or as
/// wide as the card it is in.
/// ⌘F puts the cursor in it. Esc clears what is typed, then leaves it.
struct SearchField: View {
    let prompt: String
    @Binding var text: String
    /// Set by a page that moves the cursor here itself.
    var focus: FocusState<Bool>.Binding?
    /// Whether tags narrow the page as well. They can be on with nothing
    /// typed, so the x is then always there and `clear` takes them off too.
    var filtersAreOn = false
    var maxWidth: CGFloat = 320
    /// What the x does besides emptying the box.
    var clear: () -> Void = {}
    var submit: () -> Void = {}

    /// Kept as well as the page's: a page's own is not followed from here,
    /// so the outline would not change with it.
    @FocusState private var ownFocus: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(Token.text)
                .accessibilityHidden(true)
            TextField("Search", text: $text, prompt: .prompt(prompt))
                .textFieldStyle(.plain)
                .focused($ownFocus)
                .focused(focus ?? $ownFocus)
                .focusEffectDisabled()
                .font(Token.sans(15, 400))
                .foregroundStyle(Token.text)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit(submit)
                .onKeyPress(.escape) {
                    escape()
                    return .handled
                }
            if filtersAreOn || !text.isEmpty {
                Button(action: clearAll) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Token.textMuted)
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .buttonStyle(.icon)
                .help(clearLabel)
                .accessibilityLabel(clearLabel)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(height: Token.touchTarget)
        .overlay {
            RoundedRectangle(cornerRadius: Token.fieldRadius)
                .strokeBorder(outline, lineWidth: ownFocus ? 1.5 : Token.hairline)
        }
        .contentShape(Rectangle())
        .onTapGesture { ownFocus = true }
        .onHover { isHovered = $0 }
        .frame(minWidth: 180, idealWidth: 320, maxWidth: maxWidth)
        .menuCommand(.find) { ownFocus = true }
        // The window's own Esc can hear the key before the field does. This
        // answers it ahead of the card the field may be in.
        .background {
            if ownFocus { Color.clear.menuCommand(.escape, perform: escape) }
        }
    }

    private var outline: Color {
        if ownFocus { return Token.accent }
        return isHovered ? Token.textMuted : Token.rule
    }

    private var clearLabel: String { filtersAreOn ? "Clear search and filters" : "Clear search" }

    private func escape() {
        if text.isEmpty { ownFocus = false } else { clearAll() }
    }

    private func clearAll() {
        text = ""
        clear()
    }
}
