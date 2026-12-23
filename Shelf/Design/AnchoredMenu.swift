import SwiftUI

// A group's menus: a tile's, and the host's "…" on a group book. The same
// card as a dropdown, but each row leads with its icon on a tile, and the
// card stays up while you pick between settings.

/// One row of an `anchoredMenu`.
struct AnchoredMenuRow: View {
    let title: String
    var detail: String?
    /// An SF Symbol, or one of the design's line icons.
    let icon: String
    var destructive = false
    /// The one chosen, for rows that pick between settings.
    var on = false
    let action: () -> Void

    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Glyph(name: icon, size: 16, symbolSize: 13, weight: .medium)
                    .foregroundStyle(destructive ? Token.remove : Token.text)
                    .frame(width: 28, height: 28)
                    .background(destructive ? Token.remove.opacity(0.1) : Token.fill, in: RoundedRectangle(cornerRadius: Token.Radius.md))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(Token.sans(15, 480))
                        .foregroundStyle(destructive ? Token.remove : Token.text)
                    if let detail {
                        Text(detail)
                            .font(Token.sans(12, 340))
                            .foregroundStyle(Token.textMuted)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                if on {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Token.accent)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: detail == nil ? DropdownCenter.rowHeight : DropdownCenter.tallRowHeight)
            .background(isHovered || isFocused ? Token.hover : .clear, in: RoundedRectangle(cornerRadius: Token.Radius.sm))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }
}

extension View {
    /// Shows `menu` under `anchor`, a frame in the window, while
    /// `isPresented`: the button that opened it, or for a right-click an
    /// empty frame where the pointer is. `@Environment(\.closeCard)` closes
    /// it from inside.
    func anchoredMenu<Menu: View>(
        isPresented: Binding<Bool>,
        anchor: CGRect,
        width: CGFloat,
        @ViewBuilder menu: @escaping () -> Menu
    ) -> some View {
        clearCover(isPresented: isPresented) { done in
            AnchoredMenuLayer(anchor: anchor, width: width, done: done, menu: menu)
        }
    }
}

private struct AnchoredMenuLayer<Menu: View>: View {
    let anchor: CGRect
    let width: CGFloat
    let done: () -> Void
    @ViewBuilder let menu: Menu

    @State private var isShown = false
    @State private var isClosing = false
    @State private var height: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let place = DropdownPlacement(opener: anchor, page: proxy.size)
                .frame(for: CGSize(width: width, height: height))
            ZStack(alignment: .topLeading) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { close(then: nil) }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) { menu }
                    .padding(6)
                    .frame(width: width)
                    .floatingCard()
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                    .scaleEffect(isShown || reduceMotion ? 1 : 0.98)
                    .opacity(isShown ? 1 : 0)
                    .offset(x: place.minX, y: place.minY)
                    .environment(\.closeCard, CloseCard { close(then: $0) })
                    .accessibilityAddTraits(.isModal)
            }
        }
        // The anchor is measured from the corner of the window.
        .ignoresSafeArea()
        .onEscape { close(then: nil) }
        .menuLayer()
        .onAppear { withAnimation(.easeOut(duration: 0.18)) { isShown = true } }
    }

    private func close(then action: (() -> Void)?) {
        guard !isClosing else { return }
        isClosing = true
        withAnimation(.easeIn(duration: 0.1)) {
            isShown = false
        } completion: {
            done()
            action?()
        }
    }
}
