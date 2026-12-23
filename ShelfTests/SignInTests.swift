import Foundation
import Testing
@testable import Shelf

/// Where a password goes, and where it does not.
struct SignInTests {
    private func signedIn(_ root: String) -> CatalogSource {
        let source = CatalogSource(name: "Mine", rootURL: URL(string: root)!, username: "reader")
        Credentials.save(password: "secret", for: source.credentialKey)
        return source
    }

    @Test(arguments: [
        "https://books.example.com/covers/1.jpg",
        "https://books.example.com:443/covers/1.jpg",
        "HTTPS://Books.Example.com/covers/1.jpg",
    ])
    func itsOwnServerGetsThePassword(address: String) throws {
        let source = signedIn("https://books.example.com/opds")
        defer { Credentials.delete(source.credentialKey) }
        #expect(source.authorization(for: try #require(URL(string: address))) != nil)
    }

    @Test(arguments: [
        "https://elsewhere.example.com/1.epub",
        "https://books.example.com.elsewhere.example/1.epub",
        "https://books.example.com@elsewhere.example/1.epub",
        "https://books.example.com:8443/1.epub",
        "http://books.example.com/1.epub",
        "/1.epub",
    ])
    func nobodyElseDoes(address: String) throws {
        let source = signedIn("https://books.example.com/opds")
        defer { Credentials.delete(source.credentialKey) }
        #expect(source.authorizationHeader != nil)
        #expect(source.authorization(for: try #require(URL(string: address))) == nil)
    }

    /// A server reached at one address whose feed gives another.
    @Test func aSourceMovesToTheAddressItsFeedGives() throws {
        let source = CatalogSource(name: "Mine", rootURL: URL(string: "http://192.168.1.50:3000/opds?view=all")!, username: "reader")
        let moved = source.moved(to: try #require(URL(string: "https://books.example.com/books/1.epub")))
        #expect(moved.rootURL.absoluteString == "https://books.example.com/opds?view=all")
        #expect(moved.credentialKey == source.credentialKey)
    }

    /// `URLCache` keeps the request beside the answer, headers included.
    /// Stored both ways a cache is handed one; a session uses the second.
    @Test(arguments: [false, true]) func thePasswordIsNotWrittenToTheCache(asTask: Bool) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = UnsignedCache(memoryCapacity: 0, diskCapacity: 10 << 20, directory: folder)

        let url = try #require(URL(string: "https://books.example.com/cover"))
        var request = URLRequest(url: url)
        request.setValue("Basic c2VjcmV0", forHTTPHeaderField: "Authorization")
        let response = try #require(HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Cache-Control": "max-age=600"]
        ))
        let answer = CachedURLResponse(response: response, data: Data("cover".utf8))
        if asTask {
            cache.storeCachedResponse(answer, for: URLSession.shared.dataTask(with: request))
        } else {
            cache.storeCachedResponse(answer, for: request)
        }

        func written() throws -> [Data] {
            let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
            return files.compactMap { try? Data(contentsOf: $0) }
        }
        func onDisk(_ text: String) throws -> Bool {
            try written().contains { $0.range(of: Data(text.utf8)) != nil }
        }
        // Written a moment after it is stored.
        for _ in 0 ..< 50 where try !onDisk(url.absoluteString) { try await Task.sleep(for: .milliseconds(100)) }
        #expect(try onDisk(url.absoluteString))
        #expect(try !onDisk("c2VjcmV0"))
        #expect(cache.cachedResponse(for: request)?.data == Data("cover".utf8))
    }
}
