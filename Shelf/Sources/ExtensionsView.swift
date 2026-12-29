#if !APP_STORE
import SwiftUI

/// The extensions on a manga server: what is installed, and what could be.
///
/// This is the one screen in Shelf that asks another machine to install
/// software, and it says so. Nothing is downloaded to the Mac and no
/// code runs here — the server fetches the extension from the
/// repositories it has been given, which is also why the repository
/// list is the server's business and not this screen's.
struct ExtensionsView: View {
    let source: CatalogSource

    @State private var all: [DiscoverClient.Extension] = []
    @State private var query = ""
    @State private var loading = true
    @State private var error: String?
    @State private var working: Set<String> = []
    @State private var refreshing = false
    /// How many of the available list to draw. Grows as you reach the
    /// bottom rather than all at once: seventeen hundred rows is not a
    /// list anyone wants rendered.
    @State private var shown = 40
    @State private var language = "all"
    /// Title Z to A instead of A to Z.
    @State private var reversed = false
    /// Off unless asked for.
    @AppStorage("extensions.showNSFW") private var showNSFW = false
    /// Show NSFW was chosen on a server that can't filter by it.
    @State private var saysWhyNSFWStays = false

    private static let pageSize = 40

    /// Languages the repositories actually offer, commonest first.
    private var languages: [String] {
        let counts = Dictionary(grouping: all.filter { !$0.isInstalled }, by: \.language)
            .mapValues(\.count)
        return counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
    }

    /// The manga shim on this source's server. Extensions belong to
    /// Suwayomi, and shelf-manga is what the app talks to about it —
    /// the app has no opinion about manga servers any more.
    private var shim: DiscoverClient { DiscoverClient(source: source, shim: .manga) }

    /// Whether this server says which extensions are adult. Only a
    /// shelf-manga from before December 24, 2026 does not.
    private var marksNSFW: Bool { all.isEmpty || all.contains { $0.isNsfw != nil } }

    /// Adult extensions stay out of both lists unless asked for.
    private func allowed(_ ext: DiscoverClient.Extension) -> Bool {
        showNSFW || ext.isNsfw != true
    }

    private func ordered(_ list: [DiscoverClient.Extension]) -> [DiscoverClient.Extension] {
        let sorted = list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return reversed ? sorted.reversed() : sorted
    }

    private var installed: [DiscoverClient.Extension] {
        ordered(all.filter(\.isInstalled).filter(allowed))
    }

