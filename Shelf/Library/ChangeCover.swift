import PhotosUI
import SwiftUI

extension View {
    /// Asks for a new cover for `book` while it is set: from Photos, or a
    /// picture file for someone whose Photos is empty.
    func changesCover(of book: Binding<Work.ID?>) -> some View {
        modifier(CoverChanger(book: book))
    }
}

private struct CoverChanger: ViewModifier {
    @Binding var book: Work.ID?

    @Environment(LibraryStore.self) private var store
    /// Kept apart from `book`, which is gone once its sheet closes.
    @State private var target: Work.ID?
    @State private var isPickingPhoto = false
    @State private var isPickingFile = false
    @State private var photo: PhotosPickerItem?
    @State private var failure: String?

    func body(content: Content) -> some View {
        content
            .shelfSheet(item: $book) { book in
                CoverSourceSheet {
                    target = book
                    isPickingPhoto = true
                } fromFile: {
                    target = book
                    isPickingFile = true
                }
            }
            .photosPicker(isPresented: $isPickingPhoto, selection: $photo, matching: .images)
            .onChange(of: photo) { _, picked in
                guard let picked else { return }
                photo = nil
                Task { await use { try await picked.loadTransferable(type: Data.self) } }
            }
            .fileImporter(isPresented: $isPickingFile, allowedContentTypes: [.image]) { result in
                Task { await use { try Self.read(result.get()) } }
            }
            .shelfDialog(item: $failure) { message in
                DialogText(title: "Couldn’t change the cover", message: message)
                DialogButtons(cancel: "Cancel", confirm: "Choose another") { book = target }
            }
    }

    private func use(_ load: () async throws -> Data?) async {
        guard let target else { return }
        do {
            guard let data = try await load(), let jpeg = await UIImage.unpacked(data)?.jpegData(compressionQuality: 0.85) else {
                failure = "Shelf couldn’t read that picture."
                return
            }
            store.setCover(jpeg, for: target)
        } catch {
            failure = error.localizedDescription
        }
    }

    private static func read(_ file: URL) throws -> Data {
        let isScoped = file.startAccessingSecurityScopedResource()
        defer { if isScoped { file.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: file)
    }
}

private struct CoverSourceSheet: View {
    let fromPhotos: () -> Void
    let fromFile: () -> Void

    @Environment(\.closeCard) private var closeCard

    var body: some View {
        SheetPage(title: "Change cover") {
            VStack(spacing: 0) {
                ActionRow(title: "Choose from Photos", icon: "photo") { closeCard(then: fromPhotos) }
                ActionRow(title: "Choose a file…", icon: "folder") { closeCard(then: fromFile) }
            }
        }
    }
}
