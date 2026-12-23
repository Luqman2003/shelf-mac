import SwiftUI

/// Whether a page's search field has scrolled away. An object of its own,
/// so that only the floating buttons are redrawn as it does.
@Observable
final class SearchChrome {
    var barHidden = false
}

extension View {
    /// Marks the search field whose place the floating buttons take.
    func hidesIntoFloatingSearch(_ chrome: SearchChrome) -> some View {
        // Not `onScrollVisibilityChange`: coming back from another tab, it
        // says the field has gone and then that it is back, and the
        // floating buttons flashed in the corner.
        onGeometryChange(for: Bool.self) { field in
            field.frame(in: .scrollView).maxY < field.size.height * 0.1
        } action: { isHidden in
            chrome.barHidden = isHidden
        }
    }
}

/// Search and filter in the page's top corner once its own have scrolled
/// away. One glass container, so the two run together like drops of
/// glass as they fold away into the right edge, and come apart again as
/// they open out.
///
/// Its own view, because it reads `barHidden`: read in the Library's body,
/// every book on the shelf was gone through again as the buttons came in,
/// and the scroll stopped dead for it.
struct FloatingSearch<Filter: View>: View {
    let chrome: SearchChrome
    /// Brings the page's own search field back and puts the cursor in it.
    let search: () -> Void
    @ViewBuilder let filter: Filter

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                // Search tucks in under Filter as it folds.
                folding(tuck: Token.touchTarget + 8) {
                    RoundButton(
                        systemImage: "magnifyingglass", label: "Search", style: .glass,
                        size: Token.touchTarget, shortcut: "⌘F", action: search
                    )
                }
                folding { filter }
            }
        }
        // Faded here as well as on each button: the container draws the
        // glass itself, so a button's own opacity left two little glass
        // circles stacked in the corner while the search field was still
        // on screen.
        .opacity(chrome.barHidden ? 1 : 0)
        .animation(.snappy(duration: 0.38), value: chrome.barHidden)
        .frame(maxWidth: Token.Width.page, alignment: .trailing)
        .padding(.horizontal, Token.pageGutter)
        .padding(.top, 12)
    }

    /// Shrunk into the right edge and faded while the page's own field is
    /// on screen. `tuck` is how far right it slides, to sit under the button
    /// beside it.
    ///
    /// Hidden, not removed: the sort card hangs from its button's anchor.
    /// Choosing a tag can shorten the page until the search field is back
    /// on screen, and removing the button then would take the open card
    /// with it.
    private func folding(tuck: CGFloat = 0, @ViewBuilder button: () -> some View) -> some View {
        button()
            .scaleEffect(chrome.barHidden ? 1 : 0.2, anchor: .trailing)
            .offset(x: chrome.barHidden ? 0 : tuck)
            .opacity(chrome.barHidden ? 1 : 0)
            .allowsHitTesting(chrome.barHidden)
            // Or Tab would stop on a button nobody can see.
            .disabled(!chrome.barHidden)
            .accessibilityHidden(!chrome.barHidden)
    }
}
