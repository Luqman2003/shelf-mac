import ReadiumNavigator
import ReadiumShared
import UIKit

/// The view controller Readium's page lives inside.
///
/// Readium sends a custom item of the selection menu up the responder chain,
/// so something in that chain has to be an object with a method for it. The
/// host is also as wide as the page area, where the page itself may not be,
/// so it takes the clicks and swipes beside the page too.
final class ReaderHostController: UIViewController {
    let navigator: EPUBNavigatorViewController
    let swipes = PageSwipes()
    weak var coordinator: EPUBReader.Coordinator?

    /// When the page was last clicked, or Return pressed in it, by whoever
    /// is reading and not by a script.
    var clickedAt: Date?

    var pageWidth: CGFloat = 0 {
        didSet { width.constant = pageWidth }
    }

    private lazy var width = navigator.view.widthAnchor.constraint(equalToConstant: pageWidth)

    init(navigator: EPUBNavigatorViewController) {
        self.navigator = navigator
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("ReaderHostController is not loaded from a nib")
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // The system shades what scrolls under the title bar. Pages do not
        // scroll there, and the shade is drawn over them all the same.
        navigator.view.hideTopEdgeEffect()
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        addChild(navigator)
        navigator.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(navigator.view)
        NSLayoutConstraint.activate([
            navigator.view.topAnchor.constraint(equalTo: view.topAnchor),
            navigator.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            navigator.view.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            width,
        ])
        navigator.didMove(toParent: self)

        swipes.attach(to: view)
        let double = UITapGestureRecognizer(target: self, action: #selector(doubleClicked))
        double.numberOfTapsRequired = 2
        for click in [UITapGestureRecognizer(target: self, action: #selector(clicked)), double] {
            // The page still gets every click: links and selecting are its own.
            click.cancelsTouchesInView = false
            click.delegate = self
            view.addGestureRecognizer(click)
        }
    }

    /// Readium reports the clicks on its page. The rest are beside it.
    @objc private func clicked(_ click: UITapGestureRecognizer) {
        let point = click.location(in: view)
        if !navigator.view.frame.contains(point) { coordinator?.clicked(at: point) }
    }

    @objc private func doubleClicked() { coordinator?.doubleClicked() }

    override var keyCommands: [UIKeyCommand]? { [.escape] }

    /// Return follows the link the keyboard is on.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.key?.keyCode == .keyboardReturnOrEnter }) { clickedAt = Date() }
        super.pressesBegan(presses, with: event)
    }

    // MARK: The selection menu

    /// The action `commentEditingAction` names.
    @objc func shelfComment(_: Any?) {
        guard let locator = navigator.currentSelection?.locator else { return }
        coordinator?.reader.onComment(locator)
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(shelfComment(_:)) {
            return coordinator?.reader.canComment == true && navigator.currentSelection != nil
        }
        return super.canPerformAction(action, withSender: sender)
    }
}

extension ReaderHostController: UIGestureRecognizerDelegate {
    /// Alongside the web view's own: making either wait for the other would
    /// hold up every click.
    func gestureRecognizer(
        _: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer
    ) -> Bool {
        true
    }

    func gestureRecognizer(_: UIGestureRecognizer, shouldReceive _: UITouch) -> Bool {
        clickedAt = Date()
        return true
    }
}

extension UIView {
    func hideTopEdgeEffect() {
        (self as? UIScrollView)?.topEdgeEffect.isHidden = true
        subviews.forEach { $0.hideTopEdgeEffect() }
    }
}

/// The item added to the selection menu. One shared value, so the
/// coordinator recognizes it when asked whether to show it.
let commentEditingAction = EditingAction(
    title: "Comment",
    action: #selector(ReaderHostController.shelfComment(_:))
)
