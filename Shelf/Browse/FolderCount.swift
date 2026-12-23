import Foundation

/// What to say under a folder instead of the catalog's own "381 books".
///
/// A catalog counts files, and every chapter of a manga is a file, so
/// its count makes six series look like a library of 1,625 books. The
/// only way to know better is to look inside the folder, so this does,
/// and where one look cannot settle it the folder gets no count: a
/// blank line misleads nobody.
struct FolderCount {
    /// How many files the catalog says are in there.
    let files: Int
    /// What followed the count: "newest first".
    let rest: String?

    /// Nil when the line is not a count of books, and can be shown as
    /// the catalog wrote it.
    init?(_ summary: String?) {
        let line = (summary ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = line.wholeMatch(of: #/([\d.,]+) books?(?:, *(.+))?/#.ignoresCase()),
              let files = Int(match.1.filter(\.isNumber))
        else { return nil }
        self.files = files
        rest = match.2.map(String.init)
    }

    /// What can be said without looking inside.
    ///
    /// A line that goes on ("1,629 books, newest first") is a list of
    /// the whole catalog. One page of that never says how many titles
    /// the rest comes to, so only the words are kept.
    var known: String? {
        if let rest { return rest.prefix(1).uppercased() + rest.dropFirst() }
        return files > 1 ? nil : files == 1 ? "1 book" : "Empty"
    }

    /// Looks inside the folder for what it holds, in one request, or a
    /// few when it is folders with a single folder in them.
    func look(inside url: URL, client: OPDSClient) async -> String? {
        var target = url
        for _ in 0 ..< 4 {
            guard let feed = try? await client.feed(at: target) else { return nil }
            let folders = feed.navigation
            if folders.count == 1, feed.readable.isEmpty, let next = folders[0].subsectionLink?.href {
                target = next
                continue
            }
            return describe(feed)
        }
        return nil
    }

    private func describe(_ feed: OPDSFeed) -> String? {
        let entries = feed.readable
        let series = Set(entries.filter(\.isComic).compactMap(\.seriesKey))
        let chapters = entries.filter { $0.isComic && $0.seriesKey != nil }.count

        // Judged by the first page alone: a long series is many pages,
        // and reading them all to count them is what the total is for.
        if feed.navigation.isEmpty, series.count == 1, chapters == entries.count {
            // The feed's own total first. A catalog can count a file
            // twice in the line it puts under an author with two names.
            let total = feed.total ?? files
            return total == 1 ? "1 chapter" : "\(total.formatted()) chapters"
        }

        guard feed.nextPageURL == nil else { return nil }
        var parts: [String] = []
        if !feed.navigation.isEmpty {
            parts.append(feed.navigation.count == 1 ? "1 folder" : "\(feed.navigation.count) folders")
        }
        let titles = series.count + entries.count - chapters
        if titles > 0 {
            let noun = entries.contains(where: \.isComic) ? "title" : "book"
            parts.append(titles == 1 ? "1 \(noun)" : "\(titles) \(noun)s")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
