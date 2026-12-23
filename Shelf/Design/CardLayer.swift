import SwiftUI

// A card over the whole app: a dialog or a sheet. Both are drawn here, not
// by the system, whose alerts and sheets are glass and set in its own font.
// The card is presented over everything, the sidebar included, by a cover
// with a clear background, put up without the cover's slide so that only
// the card's own fade shows.

/// Closes the dialog, sheet or menu this is inside, fading it out first, then
/// runs what was asked for (if anything) once it is gone: another card can
/// only go up when this one is down.
struct CloseCard {
    var close: (_ then: (() -> Void)?) -> Void = { $0?() }

    func callAsFunction(then action: (() -> Void)? = nil) { close(action) }
}

extension EnvironmentValues {
    @Entry var closeCard = CloseCard()
}

extension View {
    /// Keeps the card this is in open on Esc and on a click outside it,
    /// because something typed or chosen in it would be lost.
    func cardHoldsInput(_ holds: Bool) -> some View {
        preference(key: CardHoldsInput.self, value: holds)
    }
}

private struct CardHoldsInput: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

struct CardLayer<Content: View>: View {
    let width: CGFloat
    let radius: CGFloat
    /// Called once the card has faded away. Whoever shows it removes it.
    let onClose: () -> Void
    @ViewBuilder var content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false
    @State private var isClosing = false
    @State private var holdsInput = false

    var body: some View {
        ZStack {
            Token.scrim
                .opacity(isShown ? 1 : 0)
                .ignoresSafeArea()
                .onTapGesture(perform: closeIfNothingIsLost)
                .accessibilityHidden(true)
            if isShown {
                content
                    .frame(width: width)
                    .floatingCard(radius: radius)
                    .padding(Token.Space.xl)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
                    .environment(\.closeCard, CloseCard { close(then: $0) })
                    .accessibilityAddTraits(.isModal)
            }
        }
        .onPreferenceChange(CardHoldsInput.self) { holdsInput = $0 }
        .onEscape(perform: closeIfNothingIsLost)
        .menuLayer()
        .onAppear { withAnimation(.easeOut(duration: 0.18)) { isShown = true } }
    }

    private func closeIfNothingIsLost() {
        if !holdsInput { close(then: nil) }
    }

    private func close(then action: (() -> Void)?) {
        guard !isClosing else { return }
        isClosing = true
        withAnimation(.easeIn(duration: 0.14)) {
            isShown = false
        } completion: {
            onClose()
            action?()
        }
    }
}

extension View {
    /// Runs `action` on Esc, wherever the focus is, while nothing covers
    /// this view.
    func onEscape(perform action: @escaping () -> Void) -> some View {
        // Esc goes to whatever has the keyboard, so something here must.
        background { HeldKeys(keys: []) }
            .menuCommand(.escape, perform: action)
            .accessibilityAction(.escape, action)
    }

    /// Hears Esc for the whole app. There is one of these, at the root,
    /// because SwiftUI keeps one Esc shortcut for a window and everything
    /// over it: a second, once removed, would take the first with it.
    func hearsEscape() -> some View {
        background {
            Button("Close") { MenuAnswers.shared.answer(to: .escape)?.run() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .allowsHitTesting(false)
                .focusable(false)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Presenting

extension View {
    /// Lays `overlay` over everything, the sidebar included, while
    /// `isPresented`: a full-screen cover with a clear background, put
    /// up and taken down without the cover's slide, so only the
    /// overlay's own animation shows. The overlay animates itself out,
    /// then calls the `done` it is given.
    func clearCover<Overlay: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder overlay: @escaping (_ done: @escaping () -> Void) -> Overlay
    ) -> some View {
        modifier(ClearCover(isPresented: isPresented, overlay: overlay))
    }
}

private struct ClearCover<Overlay: View>: ViewModifier {
    @Binding var isPresented: Bool
    let overlay: (_ done: @escaping () -> Void) -> Overlay

    /// The cover itself, which is put up and taken down without
    /// animation; what is in it animates.
    @State private var covering = false

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented, initial: true) { _, on in
                guard on != covering else { return }
                withoutAnimation { covering = on }
            }
            // Taken down another way (`dismiss()` from inside): say so,
            // or the next `isPresented = true` would change nothing.
            .onChange(of: covering) { _, on in
                if !on, isPresented { isPresented = false }
            }
            .cover(isPresented: $covering) {
                overlay {
                    withoutAnimation {
                        covering = false
                        isPresented = false
                    }
                }
                .presentationBackground(.clear)
                // Or the system closes it on Esc, when a field had the
                // keyboard before, without asking whether it may.
                .interactiveDismissDisabled()
            }
    }

    private func withoutAnimation(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }
}
