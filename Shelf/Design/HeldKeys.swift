import SwiftUI

/// A plain key that does something while nothing is being typed.
struct HeldKey {
    let input: String
    var modifiers: UIKeyModifierFlags = []
    let run: () -> Void
}

/// Holds the keyboard for whatever is in front: the open book, or a card or
/// viewer over it. A window with no first responder sends its keys nowhere,
/// so a book just opened would not turn until its page was clicked.
///
/// A text field being typed in is left alone, and the keys come back here
/// when it is done. These are not SwiftUI shortcuts because the system moves
/// its focus ring with the arrows before a shortcut hears of them.
struct HeldKeys: View {
    /// False while something else in this layer needs the keys: a focused
    /// button, or a card with keys of its own.
    var isActive = true
    let keys: [HeldKey]

    @Environment(\.menuLayer) private var layer

    var body: some View {
        KeyHolder(isActive: isActive && MenuAnswers.shared.isInFront(layer), keys: keys)
            .accessibilityHidden(true)
    }
}

private struct KeyHolder: UIViewRepresentable {
    let isActive: Bool
    let keys: [HeldKey]

    func makeUIView(context: Context) -> KeyView { KeyView() }

    /// Runs with every change to the view around it, so the keys come back
    /// after a click has given them to a book's page.
    func updateUIView(_ view: KeyView, context: Context) {
        view.keys = keys
        view.isActive = isActive
        view.hold()
    }
}

private final class KeyView: UIView {
    var isActive = false
    var keys: [HeldKey] = []

    /// One of these has gone, and the keyboard with it.
    private static let left = Notification.Name("HeldKeys.left")

    init() {
        super.init(frame: .zero)
        for name in [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification, Self.left] {
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardFreed), name: name, object: nil)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("KeyView is not loaded from a nib")
    }

    override var canBecomeFirstResponder: Bool { true }

    override var keyCommands: [UIKeyCommand]? {
        guard isActive else { return [.escape] }
        return [.escape] + keys.map { key in
            let command = UIKeyCommand(input: key.input, modifierFlags: key.modifiers, action: #selector(press))
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { NotificationCenter.default.post(name: Self.left, object: nil) } else { hold() }
    }

    func hold() {
        guard isActive, window != nil, !isFirstResponder, !isTakenBeside else { return }
        becomeFirstResponder()
    }

    /// Whether something beside this needs the keyboard more: a field being
    /// typed in, or anything at all when there are no keys to hear here. What
    /// a cover lies over does not count: the cover should have the keyboard.
    private var isTakenBeside: Bool {
        guard let view = UIResponder.first as? UIView,
              view is UITextField || view is UITextView || keys.isEmpty
        else { return false }
        var responder: UIResponder? = self
        while let next = responder, !(next is UIViewController) { responder = next.next }
        return (responder as? UIViewController).map { view.isDescendant(of: $0.view) } ?? false
    }

    /// A moment later, because a field says so before it gives it up.
    @objc private func keyboardFreed() {
        DispatchQueue.main.async { [weak self] in self?.hold() }
    }

    @objc private func press(_ command: UIKeyCommand) {
        keys.first { $0.input == command.input && $0.modifiers == command.modifierFlags }?.run()
    }
}

extension UIKeyCommand {
    /// Esc, for a view that has the keyboard to hear before the cover it is
    /// in does: a cover may answer Esc by closing, whatever is open in it.
    static var escape: UIKeyCommand {
        let command = UIKeyCommand(input: inputEscape, modifierFlags: [], action: #selector(UIResponder.answerEscape))
        command.wantsPriorityOverSystemBehavior = true
        return command
    }
}

private extension UIResponder {
    @objc func answerEscape() { MenuAnswers.shared.answer(to: .escape)?.run() }
}

private extension UIResponder {
    private weak static var found: UIResponder?

    /// Whatever has the keyboard. UIKit only says by sending it an action.
    static var first: UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(answerAsFirst), to: nil, from: nil, for: nil)
        return found
    }

    @objc private func answerAsFirst() { UIResponder.found = self }
}
