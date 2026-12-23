import SwiftUI

// A sheet: a card in the middle of the window for one short task, its name
// at the top, its button at the foot, and what is between them scrolling
// when the window is too short for it.

extension View {
    /// Shows `sheet` (a `SheetPage`) while `isPresented`. In place of
    /// `.sheet`, which the system draws in its own style.
    func shelfSheet<Sheet: View>(isPresented: Binding<Bool>, @ViewBuilder sheet: @escaping () -> Sheet) -> some View {
        clearCover(isPresented: isPresented) { done in
            CardLayer(width: Token.Width.flow, radius: Token.sheetRadius, onClose: done, content: sheet)
        }
    }

    /// The same, for a sheet about one thing: shown while `item` is set.
    func shelfSheet<Item, Sheet: View>(item: Binding<Item?>, @ViewBuilder sheet: @escaping (Item) -> Sheet) -> some View {
        let shown = Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
        return shelfSheet(isPresented: shown) {
            if let value = item.wrappedValue { sheet(value) }
        }
    }
}

/// What is in a sheet. `@Environment(\.closeCard)` closes it; so do its ×,
/// Esc and a click outside, the last two only until `.cardHoldsInput(true)`.
struct SheetPage<Content: View, Foot: View>: View {
    var eyebrow: String?
    let title: String
    @ViewBuilder var content: Content
    /// The sheet's button, which stays put while the rest scrolls.
    @ViewBuilder var foot: Foot

    @Environment(\.closeCard) private var closeCard
    /// How tall the content is, so that the card is no taller.
    @State private var contentHeight: CGFloat?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 20) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Token.Space.lg)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: contentHeight)
            if Foot.self != EmptyView.self {
                VStack(spacing: 14) { foot }
                    .padding(.horizontal, Token.Space.lg)
            }
        }
        .padding(.vertical, Token.Space.lg)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                if let eyebrow { SectionLabel(eyebrow) }
                Text(title)
                    .textStyle(.sheetTitle)
                    .foregroundStyle(Token.text)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            CloseButton { closeCard() }
        }
        .padding(.horizontal, Token.Space.lg)
    }
}

extension SheetPage where Foot == EmptyView {
    init(eyebrow: String? = nil, title: String, @ViewBuilder content: () -> Content) {
        self.init(eyebrow: eyebrow, title: title, content: content, foot: { EmptyView() })
    }
}

/// The × in the corner of a card or a panel.
struct CloseButton: View {
    var help = "Close"
    /// A book's page has its own colors, whatever the app's theme.
    var ink = Token.textMuted
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(ink)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.icon)
        .help(help)
        .accessibilityLabel(help)
    }
}
