import Foundation

/// The app's fixed facts: version, where feedback goes, who made it.
enum AppInfo {
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1"
    }

    static let feedbackEmail = "luqmanshibly05@gmail.com"

    /// Served from `docs/` in the shelf-server repository.
    static let privacyURL = URL(string: "https://luqman2003.github.io/shelf-server/privacy")!

    static let helpURL = URL(string: "https://luqman2003.github.io/shelf-server/")!

    /// How to run a server of your own. On the web rather than in the
    /// app, so it can change without an app update.
    static let setupURL = URL(string: "https://luqman2003.github.io/shelf-server/setup")!

    #if !APP_STORE
    /// Nil hides the button. Not in the App Store app: App Review may
    /// want tips to go through in-app purchase.
    static let koFiURL = URL(string: "https://ko-fi.com/luqmanshibly")
    #endif

    static let credits: [(role: String, name: String)] = [
        ("Design", "Octavio Badillo"),
        ("Code", "Luqman Shibly"),
    ]
}
