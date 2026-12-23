import SwiftUI

// The menu bar. The menus are fixed; what each item does is up to the
// screen in front. A screen answers the commands that apply to it:
//
//     .menuCommand(.refresh) { Task { await reload() } }
//     .menuCommand(.commentOnSelection, isEnabled: hasSelection) { comment() }
//
// A command nobody on screen answers is disabled. Anything that covers the
// app (the reader, a sheet, a dialog) is a `.menuLayer()`: while it is up,
// only what is inside it answers.

// MARK: - Commands

/// Everything in the menu bar that a screen can answer.
enum MenuCommand: Hashable {
    case about, settings, help
    case addBooks, close
    case find
    case tab(RootTab), sidebar
    case back, refresh
    case biggerText, smallerText, actualSize
    case nextPage, previousPage, nextChapter, previousChapter
    case chapters, readingOptions
    case comments, commentOnSelection, nextComment, previousComment
    case markFinished
    /// Esc. Not in the menus, but answered the same way, by what is in front.
    case escape

    var title: String {
        switch self {
        case .about: "About Shelf"
        case .settings: "Settings…"
        case .help: "Shelf Help"
        case .addBooks: "Add Books…"
        case .close: "Close Window"
        case .find: "Find"
        case let .tab(tab): tab.title
        case .sidebar: "Hide Sidebar"
        case .back: "Back"
        case .refresh: "Refresh"
        case .biggerText: "Bigger Text"
        case .smallerText: "Smaller Text"
        case .actualSize: "Actual Size"
        case .nextPage: "Next Page"
        case .previousPage: "Previous Page"
        case .nextChapter: "Next Chapter"
        case .previousChapter: "Previous Chapter"
        case .chapters: "Chapters"
        case .readingOptions: "Reading Options"
        case .comments: "Comments"
        case .commentOnSelection: "Comment on Selection"
        case .nextComment: "Next Comment"
        case .previousComment: "Previous Comment"
        case .markFinished: "Mark as Finished"
        case .escape: "Close"
        }
    }

    /// Pages turn on plain arrows and Space, which the reader reads itself:
    /// as menu shortcuts they would be taken from a text field.
    var shortcut: KeyboardShortcut? {
        switch self {
        case .about, .help, .nextPage, .previousPage, .markFinished: nil
        case .escape: .cancelAction
        case .settings: KeyboardShortcut(",")
        case .addBooks: KeyboardShortcut("o")
        case .close: KeyboardShortcut("w")
        case .find: KeyboardShortcut("f")
        case let .tab(tab): KeyboardShortcut(tab.key)
        case .sidebar: KeyboardShortcut("s", modifiers: [.command, .control])
        case .back: KeyboardShortcut("[")
        case .refresh: KeyboardShortcut("r")
        case .biggerText: KeyboardShortcut("+")
        case .smallerText: KeyboardShortcut("-")
        case .actualSize: KeyboardShortcut("0")
        case .nextChapter: KeyboardShortcut(.rightArrow, modifiers: [.command, .option])
        case .previousChapter: KeyboardShortcut(.leftArrow, modifiers: [.command, .option])
        case .chapters: KeyboardShortcut("t", modifiers: [.command, .option])
        case .readingOptions: KeyboardShortcut("o", modifiers: [.command, .option])
        case .comments: KeyboardShortcut("c", modifiers: [.command, .option])
        case .commentOnSelection: KeyboardShortcut("m", modifiers: [.command, .shift])
        case .nextComment: KeyboardShortcut(.downArrow, modifiers: [.command, .option])
        case .previousComment: KeyboardShortcut(.upArrow, modifiers: [.command, .option])
        }
    }
}

// MARK: - The menus

struct ShelfCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .appInfo) { MenuItem(.about) }
        CommandGroup(replacing: .appSettings) { MenuItem(.settings) }
        // Not in `.newItem`, which `MenuDelegate` takes out.
        CommandGroup(replacing: .saveItem) {
            MenuItem(.addBooks)
            Divider()
            MenuItem(.close)
        }
        CommandGroup(replacing: .printItem) {}
        CommandGroup(after: .pasteboard) {
            Divider()
            MenuItem(.find)
        }
        CommandGroup(replacing: .textFormatting) {}
        CommandGroup(replacing: .toolbar) {
            ForEach(RootTab.allCases, id: \.self) { MenuItem(.tab($0)) }
            Divider()
            MenuItem(.sidebar)
            Divider()
            MenuItem(.back)
            MenuItem(.refresh)
            Divider()
            MenuItem(.biggerText)
            MenuItem(.smallerText)
            MenuItem(.actualSize)
            Divider()
        }
        CommandMenu("Book") {
            MenuItem(.nextPage)
            MenuItem(.previousPage)
            MenuItem(.nextChapter)
            MenuItem(.previousChapter)
            Divider()
            MenuItem(.chapters)
            MenuItem(.readingOptions)
            Divider()
            MenuItem(.comments)
            MenuItem(.commentOnSelection)
            MenuItem(.nextComment)
            MenuItem(.previousComment)
            Divider()
            MenuItem(.markFinished)
        }
        CommandGroup(replacing: .help) { MenuItem(.help) }
    }
}