    /// Only ever shown for a search.
    ///
    /// There are about seventeen hundred of these on a stock set of
    /// repositories. A list that long is not a thing anyone reads, and
    /// offering it as one would bury the handful that are installed —
    /// which is what somebody opening this screen came to see.
    /// What the Available section shows: the whole catalogue, filtered
    /// by language and by a search when there is one.
    ///
    /// Browsable rather than search-only. Needing to know an
    /// extension's name before you can see it is no way to find one
    /// you have not heard of, which is most of them.
    private var available: [DiscoverClient.Extension] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ordered(all
            .filter { !$0.isInstalled }
            .filter(allowed)
            .filter { language == "all" || $0.language == language }
            .filter { text.isEmpty || $0.name.lowercased().contains(text) })
    }

    var body: some View {
        ShelfPage(title: "Extensions", spacing: 28) {
            Text("Installed on \(source.name). Each one adds a manga source you can browse in Discover.")
                .textStyle(.subhead)
                .foregroundStyle(Token.text)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                SearchField(prompt: "Search extensions", text: $query, maxWidth: .infinity)
                // Language is the filter that actually narrows 1,700 to
                // something you can look through.
                ExtensionsFilter(
                    language: $language,
                    reversed: $reversed,
                    showNSFW: $showNSFW,
                    languages: languages,
                    marksNSFW: marksNSFW
                ) { saysWhyNSFWStays = true }
            }

            if saysWhyNSFWStays, !marksNSFW {
                Notice(text: "\(source.name) can’t tell which extensions are NSFW yet, so all of them are shown. Update its manga add-on to filter them.")
            }

            if let error {
                Notice(text: "Couldn’t load extensions. \(error)", actionTitle: "Try again") {
                    Task { await load() }
                }
            }

            if loading, all.isEmpty {
                LoadingLine(text: "Loading extensions…")
            }

            if !installed.isEmpty {
                PageSection(
                    title: "Installed · \(installed.count)",
                    footer: "One extension can serve several languages, so this list is usually shorter than the list of sources you can browse."
                ) {
                    ForEach(installed) { row($0) }
                }
            }

            if !all.isEmpty {
                PageSection(title: "Available · \(available.count)") {
                    if available.isEmpty {
                        Text(query.isEmpty
                             ? "Nothing else for this language."
                             : "No extensions called “\(query)”.")
                            .textStyle(.subhead)
                            .foregroundStyle(Token.textMuted)
                            .padding(.vertical, 12)
                    }
                    ForEach(available.prefix(shown)) { row($0) }
                    if available.count > shown {
                        TextLink("Show more") { shown += Self.pageSize }
                            .padding(.top, 16)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                if refreshing {
                    LoadingLine(text: "Checking for updates…")
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HeaderPill("Check for updates") { Task { await refresh() } }
                        .disabled(loading)
                }
                Text("Extensions are installed on your server, not on this Mac.")
                    .textStyle(.footnote)
                    .foregroundStyle(Token.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: query) { _, _ in shown = Self.pageSize }
        .onChange(of: language) { _, _ in shown = Self.pageSize }
        .task { await load() }
    }

    private func row(_ ext: DiscoverClient.Extension) -> some View {
        HStack(spacing: 14) {
            CatalogImage(url: ext.icon) {
                ColourDot(index: Identity.fallback(for: ext.name), initials: ColourDot.initials(ext.name), size: 36)
            }
            .frame(width: 36, height: 36)
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(ext.name)
                    .textStyle(.headline)
                    .foregroundStyle(Token.text)
                    .lineLimit(1)
                (Text("\(ext.languageLabel) · \(ext.version)")
                 + Text(ext.isObsolete ? " · no longer published" : "").foregroundStyle(Token.danger))
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if working.contains(ext.pkgName) {
                ProgressView().tint(Token.textMuted)
            } else if ext.hasUpdate {
                HeaderPill("Update", danger: true) { change(ext, to: .update) }
            } else if ext.isInstalled {
                DropdownMenuButton(
                    title: "\(ext.name) options",
                    actions: [
                        DropdownAction(label: "Uninstall", systemImage: "trash", destructive: true) {
                            change(ext, to: .uninstall)
                        },
                    ],
                    header: ext.name
                )
            } else {
                HeaderPill("Install") { change(ext, to: .install) }
            }
        }
        .frame(minHeight: 64)
        .overlay(alignment: .bottom) { Hairline() }
    }

    // MARK: Work

    private func load() async {
        loading = true
        do {
            all = try await shim.extensions()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func change(_ ext: DiscoverClient.Extension, to change: DiscoverClient.ExtensionChange) {
        working.insert(ext.pkgName)
        Task {
            defer { working.remove(ext.pkgName) }
            do {
                try await shim.change(extension: ext.pkgName, to: change)
                // Re-read rather than flipping the row here: installing
                // can fail halfway on the server, and a row that says
                // "installed" when nothing is must not be something this
                // screen can produce.
                all = try await shim.extensions()
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func refresh() async {
        refreshing = true
        do {
            try await shim.refreshExtensions()
            all = try await shim.extensions()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        refreshing = false
    }
}

/// The round filter button at the end of the search row: the order, the
/// language, and whether adult extensions show. A dot on it while a
/// language is picked.
private struct ExtensionsFilter: View {
    @Binding var language: String
    @Binding var reversed: Bool
    @Binding var showNSFW: Bool
    let languages: [String]
    let marksNSFW: Bool
    /// Show NSFW was chosen, and this server doesn't mark them.
    let explainNSFW: () -> Void

    @Environment(DropdownCenter.self) private var center: DropdownCenter?
    @State private var id = UUID()

    var body: some View {
        Button {
            guard let center else { return }
            if center.request?.id == id { center.close(); return }
            openMain()
        } label: {
            // Drawn at 40, as the design has it here; 44 to click.
            RoundGlyph(systemImage: "line.3.horizontal.decrease")
                .overlay(alignment: .topTrailing) {
                    if language != "all" {
                        Circle().fill(Token.danger).frame(width: 7, height: 7).padding(8)
                    }
                }
                .frame(width: Token.touchTarget, height: Token.touchTarget)
                .contentShape(Circle())
        }
        .buttonStyle(.drawn(in: Circle()))
        .help("Sort and filter")
        .anchorPreference(key: DropdownAnchors.self, value: .bounds) { [id: $0] }
        .accessibilityLabel("Sort and filter")
        .accessibilityValue(language == "all" ? "All languages" : name(of: language))
    }

    private func name(of code: String) -> String {
        code == "all" ? "All" : Locale.current.localizedString(forLanguageCode: code) ?? code.uppercased()
    }

    /// SORT BY Title, then FILTER: the language, and NSFW,
    /// a switch where the server marks it. Title again turns the order
    /// round.
    private func openMain() {
        var details = [1: reversed ? "Z–A ↑" : "A–Z ↓", 3: name(of: language) + " ›"]
        if !marksNSFW { details[4] = "Unavailable" }
        center?.open(DropdownCenter.Request(
            id: id,
            labels: ["SORT BY", "Title", "FILTER", "Language", "Show NSFW"],
            selected: 1,
            details: details,
            headers: [0, 2],
            dividers: [2],
            keepsOpen: marksNSFW ? [3, 4] : [3],
            switches: marksNSFW ? [4: showNSFW] : [:]
        ) { index in
            switch index {
            case 1: reversed.toggle()
            case 3: openLanguages()
            case 4 where marksNSFW:
                showNSFW.toggle()
                openMain()
            case 4: explainNSFW()
            default: break
            }
        })
    }

    /// "‹ Language", which goes back, then All and each language the
    /// repositories offer, commonest first.
    private func openLanguages() {
        let options = ["all"] + languages
        center?.open(DropdownCenter.Request(
            id: id,
            labels: ["‹ Language"] + options.map { $0 == "all" ? "All languages" : name(of: $0) },
            selected: options.firstIndex(of: language).map { $0 + 1 },
            highlighted: [0],
            dividers: [1],
            keepsOpen: [0]
        ) { index in
            if index == 0 {
                openMain()
            } else {
                language = options[index - 1]
            }
        })
    }
}
#endif
