import SwiftUI

/// What changes around the reader while it is open. Beside the body because
/// the type checker gives up on one that holds them all.
struct ReaderEvents: ViewModifier {
    let reader: BookReader

    func body(content: Content) -> some View {
        content
            .task { await reader.open() }
            // A newer palette cancels the wait for an older one, which could
            // otherwise land last and leave the bars in its colors.
            .task(id: reader.palette) { await reader.takeUpPalette() }
            .onChange(of: reader.showComments) { reader.applyHighlights() }
            .onChange(of: reader.commentMarker) { reader.applyHighlights() }
            .onChange(of: reader.pagerSettings, initial: true) { reader.setUpPager() }
            .onChange(of: reader.pager.showing) { reader.comicPageChanged() }
            .onChange(of: reader.holdsBars, initial: true) { _, holds in reader.bars.isHeld = holds }
            .onFrontChange { if !$0 { reader.store.flushPosition() } }
            // Quitting and closing the window do not close the book first.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                reader.recordQuitting()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIScene.didDisconnectNotification)) { _ in
                reader.recordClosing()
            }
            .onDisappear { reader.recordClosing() }
    }
}
