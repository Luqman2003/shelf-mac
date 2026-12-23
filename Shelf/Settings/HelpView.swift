import SwiftUI

/// Settings › Help & Feedback: a note to the people who make Shelf, written
/// here and sent from your own mail app.
struct HelpView: View {
    enum Topic: String, CaseIterable, Identifiable {
        case broken, idea, other

        var id: String { rawValue }

        var label: String {
            switch self {
            case .broken: "Something’s broken"
            case .idea: "An idea"
            case .other: "Other"
            }
        }
    }

    @Environment(\.openURL) private var openURL

    @State private var topic = Topic.broken
    @State private var message = ""
    @State private var email = ""

    private var canSend: Bool { !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        ShelfPage(title: "Help & Feedback", spacing: 24) {
            // Answers first: most people who open Help want to know how
            // to get their own books in, and only some want to write.
            PageSection(title: "Guides") {
                Link(destination: AppInfo.setupURL) {
                    RowLabel(title: "Read your own books", icon: "server.rack")
                }
                .buttonStyle(.row)
                Link(destination: AppInfo.helpURL) {
                    RowLabel(title: "Questions and answers", icon: "questionmark.circle")
                }
                .buttonStyle(.row)
            }

            Text("Something broken, something missing, or just a thought? It comes straight to us.")
                .textStyle(.callout)
                .foregroundStyle(Token.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 12) {
                SectionLabel("What’s it about?")
                HStack(spacing: 8) {
                    ForEach(Topic.allCases) { option in
                        Pill(title: option.label, selected: topic == option) { topic = option }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("Message")
                TextEditor(text: $message)
                    .font(Token.sans(15, 400))
                    .lineSpacing(5)
                    .foregroundStyle(Token.text)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .frame(height: 150)
                    .overlay(alignment: .topLeading) {
                        if message.isEmpty {
                            Text("Tell us what happened, or what you’d like to see")
                                .font(Token.sans(15, 400))
                                .lineSpacing(5)
                                .foregroundStyle(Token.textMuted)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .allowsHitTesting(false)
                        }
                    }
                    .fieldBackground()
                    .accessibilityLabel("Message")
            }

            LabeledField(label: "Email (optional, for a reply)") {
                TextField("Email", text: $email, prompt: .prompt("you@example.com"))
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Button("Send") { send() }
                .buttonStyle(.shelf)
                .disabled(!canSend)
                .padding(.top, 8)

            // Send does nothing on a Mac with no mail app.
            Text("Or write to \(AppInfo.feedbackEmail)")
                .textStyle(.subhead)
                .foregroundStyle(Token.textMuted)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity)
        }
    }

    private var subject: String { "Shelf feedback: \(topic.label)" }

    private var mailBody: String {
        var text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let reply = email.trimmingCharacters(in: .whitespaces)
        if !reply.isEmpty { text += "\n\nReply to: \(reply)" }
        let system = ProcessInfo.processInfo.operatingSystemVersion
        text += "\n\nShelf \(AppInfo.version) · macOS \(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"
        return text
    }

    /// Opens the message in the reader's own mail app, to send from there.
    private func send() {
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = AppInfo.feedbackEmail
        parts.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: mailBody)]
        if let url = parts.url { openURL(url) }
    }
}
