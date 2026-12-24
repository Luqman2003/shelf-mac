import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Settings › Profile: your photo, your name, and the copy of your
/// profile kept against a reset Mac.
///
/// No colour to choose: the photo is what stands for you. Without one,
/// your initials sit on the colour you were given, which is not worth a
/// setting of its own.
struct ProfileSettings: View {
    @Environment(ClubStore.self) private var clubs
    @Environment(ProfileBackup.self) private var backup

    @AppStorage(Profile.nameKey) private var savedName = ""
    @AppStorage(Profile.colorKey) private var savedColor: Int?

    @State private var draft = ""
    /// What `draft` was before anyone typed.
    @State private var untouched = ""
    @State private var pickingPhoto = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var renameProblem: String?
    @FocusState private var editingName: Bool

    private var name: String {
        _ = savedName // observed, so a rename redraws
        return Profile.name(in: clubs)
    }

    private var colour: Int {
        savedColor ?? Identity.fallback(for: name)
    }

    var body: some View {
        ShelfPage(title: "Profile", spacing: 28) {
            // 12 and 28 around the pill as drawn, less the 4 its pointer
            // target adds above and below.
            VStack(spacing: 8) {
                ProfileAvatar(index: colour, name: name) { pickingPhoto = true }

                HeaderPill(ProfilePhoto.shared.image == nil ? "Choose photo" : "Change photo") { pickingPhoto = true }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, -4)

            VStack(alignment: .leading, spacing: 10) {
                LabeledField(label: "Name") {
                    TextField("Name", text: $draft, prompt: .prompt("Your name"))
                        .focused($editingName)
                        .submitLabel(.done)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .onSubmit(commitName)
                }
                Text("Friends see this name and photo. You can use a different name in each group.")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            BackupSection()
        }
        .photosPicker(isPresented: $pickingPhoto, selection: $pickedPhoto, matching: .images)
        // Move and scale before it is used.
        .movesAndScales($pickedPhoto) {
            ProfilePhoto.shared.set($0)
            clubs.shareProfilePhoto()
        }
        .onAppear(perform: showName)
        // Changed on another device while this page is open.
        .onChange(of: name) { if draft == untouched { showName() } }
        .onChange(of: editingName) { _, editing in
            if !editing { commitName() }
        }
        .messageDialog("Not renamed everywhere", message: $renameProblem)
    }

    private func showName() {
        draft = name
        untouched = name
    }

    private func commitName() {
        guard draft != untouched else { return }
        let new = String(draft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !new.isEmpty else {
            showName()
            return
        }
        untouched = draft
        guard new != name else { return }
        Task {
            let stuck = await Profile.rename(to: new, clubs: clubs, backup: backup)
            if !stuck.isEmpty {
                renameProblem = "Your name didn’t change in \(ListFormatter.localizedString(byJoining: stuck)). You may have used all three name changes there, or the server may be off."
            }
        }
    }
}

/// The profile's copies: in your own iCloud, and on your own Shelf server
/// when this Mac is signed in to one, both kept up to date on their
/// own; and a file you save yourself, which needs neither.
struct BackupSection: View {
    @Environment(ProfileBackup.self) private var backup

    @State private var restoreSource: RestoreSource?
    @State private var exporting = false
    @State private var exportDocument: BackupFile?
    @State private var importing = false
    @State private var fileProblem: String?
    @State private var deletingCloud = false
    @State private var cloudProblem: String?

    /// The file is picked first and confirmed after, so the dialog can
    /// say which one it is.
    enum RestoreSource {
        case server
        case file(ProfileBackup.Snapshot, name: String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            backupRows
            restoreRows
        }
        .disabled(backup.busy)
        .shelfDialog(item: $restoreSource) { source in
            DialogText(title: "Restore from backup?", message: restoreMessage(source))
            DialogButtons(confirm: "Restore") { restore(from: source) }
        }
        .messageDialog("Backup file", message: $fileProblem)
    }

    private func restore(from source: RestoreSource) {
        switch source {
        case let .file(snapshot, _): backup.restore(from: snapshot)
        case .server: Task { await backup.restore() }
        }
    }

    private var backupRows: some View {
        PageSection(title: "Backup") {
            if backup.canUseCloud {
                ToggleRow(title: "Back up to iCloud", detail: cloudDetail, isOn: Binding(
                    get: { backup.cloudOn },
                    set: { backup.setCloud($0) }
                ))
            }
            if backup.source != nil || usingCloud {
                ActionRow(title: "Back up now", subtitle: lastBackup, chevron: false) { Task { await backup.save() } }
            }
            // The exporter and the importer on different rows: two file
            // pickers on one view fight over which one shows.
            ActionRow(title: "Save a backup file", subtitle: lastFile, chevron: false) {
                exportDocument = backup.file()
                exporting = true
            }
            .fileExporter(isPresented: $exporting, document: exportDocument, contentType: .json, defaultFilename: ProfileBackup.fileName) { result in
                switch result {
                case .success: backup.exported()
                case let .failure(error): fileProblem = error.localizedDescription
                }
            }
            // Not in the design, which has no way to take back the copy:
            // it only shows once iCloud is switched off.
            if backup.canUseCloud, !backup.cloudOn {
                ActionRow(title: "Delete the copy in iCloud", chevron: false) { deletingCloud = true }
                    .confirmDialog(
                        "Delete the copy in iCloud?",
                        message: "Your profile and library stay on this Mac.",
                        confirm: "Delete", isPresented: $deletingCloud
                    ) {
                        Task {
                            do { try await backup.deleteCloudCopy() } catch { cloudProblem = error.localizedDescription }
                        }
                    }
                    .messageDialog("Not deleted", message: $cloudProblem)
            }
        }
    }

    private var restoreRows: some View {
        PageSection(title: "Restore") {
            if let source = backup.source {
                ActionRow(title: "Restore from \(source.name)", chevron: false) { restoreSource = .server }
            }
            ActionRow(title: "Restore from a file", chevron: false) { importing = true }
                .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                    switch result {
                    case let .success(url):
                        do {
                            restoreSource = .file(try backup.readFile(url), name: url.deletingPathExtension().lastPathComponent)
                        } catch {
                            fileProblem = error.localizedDescription
                        }
                    case let .failure(error):
                        fileProblem = error.localizedDescription
                    }
                }
        }
    }

    /// What a backup holds, as the backup rows say it.
    private static let contents = "name, ratings, reviews and Backlog"

    private var usingCloud: Bool { backup.cloud != .off && backup.cloud != .noAccount }

    private var cloudDetail: String {
        switch backup.cloud {
        case .noAccount: "Sign in to iCloud in System Settings to keep a copy."
        case let .failed(why): why
        // Only iCloud keeps your photo, servers and groups; see `ProfileBackup.Snapshot`.
        case .off, .unknown, .saved: "Keeps your \(Self.contents), photo, library, servers and groups the same on your iPhone and Mac. Book files stay on each device."
        }
    }

    /// When the newest copy was made, and where; or why the last try
    /// did not work.
    private var lastBackup: String {
        if let problem = backup.problem { return problem }
        var copies: [(name: String, at: Date)] = []
        if let source = backup.source, let saved = backup.lastSaved { copies.append((source.name, saved)) }
        if case let .saved(at) = backup.cloud { copies.append(("iCloud", at)) }
        guard let newest = copies.max(by: { $0.at < $1.at }) else { return "Nothing backed up yet" }
        return "Last backed up to \(newest.name) \(newest.at.formatted(.relative(presentation: .named)))"
    }

    private var lastFile: String? {
        backup.lastExported.map { "Last saved \($0.formatted(.relative(presentation: .named)))" }
    }

    private func restoreMessage(_ from: RestoreSource) -> String {
        let rest = "will replace what’s on this Mac. Ratings, reviews and Backlog books that aren’t in the backup stay."
        switch from {
        case .server:
            return "Your \(Self.contents) from the server \(rest)"
        case let .file(snapshot, name):
            let saved = snapshot.savedAt.map { " (saved \($0.formatted(date: .abbreviated, time: .shortened)))" } ?? ""
            return "Your \(Self.contents) from “\(name)”\(saved) \(rest)"
        }
    }
}
