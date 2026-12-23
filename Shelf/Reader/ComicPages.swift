import ReadiumShared
import SwiftUI
import UIKit

/// Where a comic's pages come from.
///
/// Two answers, and the reader should not care which. A downloaded CBZ
/// is entries in a zip. A chapter streamed from the catalog is a URL
/// per page, fetched on demand, with nothing on the Mac. The
/// difference is real and worth being honest about elsewhere in the
/// app, but it is not a difference about how to draw a page.
protocol ComicPages {
    var count: Int { get }
    /// The bytes of one page, or nil if it will not load.
    func page(_ index: Int) async -> Data?
}

/// Pages out of a downloaded archive.
struct ArchivePages: ComicPages {
    let publication: Publication

    var count: Int { publication.readingOrder.count }

    func page(_ index: Int) async -> Data? {
        guard
            publication.readingOrder.indices.contains(index),
            let resource = publication.get(publication.readingOrder[index])
        else { return nil }
        return await resource.readAll(upTo: 100 << 20)
    }
}

/// Pages fetched one at a time from a catalog that is streaming them.
///
/// The catalog's credentials go on every request. A comic server behind
/// Basic auth answers 401 to an unsigned image request, and the failure
/// looks exactly like a missing page, which is a miserable thing to
/// debug from a blank screen.
struct StreamedPages: ComicPages {
    /// `…/page/{pageNumber}` — absolute, as the feed gave it.
    let template: String
    let count: Int
    let authorization: String?

    func page(_ index: Int) async -> Data? {
        guard let url = pageURL(index) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 45
        if let authorization {
            request.setValue(authorization, forHTTPHeaderField: "Authorization")
        }
        guard
            let (data, response) = try? await URLSession.app.data(for: request),
            (response as? HTTPURLResponse).map({ (200 ..< 300).contains($0.statusCode) }) ?? true
        else { return nil }
        return data
    }

    private func pageURL(_ index: Int) -> URL? {
        let filled = template
            .replacingOccurrences(of: "{pageNumber}", with: String(index))
            .replacingOccurrences(of: "%7BpageNumber%7D", with: String(index))
        return URL(string: filled)
    }
}

/// The decoded pages, with a lid on how many are kept.
///
/// A chapter of a long-running series can be two hundred pages, and a
/// decoded page is several megabytes. Without a cap, reading to the end
/// of one would hold the whole chapter in memory; with one, the pages
/// behind you are dropped and read again — cheap from a zip, and one
/// request from a stream.
@MainActor
@Observable
final class PageCache {
    private var images: [Int: UIImage] = [:]
    /// Most recently used last. Plain array: with a cap of twelve,
    /// anything cleverer is more code than it saves.
    private var order: [Int] = []
    private var inFlight: Set<Int> = []

    private let limit = 12
    /// How far ahead to read. Three pages is enough to have the
    /// next two side by side ready, and small enough to leave room under the cap for the pages
    /// actually on screen. It matters more for a stream than for a zip:
    /// the next page is a network round trip, not a file read.
    private let lookahead = 3

    func image(at index: Int) -> UIImage? {
        guard let hit = images[index] else { return nil }
        touch(index)
        return hit
    }

    func load(index: Int, from pages: some ComicPages) async -> UIImage? {
        if let hit = images[index] { touch(index); return hit }

        // One request per page, however many views ask for it. A page
        // on screen and the same page being read ahead would otherwise
        // both go and fetch it, which is two trips to the source for
        // one picture.
        if inFlight.contains(index) {
            while inFlight.contains(index) {
                try? await Task.sleep(for: .milliseconds(60))
            }
            if let hit = images[index] { touch(index); return hit }
        }
        inFlight.insert(index)
        defer { inFlight.remove(index) }

        // Decoded here, off the main thread. A UIImage made from data
        // is only decoded when first drawn, and drawing is on the main
        // thread: a 1500-pixel page unpacked mid-scroll is a hitch.
        guard
            let data = await pages.page(index),
            let decoded = await UIImage.unpacked(data)
        else { return nil }

        images[index] = decoded
        touch(index)
        evict()
        return decoded
    }

    /// Pulls the next few pages in behind the one being read.
    func warm(around index: Int, from pages: some ComicPages) async {
        for ahead in 1 ... lookahead {
            let next = index + ahead
            guard next < pages.count, images[next] == nil, !inFlight.contains(next) else { continue }
            _ = await load(index: next, from: pages)
        }
    }

    private func touch(_ index: Int) {
        order.removeAll { $0 == index }
        order.append(index)
    }

    private func evict() {
        while order.count > limit, let oldest = order.first {
            order.removeFirst()
            images[oldest] = nil
        }
    }
}
