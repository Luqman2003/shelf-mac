import AppKit
import Sparkle

/// Sparkle, with Shelf's sidebar in place of its windows.
///
/// A new version is downloaded quietly and goes in when Shelf quits, or at
/// once when asked. Sparkle checks that it is signed with our key and by the
/// same developer before anything is replaced.
@objc(ShelfUpdater)
final class Updater: NSObject, UpdaterPlugin {
    var report: ((UpdateStage, String?, Double) -> Void)?

    private lazy var updater = SPUUpdater(
        hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self
    )
    private var stage = UpdateStage.idle
    private var version: String?
    /// Puts in a version that is already downloaded.
    private var installNow: (() -> Void)?
    /// Sparkle's question whether to go ahead, until it is answered.
    private var answer: ((SPUUserUpdateChoice) -> Void)?
    private var expected: UInt64 = 0
    private var received: UInt64 = 0

    var isAutomatic: Bool {
        get { updater.automaticallyChecksForUpdates }
        set { updater.automaticallyChecksForUpdates = newValue }
    }

    func start() {
        do { try updater.start() } catch { NSLog("Shelf can't update itself: %@", error.localizedDescription) }
    }

    func check() {
        // Found already, and waiting to be put in.
        if installNow != nil || answer != nil { return say(stage) }
        guard updater.canCheckForUpdates else { return }
        updater.checkForUpdates()
    }

    func install() {
        if let installNow {
            say(.installing)
            installNow()
        } else if let answer {
            self.answer = nil
            say(.downloading)
            answer(.install)
        }
    }

    private func say(_ stage: UpdateStage, progress: Double = 0) {
        self.stage = stage
        report?(stage, version, progress)
    }

    private func fail(_ error: any Error) {
        installNow = nil
        answer = nil
        switch (error as NSError).code {
        case Int(SUError.runningTranslocated.rawValue), Int(SUError.runningFromDiskImageError.rawValue): say(.misplaced)
        // They were asked for an administrator's password and said no.
        case Int(SUError.installationCanceledError.rawValue): say(.idle)
        default: say(.failed)
        }
    }
}

extension Updater: SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock: @escaping () -> Void) -> Bool {
        version = item.displayVersionString
        installNow = immediateInstallationBlock
        say(.ready)
        return true
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
        // Every other failure is either shown below or was not asked about.
        if stage == .installing { fail(error) }
    }
}

extension Updater: SPUUserDriver {
    /// Never asked: Info.plist turns checking on, and Settings turns it off.
    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) { say(.checking) }

    /// Reached by asking, or when Shelf can't be replaced without an
    /// administrator's password.
    func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        version = item.displayVersionString
        answer = reply
        say(state.stage == .notDownloaded ? .available : .ready)
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}

    func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        say(.current)
        acknowledgement()
    }

    func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        fail(error)
        acknowledgement()
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        expected = 0
        received = 0
        say(.downloading)
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) { expected = expectedContentLength }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        received += length
        if expected > 0 { say(.downloading, progress: min(Double(received) / Double(expected), 1)) }
    }

    func showDownloadDidStartExtractingUpdate() { say(.downloading, progress: 1) }
    func showExtractionReceivedProgress(_ progress: Double) {}

    /// Update and restart has been clicked by now, so it goes on.
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        say(.installing)
        reply(.install)
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        say(.installing)
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) { acknowledgement() }

    func dismissUpdateInstallation() {
        answer = nil
        if [.checking, .available, .downloading].contains(stage) { say(.idle) }
    }

    func showUpdateInFocus() { say(stage) }
}
