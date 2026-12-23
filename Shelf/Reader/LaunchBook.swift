#if DEBUG
import Foundation

/// A book to open as the app starts, for looking at the reader without
/// clicking through to it. In the launch arguments, debug builds only:
///
/// - `-openBook <path>`: an EPUB or CBZ, added to the library the first
///   time. The app is sandboxed, so the file has to be in its container.
/// - `-groupServer <url> -groupID <id> -groupToken <token>`: reads as
///   that member of a group, so the book opens with its comments.
extension LaunchOptions {
    /// The Library asks each time it is built, which a new theme does too.
    @MainActor private static var hasOpenedBook = false

    @MainActor
    static func openBook(in store: LibraryStore, clubs: ClubStore) async -> Work? {
        guard !hasOpenedBook, let path = value("openBook") else { return nil }
        hasOpenedBook = true
        do {
            if let server = value("groupServer").flatMap(URL.init),
               let id = value("groupID"),
               let token = value("groupToken") {
                try await join(server, id: id, token: token, clubs: clubs)
            }
            let file = URL(fileURLWithPath: path)
            if let known = store.works.first(where: { $0.downloadedFilename == file.lastPathComponent }) {
                return known
            }
            let work = try await BookImport.incorporate(file)
            store.add(work)
            return work
        } catch {
            print("-openBook: \(error)")
            return nil
        }
    }

    @MainActor
    private static func join(_ server: URL, id: String, token: String, clubs: ClubStore) async throws {
        let roster = try await ClubClient(host: server).roster(clubID: id, token: token)
        let joined = clubs.join(host: server, club: roster.club, displayName: "Launch", token: token)
        guard let membership = clubs.memberships.first(where: { $0.id == joined }) else { return }
        try await clubs.refresh(membership)
    }
}
#endif
