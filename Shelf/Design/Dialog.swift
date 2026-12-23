import SwiftUI

// The Final's dialog: a white card in the middle of the screen over a
// dimmed page, its words centred, its buttons side by side or one under
// the other. "Remove home-nas?", "Suggest to a group", "Leave the group?".

extension View {
    /// Shows `dialog` in the design's centred card while `isPresented`.
    /// Inside it, `DialogButtons` and `@Environment(\.closeCard)`
    /// fade the card out before acting.
    func shelfDialog<Dialog: View>(isPresented: Binding<Bool>, @ViewBuilder dialog: @escaping () -> Dialog) -> some View {
        modifier(DialogPresenter(isPresented: isPresented, dialog: dialog))
    }

    /// The same, for a dialog about one thing: shown while `item` is set.
    func shelfDialog<Item, Dialog: View>(item: Binding<Item?>, @ViewBuilder dialog: @escaping (Item) -> Dialog) -> some View {
        let shown = Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
        return shelfDialog(isPresented: shown) {
            if let value = item.wrappedValue { dialog(value) }
        }
    }

    /// For a question that can arrive at any moment, such as from a
    /// link. A cover presented while another is up (the reader) never
    /// shows but still takes every tap, so this one is drawn in the page,
    /// once nothing covers it.
    func dialogOverlay<Item: Identifiable, Dialog: View>(item: Binding<Item?>, @ViewBuilder dialog: @escaping (Item) -> Dialog) -> some View {
        modifier(DialogOverlay(item: item, dialog: dialog))
    }

    /// A question with two answers: Cancel, and the thing to do.
    func confirmDialog(
        _ title: String,
        message: String? = nil,
        confirm: String,
        destructive: Bool = true,
        isPresented: Binding<Bool>,
        action: @escaping () -> Void
    ) -> some View {
        shelfDialog(isPresented: isPresented) {
            DialogText(title: title, message: message)
            DialogButtons(confirm: confirm, destructive: destructive, action: action)
        }
    }

    /// Says what went wrong, while `message` is set.
    func messageDialog(_ title: String, message: Binding<String?>) -> some View {
        shelfDialog(item: message) { text in
            DialogText(title: title, message: text)
            DismissButton()
        }
    }
}

/// Asks for a name, starting from the one it has. `action` gets it without
/// the spaces around it, and never empty.
struct NameDialog: View {
    let title: String
    var message: String?
    let name: String
    let prompt: String
    let confirm: String
    let action: (String) -> Void

    @State private var text: String
    @FocusState private var isFocused: Bool
    @Environment(\.closeCard) private var closeCard

    init(title: String, message: String? = nil, name: String = "", prompt: String, confirm: String, action: @escaping (String) -> Void) {
        self.title = title
        self.message = message
        self.name = name
        self.prompt = prompt
        self.confirm = confirm
        self.action = action
        _text = State(initialValue: name)
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isNew: Bool { !trimmed.isEmpty && trimmed != name }

    var body: some View {
        DialogText(title: title, message: message)
        TextField(prompt, text: $text, prompt: .prompt(prompt))
            .textFieldStyle(.plain)
            .font(Token.sans(16, 340))
            .foregroundStyle(Token.text)
            .focused($isFocused)
            .focusEffectDisabled()
            .padding(.horizontal, 14)
            .frame(height: Token.touchTarget)
            .fieldBackground()
            .onAppear { isFocused = true }
            .cardHoldsInput(text != name)
            .onSubmit {
                if isNew { closeCard { action(trimmed) } }
            }
        DialogButtons(confirm: confirm, enabled: isNew) { action(trimmed) }
    }
}

/// The only button of a dialog that asks nothing.
private struct DismissButton: View {
    @Environment(\.closeCard) private var closeCard

    var body: some View {
        Button("OK") { closeCard() }
            .buttonStyle(.shelf(.secondary))
            .keyboardShortcut(.defaultAction)
    }
}

/// A dialog's title and the line under it.
struct DialogText: View {
    let title: String
    var message: String?

    var body: some View {
        VStack(spacing: 16) {
            Text(title)
                .textStyle(.sheetTitle)
                .foregroundStyle(Token.text)
            if let message {
                Text(message)
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}

/// Cancel and the answer, side by side: the wash and the accent, or the
/// pink when the answer removes something. Return gives the answer, unless
/// it removes something: that takes a click.
struct DialogButtons: View {
    var cancel = "Cancel"
    let confirm: String
    var destructive = false
    var enabled = true
    let action: () -> Void

    @Environment(\.closeCard) private var closeCard

    var body: some View {
        HStack(spacing: 12) {
            Button(cancel) { closeCard() }
                .buttonStyle(.shelf(.secondary))
            Button(confirm) { closeCard(then: action) }
                .buttonStyle(.shelf(destructive ? .destructive : .primary))
                .disabled(!enabled)
                .keyboardShortcut(destructive ? nil : .defaultAction)
        }
    }
}

private struct DialogPresenter<Dialog: View>: ViewModifier {
    @Binding var isPresented: Bool
    @ViewBuilder var dialog: () -> Dialog

    func body(content: Content) -> some View {
        content.clearCover(isPresented: $isPresented) { done in
            DialogCard(onClose: done) { dialog() }
        }
    }
}

private struct DialogOverlay<Item: Identifiable, Dialog: View>: ViewModifier {
    @Binding var item: Item?
    @ViewBuilder var dialog: (Item) -> Dialog

    /// What is asked now. Under a cover, Return would answer it unseen.
    @State private var asked: Item.ID?

    func body(content: Content) -> some View {
        let isCovered = MenuAnswers.shared.frontLayer > 0
        content
            .overlay {
                if let item, item.id == asked {
                    DialogCard(onClose: { self.item = nil }) { dialog(item) }
                        .id(item.id)
                }
            }
            .onChange(of: item?.id, initial: true) { _, id in
                if !isCovered { asked = id }
            }
            .onChange(of: isCovered) { _, isCovered in
                if !isCovered { asked = item?.id }
            }
    }
}

private struct DialogCard<Content: View>: View {
    let onClose: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        CardLayer(width: Token.Width.dialog, radius: Token.menuRadius, onClose: onClose) {
            VStack(spacing: 16) { content }
                .padding(.top, 28)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
        }
    }
}
