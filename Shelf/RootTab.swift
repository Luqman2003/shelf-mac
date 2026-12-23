import SwiftUI

/// The app's five tabs, in the order of the sidebar.
enum RootTab: String, CaseIterable {
    case library, discover, groups, settings, profile

    static let key = "root.tab"

    var title: String { rawValue.capitalized }

    var systemImage: String {
        switch self {
        case .library: "books.vertical"
        case .discover: "safari"
        case .groups: "person.2"
        case .settings: "slider.horizontal.3"
        case .profile: "person"
        }
    }

    /// ⌘1 to ⌘5. A tab keeps its number when Groups is off.
    var key: KeyEquivalent {
        switch self {
        case .library: "1"
        case .discover: "2"
        case .groups: "3"
        case .settings: "4"
        case .profile: "5"
        }
    }
}

extension View {
    /// The menu commands that work from every screen outside the reader.
    func rootMenuCommands(
        selection: Binding<RootTab>,
        settingsPath: Binding<[SettingsRoute]>,
        showsGroups: Bool
    ) -> some View {
        modifier(RootMenuCommands(selection: selection, settingsPath: settingsPath, showsGroups: showsGroups))
    }
}

private struct RootMenuCommands: ViewModifier {
    @Binding var selection: RootTab
    @Binding var settingsPath: [SettingsRoute]
    let showsGroups: Bool

    func body(content: Content) -> some View {
        content
            .menuCommand(.tab(.library)) { selection = .library }
            .menuCommand(.tab(.discover)) { selection = .discover }
            .menuCommand(.tab(.groups), isEnabled: showsGroups) { selection = .groups }
            .menuCommand(.tab(.settings)) { selection = .settings }
            .menuCommand(.tab(.profile)) { selection = .profile }
            .menuCommand(.settings) { selection = .settings }
            .menuCommand(.about) { openSettings(at: .about) }
            .menuCommand(.help) { openSettings(at: .help) }
            .menuCommand(.close) { MainWindow.close() }
    }

    private func openSettings(at page: SettingsRoute) {
        selection = .settings
        settingsPath = [page]
    }
}
