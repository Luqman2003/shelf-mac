import CryptoKit
import Foundation
import ReadiumShared
import ReadiumStreamer

/// Reads the source ref out of a downloaded EPUB or CBZ.
///
/// The ref — `plugin:path` — says which source the words came from, and
/// is what a book club compares against. The server stamps it into the
/// package document under a vocabulary it declares on `<package>`, so
/// Readium resolves the prefix and hands it over keyed by the full URI.
///
/// This runs when a book is downloaded rather than when it is first
/// opened. Opening was the obvious place and the wrong one: a member
/// who joins a club, adds the book it names and goes back to the club
/// is told they still do not have it, because nothing had opened the
/// file yet. The check is about what is on the shelf, so it has to be
/// answered when the book reaches the shelf.
enum SourceRef {
    static let metadataKey = "https://github.com/Luqman2003/shelf-server/ns#source-ref"

    /// Returns the ref, or nil for a book built before stamping or one
    /// that cannot be parsed. Never throws: a missing ref costs a club
    /// badge, and failing a download over it would be the wrong trade.
    static func read(from fileURL: URL) async -> String? {
        guard let file = FileURL(url: fileURL) else { return nil }

        let httpClient = DefaultHTTPClient()
        let assetRetriever = AssetRetriever(httpClient: httpClient)

        if fileURL.pathExtension.lowercased() == "cbz" {
            return await readComic(file, with: assetRetriever)
        }

        let opener = PublicationOpener(parser: EPUBParser())

        do {
            let asset = try await assetRetriever.retrieve(url: file).get()
            let publication = try await opener.open(
                asset: asset,
                allowUserInteraction: false
            ).get()
            guard case let .string(ref) = publication.metadata.otherMetadata[metadataKey] else {
                return nil
            }
            return ref
        } catch {
            return nil
        }
    }

    // MARK: Files with no stamp

    /// The plugin half of a ref made from the file itself. The server
    /// takes any `word:word`, so groups needed no change there.
    private static let filePrefix = "file:"

    /// The ref for a file on this phone: its stamp, or for one nobody
    /// stamped, the file's own fingerprint. That is what lets a group
    /// read a book someone added from Files: everyone who was sent the
    /// same file gets the same ref.
    ///
    /// The whole file rather than its title or its text: a copy that
    /// was converted or edited can break its paragraphs elsewhere, and
    /// comments would land in the wrong places.
    static func of(_ work: Work, at fileURL: URL) async -> String? {
        if let stamp = await read(from: fileURL) { return stamp }
        // A chapter's ref is its series' (`LibraryStore.shareSeriesRefs`),
        // and one chapter's fingerprint can't stand for the others.
        guard work.kind != .comic || work.seriesKey == nil else { return nil }
        return await fingerprint(of: fileURL)
    }

    static func isFingerprint(_ ref: String) -> Bool { ref.hasPrefix(filePrefix) }

    /// Read a piece at a time: a scanned comic can be larger than the
    /// memory iOS gives the app.
    static func fingerprint(of fileURL: URL) async -> String? {
        await Task.detached(priority: .utility) {
            guard let file = try? FileHandle(forReadingFrom: fileURL) else { return nil }
            defer { try? file.close() }
            var hash = SHA256()
            do {
                while let piece = try file.read(upToCount: 1 << 20), !piece.isEmpty { hash.update(data: piece) }
            } catch {
                return nil
            }
            return filePrefix + hash.finalize().map { String(format: "%02x", $0) }.joined()
        }.value
    }

    // MARK: Comics

    /// A chapter archive keeps its stamp in `ComicInfo.xml`, the
    /// metadata file every comic reader looks for. shelf-manga adds one
    /// element to the file Suwayomi wrote, under the same vocabulary as
    /// the EPUB stamp, and the ref is the series: `sourceId:mangaId`.
    /// Every chapter of a series carries the same one, which is what
    /// lets a group read a series rather than a single chapter.
    ///
    /// Read straight out of the zip rather than through a parser:
    /// Readium's comic parser makes a publication of the images and
    /// has no use for the XML.
    private static func readComic(_ file: FileURL, with retriever: AssetRetriever) async -> String? {
        guard
            case let .success(asset) = await retriever.retrieve(url: file),
            case let .container(archive) = asset,
            let entry = archive.container.entries.first(where: {
                $0.string.lowercased().hasSuffix("comicinfo.xml")
            }),
            let resource = archive.container[entry],
            let data = await resource.readAll(upTo: 1 << 20),
            let xml = String(data: data, encoding: .utf8)
        else { return nil }
        return comicInfoStamp(in: xml)
    }

