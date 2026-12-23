import CoreGraphics
import Foundation
import ImageIO
import ReadiumShared
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Shelf

/// Files nobody here made.
struct UntrustedFileTests {
    private let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    // MARK: Adding

    @Test func aLinkBringsInTheFileItLeadsTo() async throws {
        let real = folder.appendingPathComponent("real.epub")
        try Data("a book \(UUID())".utf8).write(to: real)
        let link = folder.appendingPathComponent("link-\(UUID()).epub")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)

        let work = try await BookImport.incorporate(link)
        let file = try #require(work.fileURL)
        defer { try? FileManager.default.removeItem(at: file) }
        try FileManager.default.removeItem(at: real)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func aFolderIsRefused() async throws {
        let name = "folder-\(UUID()).epub"
        let package = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        await #expect(throws: BookImport.Failure.self) { try await BookImport.incorporate(package) }
        #expect(!FileManager.default.fileExists(atPath: Paths.books.appendingPathComponent(name).path))
    }

    // MARK: Pictures

    /// One flat colour, which packs to almost nothing at any size.
    private func png(_ width: Int, _ height: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        let data = NSMutableData()
        let out = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(out, try #require(context.makeImage()), nil)
        CGImageDestinationFinalize(out)
        return data as Data
    }

    @Test func aLongPageIsShown() async throws {
        #expect(await UIImage.unpacked(try png(1600, 20_000))?.size == CGSize(width: 1600, height: 20_000))
    }

    @Test func aPictureTooLargeToUnpackIsNot() async throws {
        #expect(await UIImage.unpacked(try png(12_000, 12_000)) == nil)
    }

    @Test func aFileTooLargeIsNotRead() async throws {
        let url = folder.appendingPathComponent("page.png")
        try Data(count: 1000).write(to: url)
        let resource = FileResource(file: try #require(FileURL(url: url)))
        #expect(await resource.readAll(upTo: 1000)?.count == 1000)
        #expect(await resource.readAll(upTo: 999) == nil)
    }
}
