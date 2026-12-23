import Foundation
import Testing
import UIKit
import WebKit
@testable import Shelf

/// What a book's own pages can reach.
@MainActor
struct UntrustedBookTests {
    @Test(arguments: [
        ("https://example.com", 0.1, true),
        ("mailto:a@example.com", 0.1, true),
        ("https://example.com", 30, false),
        ("https://example.com", nil, false),
        ("smb://example.com/share", 0.1, false),
        ("file:///Applications/Calculator.app", 0.1, false),
        ("shelf://add-source?url=https://example.com", 0.1, false),
    ] as [(String, TimeInterval?, Bool)])
    func whatALinkOpens(link: String, sinceClick: TimeInterval?, opens: Bool) throws {
        #expect(UntrustedBook.opens(try #require(URL(string: link)), sinceClick: sinceClick) == opens)
    }

    /// Served as Readium serves a book, and asked for a file of its own
    /// and for others by every way a page has.
    @Test func aBookReachesOnlyItself() async throws {
        let book = Book()
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(book, forURLScheme: "readium")
        configuration.setURLSchemeHandler(book, forURLScheme: "elsewhere")
        configuration.userContentController.add(try await UntrustedBook.offlineRules())
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.load(URLRequest(url: try #require(URL(string: "readium://book/page.html"))))

        for _ in 0 ..< 100 where !book.asked.contains("readium://book/last.png") {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(book.asked == ["readium://book/page.html", "readium://book/own.png", "readium://book/last.png"])
    }

    private final class Book: NSObject, WKURLSchemeHandler {
        private(set) var asked: [String] = []

        private static let page = """
        <img src="readium://book/own.png"><img src="elsewhere://host/image.png">
        <iframe src="elsewhere://host/frame.html"></iframe>
        <script>
          fetch("elsewhere://host/fetch").catch(() => {});
          setTimeout(() => { location = "elsewhere://host/page.html" }, 100);
          setTimeout(() => { new Image().src = "readium://book/last.png" }, 600);
        </script>
        """

        func webView(_: WKWebView, start task: any WKURLSchemeTask) {
            guard let url = task.request.url else { return }
            asked.append(url.absoluteString)
            let body = url.pathExtension == "html" ? Data(Self.page.utf8) : Data()
            let type = url.pathExtension == "html" ? "text/html" : "image/png"
            task.didReceive(URLResponse(url: url, mimeType: type, expectedContentLength: body.count, textEncodingName: "utf-8"))
            task.didReceive(body)
            task.didFinish()
        }

        func webView(_: WKWebView, stop _: any WKURLSchemeTask) {}
    }
}