    /// The stamp of a chapter that is only on the server, read without
    /// downloading it.
    ///
    /// Most manga is streamed, so there is no file on the phone to read.
    /// A zip keeps its table of contents at the end, so this asks the
    /// catalog for the last 64 KB, finds `ComicInfo.xml` in that table,
    /// and asks for just that entry: two small requests instead of a
    /// ten-megabyte chapter. Done once per series, since the ref is the
    /// series' own.
    ///
    /// Nil whenever anything is not as expected — a catalog that ignores
    /// Range, a zip64 archive, no ComicInfo, no stamp. A missing ref
    /// costs a group badge and nothing else.
    static func readRemote(_ url: URL, authorization: String?) async -> String? {
        await readRemote { range in
            var request = URLRequest(url: url)
            request.timeoutInterval = 30
            request.setValue("bytes=\(range)", forHTTPHeaderField: "Range")
            if let authorization { request.setValue(authorization, forHTTPHeaderField: "Authorization") }
            guard
                let (data, response) = try? await URLSession.app.data(for: request),
                let http = response as? HTTPURLResponse,
                http.statusCode == 206
            else { return nil }
            let total = http.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last.flatMap { Int($0) }
            return (data, total)
        }
    }

    /// `fetch` answers a byte range with those bytes and the size of the
    /// whole file. Neither can be taken at its word: a wrong offset in the
    /// zip has to end in nil, not in a crash at every launch.
    static func readRemote(fetch: (_ range: String) async -> (data: Data, total: Int?)?) async -> String? {
        // The tail: the end-of-central-directory record, and usually
        // the whole central directory with it.
        guard
            case let (tail, total?)? = await fetch("-65536"), total >= tail.count,
            let end = Zip.lastIndex(of: 0x0605_4B50, in: tail),
            end + 22 <= tail.count
        else { return nil }
        let tailStart = total - tail.count
        let directorySize = Zip.uint32(tail, end + 12)
        let directoryOffset = Zip.uint32(tail, end + 16)
        guard directoryOffset != 0xFFFF_FFFF else { return nil } // zip64

        let directory: Data
        if directoryOffset >= tailStart {
            let start = directoryOffset - tailStart
            guard start <= tail.count else { return nil }
            directory = tail.subdata(in: start ..< min(start + directorySize, tail.count))
        } else {
            guard let (fetched, _) = await fetch("\(directoryOffset)-\(directoryOffset + directorySize - 1)") else { return nil }
            directory = fetched
        }

        guard let entry = Zip.entry(in: directory, where: { $0.lowercased().hasSuffix("comicinfo.xml") }) else {
            return nil
        }
        // Kilobytes, for a real one. Unpacked it can be a thousand times this.
        guard entry.compressedSize <= 64 << 10 else { return nil }
        // The local header repeats the name and may carry a different
        // extra field, so ask for a little more than the data and read
        // the real lengths out of it.
        let wanted = entry.headerOffset + 30 + 1024 + entry.compressedSize
        guard
            let (local, _) = await fetch("\(entry.headerOffset)-\(min(wanted, total) - 1)"),
            local.count >= 30, Zip.uint32(local, 0) == 0x0403_4B50
        else { return nil }
        let start = 30 + Zip.uint16(local, 26) + Zip.uint16(local, 28)
        guard start + entry.compressedSize <= local.count else { return nil }
        let body = local.subdata(in: start ..< start + entry.compressedSize)

        let xml: Data?
        switch entry.method {
        case 0: xml = body
        // Raw DEFLATE, which is what Apple calls zlib.
        case 8: xml = try? (body as NSData).decompressed(using: .zlib) as Data
        default: xml = nil
        }
        return xml.flatMap { String(data: $0, encoding: .utf8) }.flatMap(comicInfoStamp(in:))
    }

    /// Just enough of the zip format to find one entry.
    private enum Zip {
        struct Entry {
            let method: Int
            let compressedSize: Int
            let headerOffset: Int
        }

        static func uint16(_ data: Data, _ at: Int) -> Int {
            let i = data.startIndex + at
            return Int(data[i]) | Int(data[i + 1]) << 8
        }

        static func uint32(_ data: Data, _ at: Int) -> Int {
            uint16(data, at) | uint16(data, at + 2) << 16
        }

        /// Where a four-byte signature last starts, searching back.
        static func lastIndex(of signature: Int, in data: Data) -> Int? {
            guard data.count >= 4 else { return nil }
            for at in stride(from: data.count - 4, through: 0, by: -1) where uint32(data, at) == signature {
                return at
            }
            return nil
        }

        static func entry(in directory: Data, where matches: (String) -> Bool) -> Entry? {
            var at = 0
            while at + 46 <= directory.count, uint32(directory, at) == 0x0201_4B50 {
                let nameLength = uint16(directory, at + 28)
                let next = at + 46 + nameLength + uint16(directory, at + 30) + uint16(directory, at + 32)
                guard at + 46 + nameLength <= directory.count else { return nil }
                let name = String(decoding: directory.subdata(in: at + 46 ..< at + 46 + nameLength), as: UTF8.self)
                if matches(name) {
                    return Entry(
                        method: uint16(directory, at + 10),
                        compressedSize: uint32(directory, at + 20),
                        headerOffset: uint32(directory, at + 42)
                    )
                }
                at = next
            }
            return nil
        }
    }

    /// The ref in a ComicInfo.xml, or nil. Matched on the element's
    /// local name, whatever prefix the file binds the vocabulary to.
    static func comicInfoStamp(in xml: String) -> String? {
        guard let match = xml.firstMatch(of: #/<(?:[A-Za-z_][\w.-]*:)?SourceRef\b[^>]*>([^<]*)</#) else {
            return nil
        }
        let ref = String(match.1)
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return ref.isEmpty ? nil : ref
    }
}
