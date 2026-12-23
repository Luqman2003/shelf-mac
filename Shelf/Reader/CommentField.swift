import SwiftUI

/// Where a comment is written, growing with it up to `lines` tall.
///
/// A text editor, because Return starts a new line in one. A text field on
/// the Mac takes it as being done, however tall the field is.
struct CommentField: View {
    @Binding var text: String
    var prompt = ""
    let lines: Int
    let palette: ReaderPalette
    /// What ⌘Return does.
    let submit: () -> Void

    var body: some View {
        // The words themselves say how tall the editor is.
        Text(text.isEmpty || text.hasSuffix("\n") ? text + " " : text)
            .lineLimit(1 ... lines)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hidden()
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(prompt)
                        .foregroundStyle(palette.muted)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                TextEditor(text: $text)
                    .scrollContentBackground(.hidden)
                    .foregroundStyle(palette.ink)
                    .tint(palette.accentFill)
                    // The editor's own margins around its text.
                    .padding(.horizontal, -5)
                    .padding(.vertical, -8)
                    .onKeyPress(keys: [.return], phases: .down) { press in
                        guard press.modifiers.contains(.command) else { return .ignored }
                        submit()
                        return .handled
                    }
                    .accessibilityLabel("Comment")
            }
            .font(Token.sans(15, 340))
    }
}
