import AppKit

/// Keeps the chosen icon in the Dock while Shelf is not running.
///
/// An app can only change its Dock icon while it runs. For the rest, the
/// Dock loads this from inside the app (`NSDockTilePlugIn` in Info.plist)
/// for as long as Shelf has a place in it.
@objc(ShelfDockTile)
final class ShelfDockTile: NSObject, NSDockTilePlugIn {
    private static let key = "icon"

    private var dockTile: NSDockTile?
    /// Shelf itself, which holds the pictures.
    private let app = Bundle(url: Bundle(for: ShelfDockTile.self).bundleURL
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent())
    private lazy var memory = app?.bundleIdentifier.flatMap { UserDefaults(suiteName: $0 + ".docktile") }

    /// Nil when Shelf leaves the Dock.
    func setDockTile(_ dockTile: NSDockTile?) {
        self.dockTile = dockTile
        let center = DistributedNotificationCenter.default()
        center.removeObserver(self)
        guard dockTile != nil, let id = app?.bundleIdentifier else { return }
        draw(memory?.string(forKey: Self.key))
        center.addObserver(
            self, selector: #selector(chosen), name: DockIconMessage.chosen(id), object: nil,
            suspensionBehavior: .deliverImmediately
        )
        // Shelf may have said it before this was loaded.
        center.postNotificationName(DockIconMessage.wanted(id), object: nil, userInfo: nil, deliverImmediately: true)
    }

    @objc private func chosen(_ message: Notification) {
        guard let file = message.object as? String, let name = DockIconMessage.picture(file),
              app?.image(forResource: name) != nil
        else { return }
        memory?.set(file, forKey: Self.key)
        draw(file)
    }

    private func draw(_ file: String?) {
        guard let dockTile else { return }
        // No view of its own leaves the app's own icon.
        dockTile.contentView = file.flatMap(icon).map(NSImageView.init(image:))
        dockTile.display()
    }

    private func icon(_ file: String) -> NSImage? {
        guard file != DockIconMessage.standard, let name = DockIconMessage.picture(file),
              let picture = app?.image(forResource: name)
        else { return nil }
        return NSImage(size: NSSize(width: 512, height: 512), flipped: false) { square in
            let tile = DockIconMessage.tile(in: square.width)
            let radius = tile.width * DockIconMessage.corner
            NSBezierPath(roundedRect: tile, xRadius: radius, yRadius: radius).addClip()
            picture.draw(in: tile)
            return true
        }
    }
}
