import SwiftUI

extension View {
    /// Liquid Glass, for the few controls that float over a page: the
    /// system's own, with nothing drawn on top. Give neighbors one
    /// `GlassEffectContainer`.
    ///
    /// E-reader has no blur to show, so there it is a solid shape with an
    /// outline. Over a book's page, set `colorScheme` to the page's, so the
    /// glass matches the page and not the app.
    func shelfGlass(in shape: some InsettableShape) -> some View {
        modifier(ShelfGlass(shape: shape))
    }
}

private struct ShelfGlass<Outline: InsettableShape>: ViewModifier {
    let shape: Outline

    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        if Theme.current == .eReader {
            content
                .background(Token.background, in: shape)
                .overlay {
                    shape.strokeBorder(contrast == .increased ? Token.textMuted : Token.rule, lineWidth: Token.hairline)
                }
        } else {
            content.glassEffect(.regular.interactive(), in: shape)
        }
    }
}
