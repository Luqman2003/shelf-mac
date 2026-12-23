import Testing
import UIKit
import WebKit
@testable import Shelf

/// Pages that are only a picture sit in the middle of the screen. Run in
/// a real web view, because what is being checked is WebKit's layout:
/// it ignores some ways of centring inside Readium's columns.
@MainActor
struct LonePictureTests {
    private static let picture = #"<img src="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='200' height='300'/%3E"/>"#

    @Test func centresAPictureAlone() async throws {
        let gaps = try await gaps(around: "<section>\n<a id=\"page_1\"></a><div>\(Self.picture)</div></section>")
        #expect(abs(gaps.above - gaps.below) < 10)
    }

    /// A cover is often wrapped in a box as tall as the screen.
    @Test func centresInsideAFullHeightBox() async throws {
        let gaps = try await gaps(around: "<div style=\"height: 100vh; margin-top: 20%\">\(Self.picture)</div>")
        #expect(abs(gaps.above - gaps.below) < 10)
    }

    @Test func leavesAPictureWithWordsAtTheTop() async throws {
        let gaps = try await gaps(around: "<div>\(Self.picture)</div><p>The lamp had gone out.</p>")
        #expect(gaps.above < 10)
    }

    /// The bars' margins belong to the scroll view, so the page is that
    /// much shorter than the web view.
    @Test func allowsForTheBarsWhenScrolling() async throws {
        let gaps = try await gaps(around: "<div>\(Self.picture)</div>", mode: "readium-scroll-on")
        #expect(abs(gaps.above - (gaps.below - 100)) < 10)
    }

    private func gaps(around body: String, mode: String = "readium-paged-on") async throws -> (above: Double, below: Double) {
        let columns = mode == "readium-paged-on" ? "column-width: 45em; column-fill: auto; height: 100vh;" : ""
        let styles = ":root { \(columns) margin: 0; } body { margin: 0 !important; } img { max-width: 100%; }"
            + PageStyles.lonePictures(UIEdgeInsets(top: 60, left: 0, bottom: 40, right: 0))
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
        view.configuration.userContentController.addUserScript(WKUserScript(
            source: PageStyles.lonePicture, injectionTime: .atDocumentEnd, forMainFrameOnly: true
        ))
        view.loadHTMLString(
            "<!DOCTYPE html><html style=\"--USER__view: \(mode)\"><head><style>\(styles)</style></head><body>\(body)</body></html>",
            baseURL: nil
        )
        let measure = """
        const box = document.querySelector("img")?.getBoundingClientRect();
        return document.readyState === "complete" && box?.height ? [box.top, innerHeight - box.bottom] : null;
        """
        for _ in 0 ..< 100 {
            if let found = try? await view.callAsyncJavaScript(measure, contentWorld: .page) as? [Double] {
                return (found[0], found[1])
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw CancellationError()
    }
}
