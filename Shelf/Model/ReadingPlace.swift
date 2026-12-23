import Foundation

/// Where you are in a book, said so that another device can find it
/// though it lays the pages out differently.
struct ReadingPlace: Codable, Equatable {
    /// How far in, 0 to 1: what is left to go by when nothing else fits.
    var progress: Double
    /// The Readium locator, for a book with a file.
    var locator: String?
    /// The page of a comic, from 1.
    var page: Int?

    /// Whether this is the page or line `other` is. A book reports where
    /// it is without having been moved, as when the phone is turned.
    func isSameSpot(as other: ReadingPlace) -> Bool {
        if let page, let theirs = other.page { return page == theirs }
        return abs(progress - other.progress) < 0.0002
    }
}

extension Work {
    var place: ReadingPlace {
        ReadingPlace(
            progress: progress,
            locator: locatorJSON,
            page: isStreamed ? streamPageCount.map { ReadingPlace.page(at: progress, of: $0) } : kind == .comic ? page : nil
        )
    }

    /// Whether anyone has begun it here.
    var isStarted: Bool { progress > 0 || locatorJSON != nil }

    /// An address on the server the book came from. Nil for one added
    /// by hand.
    var serverURL: URL? {
        acquisitionURL ?? streamTemplate.flatMap { URL(string: $0.replacingOccurrences(of: "{pageNumber}", with: "0")) }
    }
}

extension ReadingPlace {
    /// A streamed chapter's place is its progress: page over pages, the
    /// last page being 1.
    static func page(at progress: Double, of count: Int) -> Int {
        Int((progress * Double(max(count - 1, 0))).rounded()) + 1
    }

    /// The other way: how far into `count` pages this is.
    func progress(ofPages count: Int) -> Double {
        guard let page, count > 1 else { return progress }
        return min(Double(page - 1) / Double(count - 1), 1)
    }

    /// Without the book's words, which a locator can quote and which are
    /// nobody's business but the reader's, and without a locator too long
    /// for the server to take.
    var forServer: ReadingPlace {
        var place = self
        place.locator = locator.flatMap { json in
            guard var object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return nil }
            object["text"] = nil
            guard let data = try? JSONSerialization.data(withJSONObject: object, options: .sortedKeys) else { return nil }
            let short = String(decoding: data, as: UTF8.self)
            return short.utf16.count <= 4000 ? short : nil
        }
        return place
    }
}
