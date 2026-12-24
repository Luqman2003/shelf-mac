import SwiftUI
import UIKit

// The app's one window: how big it opens, how small it goes, and what its
// title bar holds.

extension View {
    func mainWindow() -> some View {
        // Together with `.windowResizability(.contentMinSize)`.
        frame(minWidth: MainWindow.smallestScreen.width, minHeight: MainWindow.smallestScreen.height)
            .background { MainWindowReader().ignoresSafeArea().accessibilityHidden(true) }
    }

    /// Draws the title bar's buttons for a light or a dark screen; nil
    /// follows the Mac. `preferredColorScheme` sets them only once, as the
    /// window opens.
    func titleBar(_ scheme: ColorScheme?) -> some View {
        background { TitleBarStyle(scheme: scheme).accessibilityHidden(true) }
    }
}

/// Whether the system's title bar, and the traffic lights in it, are there.
@MainActor
@Observable
final class TitleBar {
    static let shared = TitleBar()
    /// In full screen.
    fileprivate(set) var isGone = false
}

enum MainWindow {
    /// Where the window opens: as it was left, or 1200 by 820 in the middle
    /// of the display. The system remembers neither for an app that sizes
    /// its own window. Within the display, which may be a smaller one now. (`UIScreen.main` is deprecated for a scene's own screen, which a
    /// scene does not know this early.)
    private static var firstFrame: CGRect {
        let display = UIScreen.main.bounds
        var frame = UserDefaults.standard.string(forKey: frameKey).map(NSCoder.cgRect(for:)) ?? .zero
        #if DEBUG
        if let size = LaunchOptions.windowSize { frame = CGRect(origin: .zero, size: size) }
        #endif
        let isNew = frame.origin == .zero
        if frame.isEmpty { frame.size = CGSize(width: 1200, height: 820) }
        frame.size.width = min(frame.width, display.width)
        frame.size.height = min(frame.height, display.height)
        if isNew { frame.origin = CGPoint(x: display.midX - frame.width / 2, y: display.midY - frame.height / 2) }
        // One left on another display lies outside this one.
        if isNew || UIScreen.screens.count == 1 {
            frame.origin.x = min(max(frame.minX, 0), display.width - frame.width)
            frame.origin.y = min(max(frame.minY, 0), display.height - frame.height)
        }
        return frame
    }

    private static let frameKey = "window.frame"

    /// The least room for the sidebar and a screen under the title bar,
    /// which makes the window 940 by 600 at its smallest.
    fileprivate static let smallestScreen = CGSize(width: 940, height: 536)

    /// Keeps the window's frame for the next launch as it moves and resizes.
    @MainActor
    fileprivate static func remember(_ scene: UIWindowScene) -> NSKeyValueObservation {
        scene.observe(\.effectiveGeometry) { scene, _ in
            MainActor.assumeIsolated {
                let frame = scene.effectiveGeometry.systemFrame
                guard !scene.isFullScreen, !frame.isEmpty else { return }
                UserDefaults.standard.set(NSCoder.string(for: frame), forKey: frameKey)
            }
        }
    }

    @MainActor
    fileprivate static func setUp(_ scene: UIWindowScene) {
        // The title stays for Mission Control and the Window menu.
        scene.titlebar?.titleVisibility = .hidden
        // Pages run up under the title bar, with nothing drawn across them.
        scene.titlebar?.separatorStyle = .none
        // Not `defaultSize`, which on a Mac is also the largest the window
        // can be made.
        let first = UIWindowScene.GeometryPreferences.Mac()
        first.systemFrame = firstFrame
        scene.requestGeometryUpdate(first)
    }

    /// The open tab back on its first page, or that page back at its top.
    @MainActor
    static func showFirstPage() {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard let page = scene?.keyWindow?.rootViewController?.first(UITabBarController.self)?
            .selectedViewController?.first(UINavigationController.self) else { return }
        if page.viewControllers.count > 1 {
            page.popToRootViewController(animated: true)
        } else if let scroll = page.view.first(UIScrollView.self) {
            scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: true)
        }
    }

    /// Closes the window, which leaves Shelf running in the Dock.
    @MainActor
    static func close() {
        // `performClose` reaches no window from here.
        for scene in UIApplication.shared.connectedScenes where scene is UIWindowScene {
            UIApplication.shared.requestSceneSessionDestruction(scene.session, options: nil)
        }
    }
}

/// Finds the scene, which only a view in a window knows.
private struct MainWindowReader: UIViewRepresentable {
    func makeUIView(context: Context) -> SceneFinder { SceneFinder() }
    func updateUIView(_ view: SceneFinder, context: Context) {}

    final class SceneFinder: UIView {
        private var frameKeeper: NSKeyValueObservation?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard frameKeeper == nil, let scene = window?.windowScene else { return }
            MainWindow.setUp(scene)
            frameKeeper = MainWindow.remember(scene)
        }

        /// Full screen has no title bar, and what Shelf draws in it still
        /// needs the room.
        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            guard let window else { return }
            let height = window.safeAreaInsets.top
            window.rootViewController?.additionalSafeAreaInsets.top = max(0, Token.titleBar - height)
            TitleBar.shared.isGone = height == 0
        }
    }
}

private struct TitleBarStyle: UIViewRepresentable {
    let scheme: ColorScheme?

    func makeUIView(context: Context) -> StyleView { StyleView() }
    func updateUIView(_ view: StyleView, context: Context) { view.style = UIUserInterfaceStyle(scheme) }

    final class StyleView: UIView {
        var style = UIUserInterfaceStyle.unspecified {
            didSet { window?.overrideUserInterfaceStyle = style }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            window?.overrideUserInterfaceStyle = style
        }
    }
}

private extension UIViewController {
    /// This controller or the nearest one of a kind inside it.
    func first<Kind: UIViewController>(_ kind: Kind.Type) -> Kind? {
        self as? Kind ?? children.lazy.compactMap { $0.first(kind) }.first
    }
}

private extension UIView {
    func first<Kind: UIView>(_ kind: Kind.Type) -> Kind? {
        self as? Kind ?? subviews.lazy.compactMap { $0.first(kind) }.first
    }
}
