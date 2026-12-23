import Foundation

/// Working out which series a downloaded chapter belongs to.
///
/// OPDS 1.2 has no field for this. A chapter is just a publication, and
/// a thousand of them are a thousand publications — which is how One
/// Piece turned into a thousand rows on the shelf.
///
/// What it does have is a summary, and Suwayomi writes the series into
/// the front of it:
///
///     Series: One Piece | #1200 - Chapter 1200: Lily's Letter| By MANGA Plus
///
/// So the grouping is read back out of there. This is one server's
/// convention rather than a standard, which is why a failure to parse
/// is not an error: a book with no series is a book, and that is the
/// normal case for everything that is not manga.
enum SeriesNaming {
    /// The series named at the front of an OPDS summary, if there is
    /// one.
    static func series(fromSummary summary: String?) -> String? {
        guard let summary else { return nil }

        let marker = "Series:"
        guard summary.hasPrefix(marker) else { return nil }

        let rest = summary.dropFirst(marker.count)
        // The first bar ends the name. A series whose own title
        // contains one would be mis-split, which is a trade worth
        // making against parsing the whole line.
        let name = (rest.firstIndex(of: "|").map { rest[..<$0] } ?? rest)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return name.isEmpty ? nil : name
    }

    /// The chapter number out of a title like
    /// `#1200 - Chapter 1200: Lily's Letter`, for ordering.
    ///
    /// Nil is fine: a series whose chapters cannot be numbered still
    /// groups, it just falls back to the order the shelf already has.
    static func order(fromTitle title: String) -> Double? {
        guard let hash = title.firstIndex(of: "#") else { return nil }

        let after = title[title.index(after: hash)...]
        let digits = after.prefix { $0.isNumber || $0 == "." }
        return digits.isEmpty ? nil : Double(digits)
    }

    /// The series out of a title like `Black Clover #36`.
    ///
    /// A fallback, and a narrow one. The catalog states the series
    /// properly when it knows it — `calibre:series`, which for a
    /// comic comes from the archive's own `ComicInfo.xml` — and that
    /// is always preferred. This is for rows already on a shelf from
    /// before the app read that, and for a catalog that does not
    /// send it.
    ///
    /// Deliberately only the `Name #number` shape, with the number
    /// running to the end. "Vol. 1: Beginnings" has a colon rather
    /// than a hash and is left alone, and so is anything where the
    /// hash is mid-sentence.
    static func series(fromTitle title: String) -> String? {
        guard let hash = title.lastIndex(of: "#") else { return nil }

        let after = title[title.index(after: hash)...]
        guard !after.isEmpty, after.allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }

        let name = title[..<hash].trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }
}
