import SwiftUI

/// Loads catalog artwork with the source's credentials attached.
///
/// `AsyncImage` cannot do this: it uses a bare `URLSession` with no
/// `Authorization` header, so every cover on a password-protected catalog
/// silently falls back to the placeholder. This looks up the source that
/// owns the URL and signs the request the same way `OPDSClient` does.
struct CatalogImage<Placeholder: View>: View {
    @Environment(LibraryStore.self) private var store

    let url: URL?
    @ViewBuilder var placeholder: Placeholder

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image {
                // `.fill` crops to the frame only once there IS a
                // frame: left to itself the image reports its own size
                // and a wide one spills out of whatever is holding it.
                // A comic's cover is the first page of the file, and
                // some of those are landscape — a scanlator's credits
                // page, say — which is how a 44-point thumbnail ended
                // up painting over the row beside it.
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else if failed {
                placeholder
            } else {
                placeholder.overlay(ProgressView().tint(.white))
            }
        }
        .task(id: url) { await load() }
    }

    private func load() async {
        guard let url else {
            failed = true
            return
        }
        if let fetched = await CatalogImage<EmptyView>.fetch(url, authorization: store.source(matching: url)?.authorizationHeader) {
            image = fetched
        } else {
            failed = true
        }
    }
}

extension CatalogImage where Placeholder == EmptyView {
    /// Loads a cover into the shared cache, or returns it from there.
    /// Screens that want a whole grid to appear at once warm the cache
    /// with this before showing it. `cachedOnly` takes what URLCache
    /// already holds and never waits on the server.
    static func fetch(_ url: URL, authorization: String?, cachedOnly: Bool = false) async -> UIImage? {
        if let cached = await ImageCache.shared.image(for: url) { return cached }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        if cachedOnly { request.cachePolicy = .returnCacheDataDontLoad }
        if let authorization {
            request.setValue(authorization, forHTTPHeaderField: "Authorization")
        }
        guard let (data, response) = try? await URLSession.app.data(for: request),
              (response as? HTTPURLResponse).map({ (200 ..< 300).contains($0.statusCode) }) ?? true,
              let decoded = await UIImage.unpacked(data)
        else { return nil }
        await ImageCache.shared.store(decoded, for: url)
        return decoded
    }
}

/// Small in-memory cover cache. Covers are re-fetched after a relaunch,
/// which is fine — they are a few KB each and the catalog is on the LAN.
actor ImageCache {
    static let shared = ImageCache()

    private let cache = NSCache<NSURL, UIImage>()

    private init() {
        cache.countLimit = 200
    }

    func image(for url: URL) -> UIImage? { cache.object(forKey: url as NSURL) }

    func store(_ image: UIImage, for url: URL) {
        cache.setObject(image, forKey: url as NSURL)
    }
}
