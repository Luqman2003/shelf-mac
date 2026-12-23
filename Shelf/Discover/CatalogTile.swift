import SwiftUI

/// A title in a server's grid. One already in your library is faded, as the
/// design draws it, so what is new stands out.
struct CatalogTile<Destination: View>: View {
    let finding: CatalogFinding
    let isHeld: Bool
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        NavigationLink(destination: destination) {
            VStack(alignment: .leading, spacing: 6) {
                CoverTile(
                    title: finding.title,
                    kindLabel: finding.isSeries ? "Series" : "Book",
                    author: finding.lead.author,
                    artworkURL: finding.lead.artworkURL,
                    seed: coverSeed(finding.title)
                )
                .opacity(isHeld ? 0.45 : 1)
                .coverLift()
                Text(finding.title)
                    .textStyle(.caption)
                    .foregroundStyle(Token.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .help(finding.title)
                if let line = isHeld ? "In your library" : finding.lead.author {
                    Text(line)
                        .font(Token.sans(12, 340))
                        .foregroundStyle(Token.textMuted)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.coverRadius)))
    }
}
