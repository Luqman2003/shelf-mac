import Foundation

/// What Shelf and its Dock plug-in say to each other, built into both.
///
/// The plug-in runs in the Dock's own process, which may not read Shelf's
/// settings. So Shelf says which icon is chosen, and the plug-in remembers.
enum DockIconMessage {
    /// Shelf to the plug-in, with the icon's file name: "teal-dark".
    static func chosen(_ app: String) -> Notification.Name { .init(app + ".dockIcon.chosen") }
    /// The plug-in to Shelf, when it has just been loaded.
    static func wanted(_ app: String) -> Notification.Name { .init(app + ".dockIcon.wanted") }

    /// The file name of the app's own icon.
    static let standard = "purple-light"

    /// The picture for a file name, or nil when it is not one. Any app can
    /// send these messages, so what arrives is not trusted.
    static func picture(_ file: String) -> String? {
        guard file.count < 40, !file.isEmpty, file.allSatisfy({ $0 == "-" || ("a" ... "z").contains($0) }) else { return nil }
        return "IconPreview-" + file
    }

    /// Where the tile sits in a square this wide. Apple's icon grid: 824
    /// points of 1024.
    static func tile(in side: CGFloat) -> CGRect {
        CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: side * 100 / 1024, dy: side * 100 / 1024)
    }

    /// The corner's radius over the tile's side.
    static let corner: CGFloat = 0.2237
}