/// One line of a menu, disabled while nothing answers it. Its own view, so
/// a change to one command leaves the rest of the menu alone.
private struct MenuItem: View {
    let command: MenuCommand

    init(_ command: MenuCommand) { self.command = command }

    var body: some View {
        let answer = MenuAnswers.shared.answer(to: command)
        Button(answer?.title ?? command.title) { answer?.run() }
            .keyboardShortcut(command.shortcut)
            .disabled(answer?.isEnabled != true)
    }
}

// MARK: - Answering

/// Who answers each command: the screens in front, by layer.
@MainActor
@Observable
final class MenuAnswers {
    static let shared = MenuAnswers()

    struct Answer: Identifiable {
        let id: UUID
        let layer: Int
        let title: String
        let isEnabled: Bool
        let run: () -> Void
    }

    private var answers: [MenuCommand: [Answer]] = [:]
    /// The layers showing over the app, by how deep each one is.
    private var layers: [UUID: Int] = [:]

    private init() {
        // A window closed with a card up tells none of its views, and the
        // next window would start behind that card.
        NotificationCenter.default.addObserver(
            forName: UIScene.didDisconnectNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                Self.shared.answers = [:]
                Self.shared.layers = [:]
            }
        }
    }

    var frontLayer: Int { layers.values.max() ?? 0 }

    /// Whether nothing covers a view that is this many layers deep.
    func isInFront(_ layer: Int) -> Bool { layer == frontLayer }

    /// The last screen to answer wins: a page pushed over another one.
    func answer(to command: MenuCommand) -> Answer? {
        answers[command]?.last { $0.layer == frontLayer }
    }

    func set(_ answer: Answer, for command: MenuCommand) {
        if let index = answers[command]?.firstIndex(where: { $0.id == answer.id }) {
            answers[command]?[index] = answer
        } else {
            answers[command, default: []].append(answer)
        }
    }

    func remove(_ id: UUID, for command: MenuCommand) {
        answers[command]?.removeAll { $0.id == id }
    }

    func open(layer: Int, id: UUID) { layers[id] = layer }
    func close(layer id: UUID) { layers[id] = nil }
}

extension View {
    /// Answers a menu command while this view is on screen. `title` names
    /// it for this screen, where the menu's own words do not fit.
    func menuCommand(
        _ command: MenuCommand,
        title: String? = nil,
        isEnabled: Bool = true,
        perform run: @escaping () -> Void
    ) -> some View {
        modifier(MenuCommandModifier(command: command, title: title ?? command.title, isEnabled: isEnabled, run: run))
    }

    /// Marks something that covers the app: while it shows, the menu bar
    /// is about what is inside it alone.
    func menuLayer() -> some View {
        modifier(MenuLayerModifier())
    }

    /// Return presses this button, unless something covers it: a cover does
    /// not stop the shortcuts of the page behind it.
    func returnShortcut() -> some View {
        modifier(ReturnShortcut())
    }
}

extension EnvironmentValues {
    /// How many layers deep this view is. The app's own screens are at 0.
    @Entry var menuLayer = 0
}

private struct MenuCommandModifier: ViewModifier {
    let command: MenuCommand
    let title: String
    let isEnabled: Bool
    let run: () -> Void

    @Environment(\.menuLayer) private var layer
    @State private var id = UUID()
    /// The action from the latest redraw, so the menu never runs one that
    /// holds an old value.
    @State private var latest = Latest()

    private final class Latest {
        var run: () -> Void = {}
    }

    func body(content: Content) -> some View {
        latest.run = run
        return content
            .onAppear(perform: answer)
            .onChange(of: isEnabled, answer)
            .onChange(of: title, answer)
            .onDisappear { MenuAnswers.shared.remove(id, for: command) }
    }

    private func answer() {
        let latest = latest
        MenuAnswers.shared.set(
            .init(id: id, layer: layer, title: title, isEnabled: isEnabled) { latest.run() },
            for: command
        )
    }
}

private struct ReturnShortcut: ViewModifier {
    @Environment(\.menuLayer) private var layer

    func body(content: Content) -> some View {
        content.keyboardShortcut(MenuAnswers.shared.isInFront(layer) ? .defaultAction : nil)
    }
}

private struct MenuLayerModifier: ViewModifier {
    @Environment(\.menuLayer) private var below
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .environment(\.menuLayer, below + 1)
            .onAppear { MenuAnswers.shared.open(layer: below + 1, id: id) }
            .onDisappear { MenuAnswers.shared.close(layer: id) }
    }
}
