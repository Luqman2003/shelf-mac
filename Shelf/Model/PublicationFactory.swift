import Foundation
import ReadiumShared
import ReadiumStreamer

/// Opening a file as a Readium publication.
///
/// One place, because two callers need the same answer: the reader,
/// which has to render it, and the importer, which only wants the
/// title and author off the front of it. A parser list that differed
/// between them would be a file that imports and will not open.
///
/// `ImageParser` is what makes a comic work. It turns a CBZ — which is
/// a zip of page images and nothing else — into a publication whose
/// reading order is those images and whose layout is `.fixed`. Readium
/// then renders it through the *EPUB* navigator, which is why there is
/// no second reader in this app: `CBZNavigatorViewController` exists
/// and is deprecated, and its deprecation note says to do exactly this.
enum PublicationFactory {
    static func open(_ fileURL: FileURL) async throws -> Publication {
        let httpClient = DefaultHTTPClient()
        let assetRetriever = AssetRetriever(httpClient: httpClient)
        let opener = PublicationOpener(
            parser: CompositePublicationParser([
                EPUBParser(),
                ImageParser(assetRetriever: assetRetriever),
            ])
        )

        let asset = try await assetRetriever.retrieve(url: fileURL).get()
        return try await opener.open(asset: asset, allowUserInteraction: false).get()
    }
}

extension Publication {
    /// Whether this is a book of pictures rather than a book of words.
    ///
    /// Readium marks an image publication as conforming to DiViNa, the
    /// comics profile. Asked rather than inferred from the file
    /// extension, because the extension is a lie often enough: a CBZ is
    /// a zip, and plenty of them are named .zip.
    var isComic: Bool {
        metadata.conformsTo.contains(.divina)
    }
}
