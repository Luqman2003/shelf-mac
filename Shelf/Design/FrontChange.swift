import SwiftUI

extension View {
    /// Runs `action` when Shelf comes to the front, and when another app
    /// takes its place. AppKit says so; `scenePhase` stays active for as
    /// long as the window is open.
    func onFrontChange(_ action: @escaping (_ isFront: Bool) -> Void) -> some View {
        let center = NotificationCenter.default
        return onReceive(center.publisher(for: .init("NSApplicationDidBecomeActiveNotification"))) { _ in action(true) }
            .onReceive(center.publisher(for: .init("NSApplicationDidResignActiveNotification"))) { _ in action(false) }
    }
}
