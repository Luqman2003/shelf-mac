import Foundation

/// New versions of Shelf itself, from its GitHub releases.
///
/// Only the signed release updates: a copy you build yourself has no
/// updater in it, and the App Store has its own.
@MainActor
@Observable
final class AppUpdater {
    static let shared = AppUpdater()

    private(set) var stage = UpdateStage.idle
    /// The new version, "1.3".
    private(set) var version: String?
    /// How much of it has been downloaded, from 0 to 1.
    private(set) var progress = 0.0
    /// The answer to Check for Updates has not been shown yet.
    var isAsked = false

    @ObservationIgnored private let plugin: (any UpdaterPlugin)?

    private init() {
        plugin = Self.load()
        plugin?.report = { [weak self] stage, version, progress in
            MainActor.assumeIsolated { self?.take(stage, version, progress) }
        }
        #if DEBUG
        // `-update ready` and the rest, to look at the notice.
        let stages: [String: UpdateStage] = ["available": .available, "downloading": .downloading, "ready": .ready, "installing": .installing, "failed": .failed]
        if let shown = LaunchOptions.value("update").flatMap({ stages[$0] }) { take(shown, "1.3", 0.4) }
        #endif
    }

    private static func load() -> (any UpdaterPlugin)? {
        guard let url = Bundle.main.builtInPlugInsURL?.appendingPathComponent("Updater.plugin"),
              let bundle = Bundle(url: url), bundle.load(),
              let type = bundle.principalClass as? any UpdaterPlugin.Type
        else { return nil }
        return type.init()
    }

    /// Whether this copy of Shelf can update itself at all.
    var isAvailable: Bool { plugin != nil }

    var isAutomatic: Bool {
        get {
            access(keyPath: \.isAutomatic)
            return plugin?.isAutomatic ?? false
        }
        set { withMutation(keyPath: \.isAutomatic) { plugin?.isAutomatic = newValue } }
    }

    func start() { plugin?.start() }

    func check() {
        isAsked = true
        plugin?.check()
    }

    /// Update and restart. Also Try again, once it has failed.
    func install() {
        if stage == .failed { check() } else { plugin?.install() }
    }

    private func take(_ stage: UpdateStage, _ version: String?, _ progress: Double) {
        self.stage = stage
        self.version = version
        self.progress = progress
    }

    /// Whether the sidebar has something to show.
    var hasNotice: Bool {
        switch stage {
        case .available, .downloading, .ready, .installing: true
        // Unasked, a failed check is tried again tomorrow without a word.
        case .failed: version != nil
        case .idle, .checking, .current, .misplaced: false
        }
    }
}
