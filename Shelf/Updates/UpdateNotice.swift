import SwiftUI

/// "New version available", above your profile in the sidebar.
struct UpdateNotice: View {
    private let updater = AppUpdater.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Token.sans(13, 540))
                    .foregroundStyle(Token.text)
                Text(detail)
                    .font(Token.sans(12, 400))
                    .foregroundStyle(Token.textMuted)
                    .monospacedDigit()
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            if let action {
                Button(action) { updater.install() }
                    .buttonStyle(.shelf(.primary, height: 32, fontSize: 13, padding: 8))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Token.fill, in: RoundedRectangle(cornerRadius: Token.Radius.md))
        .accessibilityElement(children: .contain)
    }

    private var title: String {
        switch updater.stage {
        case .failed: "Couldn’t update Shelf"
        case .downloading, .installing: "Updating Shelf"
        default: "New version available"
        }
    }

    private var detail: String {
        switch updater.stage {
        case .failed: "Nothing was changed."
        case .downloading where updater.progress > 0: "Downloading, \(Int(updater.progress * 100))%"
        case .downloading: "Downloading…"
        case .installing: "Restarting…"
        default: updater.version.map { "Shelf \($0)" } ?? "Shelf"
        }
    }

    private var action: String? {
        switch updater.stage {
        case .available, .ready: "Update and restart"
        case .failed: "Try again"
        default: nil
        }
    }
}
