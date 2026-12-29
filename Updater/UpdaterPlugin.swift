import Foundation

/// What Shelf and its updater say to each other, built into both.
///
/// Sparkle is made for plain Mac apps, and a Catalyst app cannot link it.
/// So it sits in a plug-in, which Shelf loads and talks to through this.
@objc(ShelfUpdaterPlugin)
protocol UpdaterPlugin: NSObjectProtocol {
    init()
    /// Told of every stage, on the main thread: the stage, the version it
    /// is about, and how far a download is, from 0 to 1.
    var report: ((UpdateStage, String?, Double) -> Void)? { get set }
    /// Whether it looks for new versions, and downloads them, by itself.
    var isAutomatic: Bool { get set }
    func start()
    /// Looks now, and reports the answer whatever it is.
    func check()
    /// Installs the version last reported and opens Shelf again.
    func install()
}

@objc enum UpdateStage: Int {
    case idle, checking, current
    /// `available` still has to be downloaded; `ready` only needs a restart.
    case available, downloading, ready, installing
    case failed
    /// Shelf is somewhere it can't be replaced, such as Downloads.
    case misplaced
}
