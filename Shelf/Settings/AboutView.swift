import SwiftUI

/// Settings › About: why Shelf exists, who made it, and where to say
/// thank you.
struct AboutView: View {
    @Bindable private var updater = AppUpdater.shared

    var body: some View {
        ShelfPage(title: "About", spacing: 24) {
            VStack(alignment: .leading, spacing: 24) {
                Text("We’ve always preferred open-source software you host yourself to apps built around ads and subscriptions. Your books, your notes and everything you’ve read should be stored where you choose, and be yours to manage.")
                Text("We couldn’t find a reader that worked that way and still let you share a book with friends. So we’re building one: your library on an open-source server you run yourself, with room to talk about it right in the text.")
            }
            .textStyle(.body)
            .lineSpacing(4)
            .foregroundStyle(Token.text)
            .fixedSize(horizontal: false, vertical: true)

            PageSection(title: "Made by") {
                ForEach(AppInfo.credits, id: \.role) { credit in
                    LeaderRow(label: credit.role, value: credit.name)
                }
            }

            #if !APP_STORE
            if let koFi = AppInfo.koFiURL {
                PageSection(title: "Support us") {
                    Text("Shelf is free, with no ads. If you like it, you can help us keep going by buying us a coffee.")
                        .textStyle(.body)
                        .foregroundStyle(Token.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Link(destination: koFi) {
                        RowLabel(title: "Buy us a coffee on Ko-fi", icon: "cup.and.saucer")
                    }
                    .buttonStyle(.row)
                }
            }
            #endif

            if updater.isAvailable {
                PageSection(title: "Updates") {
                    ToggleRow(title: "Update automatically", detail: "Looks for a new version on GitHub once a day", isOn: $updater.isAutomatic)
                    Button { updater.check() } label: {
                        RowLabel(title: "Check for updates", icon: "arrow.clockwise")
                    }
                    .buttonStyle(.row)
                }
            }

            PageSection(title: "Your data") {
                Link(destination: AppInfo.privacyURL) {
                    RowLabel(title: "Privacy policy", icon: "hand.raised")
                }
                .buttonStyle(.row)
            }

            Text("Shelf \(AppInfo.version)")
                .textStyle(.subhead)
                .foregroundStyle(Token.textMuted)
                .frame(maxWidth: .infinity)
        }
    }
}
