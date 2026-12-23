import SwiftUI

/// The GIF panel: a search and three columns of results, trending ones
/// until something is typed. Searches go through the group's server.
struct GIFPanel: View {
    let group: Membership
    let palette: ReaderPalette
    let onPick: (ClubClient.GIF) -> Void
    /// The server has GIFs turned off after all.
    let onOff: () -> Void

    @State private var query = ""
    @State private var results: [ClubClient.GIF] = []
    @State private var next: Int?
    @State private var loadingMore = false
    @State private var failed: String?

    @FocusState private var isSearching: Bool

    private let gap: CGFloat = 8

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15))
                    .foregroundStyle(palette.muted)
                TextField("Search GIFs", text: $query, prompt: Text("Search GIFs").foregroundStyle(palette.muted))
                    .font(Token.sans(15, 340))
                    .foregroundStyle(palette.ink)
                    .tint(palette.accentFill)
                    .autocorrectionDisabled()
                    .focused($isSearching)
                    .submitLabel(.search)
            }
            .padding(.horizontal, 14)
            .frame(height: 40)
            .background(palette.fill, in: Capsule())

            GeometryReader { proxy in
                ScrollView {
                    if let failed, results.isEmpty {
                        Text(failed)
                            .font(Token.sans(13, 340))
                            .foregroundStyle(palette.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 24)
                    } else {
                        grid(width: proxy.size.width)
                    }
                    // Giphy asks for its name wherever its GIFs are searched.
                    Text("Powered by GIPHY")
                        .font(Token.sans(10, 480))
                        .foregroundStyle(palette.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .onAppear { isSearching = true }
        .task(id: query) {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }
            guard !Task.isCancelled else { return }
            await load(from: 0)
        }
    }

    private func grid(width: CGFloat) -> some View {
        let column = max((width - gap * 2) / 3, 40)
        let lanes = Self.lanes(results, column: column, gap: gap)
        return HStack(alignment: .top, spacing: gap) {
            ForEach(lanes.indices, id: \.self) { lane in
                LazyVStack(spacing: gap) {
                    ForEach(lanes[lane]) { gif in
                        Button { onPick(gif) } label: {
                            GIFTile(gif: gif, group: group, palette: palette, width: column, height: Self.height(of: gif, column: column))
                        }
                        .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: 10)))
                        .onAppear {
                            if gif.id == results.last?.id, let next { Task { await load(from: next) } }
                        }
                    }
                }
                .frame(width: column)
            }
        }
    }

    private static func height(of gif: ClubClient.GIF, column: CGFloat) -> CGFloat {
        min(max(column * CGFloat(gif.height) / CGFloat(max(gif.width, 1)), 70), 200)
    }

    /// Each GIF into the shortest column so far, the way the design
    /// stacks them.
    private static func lanes(_ gifs: [ClubClient.GIF], column: CGFloat, gap: CGFloat) -> [[ClubClient.GIF]] {
        var lanes: [[ClubClient.GIF]] = [[], [], []]
        var heights: [CGFloat] = [0, 0, 0]
        for gif in gifs {
            let lane = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            lanes[lane].append(gif)
            heights[lane] += height(of: gif, column: column) + gap
        }
        return lanes
    }

    private func load(from offset: Int) async {
        if offset > 0 {
            guard !loadingMore else { return }
            loadingMore = true
        }
        defer { if offset > 0 { loadingMore = false } }
        do {
            guard let page = try await ClubClient(host: group.host)
                .gifs(clubID: group.clubID, token: group.token, query: query, offset: offset)
            else {
                onOff()
                return
            }
            if offset == 0 {
                results = page.gifs
            } else {
                let known = Set(results.map(\.id))
                results += page.gifs.filter { !known.contains($0.id) }
            }
            next = page.next
            failed = nil
        } catch {
            failed = error.localizedDescription
        }
    }
}

private struct GIFTile: View {
    let gif: ClubClient.GIF
    let group: Membership
    let palette: ReaderPalette
    let width: CGFloat
    let height: CGFloat

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Rectangle().fill(palette.fill)
            if let image { AnimatedImage(image: image) }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityElement()
        .accessibilityLabel(gif.title.isEmpty ? "GIF" : gif.title)
        .task(id: gif.id) {
            guard let url = ClubClient(host: group.host).url(for: gif.attachment),
                  let data = await ClubMediaCache.shared.data(for: url, token: group.token)
            else { return }
            image = await ClubPicture.decode(data, maxPixel: width * 2)
        }
    }
}
