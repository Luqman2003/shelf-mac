import SwiftUI

/// The way to the page on running a server of your own.
///
/// Project Gutenberg fills Discover from the first launch, so nobody
/// lands on the empty screen that used to say a server was possible.
struct ServerGuideCard: View {
    var title = "Read your own books here"
    /// Nil where there is nothing else to show, so closing it would
    /// leave no way forward.
    var close: (() -> Void)?

    @Environment(\.openURL) private var openURL

    /// Whether to show it. Someone with no servers always sees it, even
    /// after closing it: with Gutenberg removed too, they have nowhere
    /// left to get a book from. Someone waiting to be let in to a server
    /// has already found one.
    static func shows(sources: [CatalogSource], waiting: Bool, closed: Bool) -> Bool {
        guard !waiting else { return false }
        return sources.isEmpty || (!closed && sources.allSatisfy { Gutenberg.serves($0.rootURL) })
    }

    var body: some View {
        HStack(spacing: 0) {
            Button { openURL(AppInfo.setupURL) } label: {
                HStack(spacing: 12) {
                    RoundGlyph(systemImage: "icon-server", style: .filled, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(Token.sans(15, 540))
                            .tracking(-0.14)
                            .foregroundStyle(Token.text)
                        Text("See how to set up a server")
                            .textStyle(.subhead)
                            .foregroundStyle(Token.textMuted)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if close == nil {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Token.textMuted)
                            .padding(.trailing, 10)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.Radius.lg)))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isLink)
            if let close {
                CloseButton(action: close)
                    .padding(.trailing, 8)
            }
        }
        .padding(10)
        // Not a Capsule: with large text the words wrap, and a capsule
        // that tall cuts into them.
        .background(Token.accentFill.opacity(0.10), in: RoundedRectangle(cornerRadius: 30))
    }
}
