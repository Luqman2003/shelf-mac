import Foundation
import ReadiumShared

/// Finds the passage a comment points at, in this copy of the book.
///
/// The club stores words, not positions, so placing a thread means
/// searching the reader's own file for them. Readium's search service
/// does the finding; the work here is choosing between what it finds
/// and refusing to choose when nothing fits.
enum PassageResolver {
    /// How many matches to consider before settling. A quote that
    /// appears more than a handful of times is a stock phrase, and the
    /// context will decide it or nothing will.
    private static let maxCandidates = 12

    /// Returns where the passage is, or nil if this copy does not
    /// contain it.
    ///
    /// Nil is a real answer and not a failure: a member reading a
    /// different translation genuinely does not have that sentence, and
    /// a thread shown against the wrong paragraph would be worse than
    /// one shown as unplaced.
    static func locate(_ anchor: PassageAnchor, in publication: Publication) async -> Locator? {
        // Flattened on the way in as well as on the way out: threads
        // written before anchors were normalised still carry the line
        // breaks the markup had, and the search index has none.
        let query = anchor.exact.singleSpaced
        guard !query.isEmpty, let iterator = try? await publication.search(query: query).get() else {
            return nil
        }

        // The iterator walks the book a resource at a time and returns
        // an *empty* collection for a resource with no matches, and nil
        // only at the end. Treating empty as the end stopped the search
        // at the title page, so a passage that was plainly there came
        // back as not found.
        var candidates: [Locator] = []
        while candidates.count < maxCandidates {
            guard
                case let .success(collection) = await iterator.next(),
                let collection
            else { break }
            candidates.append(contentsOf: collection.locators)
        }

        guard !candidates.isEmpty else { return nil }
        if candidates.count == 1 { return candidates[0] }

        // More than one. The surrounding words decide it; where they
        // cannot, the position the comment was written at does.
        return candidates.max { a, b in score(a, for: anchor) < score(b, for: anchor) }
    }

    /// Higher is a better match.
    ///
    /// Context is worth far more than position: identical words with
    /// identical neighbours are the same passage, whereas two copies of
    /// a book can disagree about progression by a chapter if one has
    /// been split differently.
    private static func score(_ locator: Locator, for anchor: PassageAnchor) -> Double {
        var score = 0.0

        if let wanted = anchor.before?.normalisedTail, !wanted.isEmpty,
           let found = locator.text.before?.normalisedTail, !found.isEmpty {
            score += found.hasSuffix(wanted) || wanted.hasSuffix(found) ? 2 : 0
        }
        if let wanted = anchor.after?.normalisedHead, !wanted.isEmpty,
           let found = locator.text.after?.normalisedHead, !found.isEmpty {
            score += found.hasPrefix(wanted) || wanted.hasPrefix(found) ? 2 : 0
        }

        // Nearness, worth at most one point, so it only ever breaks a
        // tie that the words could not.
        if let wanted = anchor.progression, let found = locator.locations.totalProgression {
            score += 1 - min(abs(wanted - found), 1)
        }

        return score
    }
}

private extension String {
    /// The last few words, with whitespace flattened. Comparing whole
    /// context strings fails on nothing more than a line break landing
    /// somewhere else.
    var normalisedTail: String {
        String(normalised.suffix(24))
    }

    var normalisedHead: String {
        String(normalised.prefix(24))
    }

    var normalised: String {
        singleSpaced.lowercased()
    }

    /// Whitespace flattened, case left alone.
    var singleSpaced: String {
        components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
