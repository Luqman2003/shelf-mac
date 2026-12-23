import SwiftUI
import UniformTypeIdentifiers

// Adding books from files. The Add books buttons, ⌘O and a drop on Library
// or Discover all end in `BookAdder.add`.

extension View {
    /// Gives the app its `BookAdder`, with the file picker and the message
    /// about files that failed. One book added opens Library on it.
    func addsBooks(selection: Binding<RootTab>) -> some View {
        modifier(AddsBooks(selection: selection))
    }

    /// Takes books dropped anywhere on this tab. A card, a dialog or the
    /// reader covers the tab, and so refuses them.
    func takesDroppedBooks() -> some View {
        modifier(BookDrop())
    }
}

@MainActor
@Observable
final class BookAdder {
    /// Shows the file picker.
    var isChoosing = false
    /// The last book added, when it was the only one. Library takes it,
    /// shows it and clears it.
    var added: Work.ID?
    /// What could not be added, and why.
    fileprivate(set) var failure: String?

    /// One bad file does not stop the rest. `failures` are what already
    /// went wrong, for the one message about all of it.
    func add(_ files: [URL], to store: LibraryStore, failures: [String] = []) async {
        var works: [Work] = []
        var failures = failures
        for file in files {
            do {
                let work = try await BookImport.incorporate(file)
                store.add(work)
                works.append(work)
            } catch {
                failures.append(Self.message(for: file.lastPathComponent, error))
            }
        }
        if works.count == 1 { added = works[0].id }
        if !works.isEmpty { AccessibilityNotification.Announcement("Added to your library").post() }
        if !failures.isEmpty { failure = failures.joined(separator: "\n") }
    }

    fileprivate static func message(for name: String, _ error: any Error) -> String {
        // Ours names the file already.
        if error is BookImport.Failure { return error.localizedDescription }
        return "Couldn’t add \(name). \(error.localizedDescription)"
    }
}

private struct AddsBooks: ViewModifier {
    @Binding var selection: RootTab
    @Environment(LibraryStore.self) private var store
    @State private var adder = BookAdder()

    func body(content: Content) -> some View {
        content
            .environment(adder)
            .menuCommand(.addBooks) { adder.isChoosing = true }
            .onChange(of: adder.added) { _, book in
                if book != nil { selection = .library }
            }
            .fileImporter(
                isPresented: $adder.isChoosing,
                allowedContentTypes: BookImport.readableTypes,
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case let .success(files): Task { await adder.add(files, to: store) }
                case let .failure(error): adder.failure = error.localizedDescription
                }
            }
            .messageDialog("Couldn’t add everything", message: $adder.failure)
    }
}

// MARK: - Dropping

private struct BookDrop: ViewModifier {
    @Environment(LibraryStore.self) private var store
    @Environment(BookAdder.self) private var adder
    @State private var isOver = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isOver { DropHint().transition(.opacity) }
            }
            .animation(.easeOut(duration: 0.15), value: isOver)
            .onDrop(of: BookImport.readableTypes, isTargeted: $isOver) { items in
                Task { await add(items) }
                return true
            }
    }

    private func add(_ items: [NSItemProvider]) async {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var files: [URL] = []
        var failures: [String] = []
        for item in items {
            do {
                files.append(try await item.keepBook(in: folder))
            } catch {
                failures.append(BookAdder.message(for: item.suggestedName ?? "a file", error))
            }
        }
        await adder.add(files, to: store, failures: failures)
    }
}

private extension NSItemProvider {
    /// Moves a dropped book into `folder`, under its own name: that is the
    /// title of a book that has none. The file is ours only until the
    /// callback returns, and adding one takes longer.
    func keepBook(in folder: URL) async throws -> URL {
        guard let type = BookImport.readableTypes.first(where: { hasItemConformingToTypeIdentifier($0.identifier) }) else {
            throw BookImport.Failure.unreadable(suggestedName ?? "a file")
        }
        return try await withCheckedThrowingContinuation { continuation in
            _ = loadFileRepresentation(for: type) { file, _, error in
                continuation.resume(with: Result {
                    guard let file else { throw error ?? CocoaError(.fileReadUnknown) }
                    // Two dropped files can share a name.
                    let kept = folder.appending(path: UUID().uuidString).appending(path: file.lastPathComponent)
                    try FileManager.default.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try FileManager.default.moveItem(at: file, to: kept)
                    return kept
                })
            }
        }
    }
}

/// Over the page while books are held above it.
private struct DropHint: View {
    var body: some View {
        VStack(spacing: 12) {
            RoundGlyph(systemImage: "tray.and.arrow.up", size: 72)
            Text("Drop to add to your library")
                .textStyle(.section)
                .foregroundStyle(Token.text)
            Text("EPUB and CBZ")
                .textStyle(.subhead)
                .foregroundStyle(Token.textMuted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(Token.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
        }
        .padding(16)
        .background { Token.background.opacity(0.92).ignoresSafeArea() }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
