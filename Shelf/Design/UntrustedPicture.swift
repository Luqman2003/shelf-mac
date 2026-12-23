import ImageIO
import ReadiumShared
import UIKit

// Pictures and archives come from files and servers nobody here made. A
// few megabytes of either can unpack to more than the Mac has memory
// for, so both say how large they are before anything is unpacked.

extension UIImage {
    /// Far past any page or cover: a 20,000-pixel webtoon strip is 32
    /// million. Unpacked, this many take 400 MB.
    private static let mostPixels = 100_000_000

    /// The picture in `data`, unpacked away from the main thread so that
    /// drawing it is quick. Nil when it is not one, or is too large.
    static func unpacked(_ data: Data) async -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              height > 0, width <= mostPixels / height,
              let image = UIImage(data: data)
        else { return nil }
        return await image.byPreparingForDisplay() ?? image
    }
}

extension Resource {
    /// The whole of a file in an archive, if it says it is no larger than
    /// `limit` bytes.
    func readAll(upTo limit: UInt64) async -> Data? {
        if case let .success(length?) = await estimatedLength(), length > limit { return nil }
        return try? await read().get()
    }
}
