import SwiftUI

// The canvas behind every screen and sheet: the theme's own colour, edge
// to edge. The design draws it flat (white on Light), so this is one
// colour and nothing else; it lives in one place so a theme can change
// it everywhere at once.

extension View {
    /// The canvas behind this screen, under the safe areas too.
    func screenBackground() -> some View {
        background {
            Token.background
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
    }
}
