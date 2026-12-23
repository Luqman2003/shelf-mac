import Testing
import UIKit
import WebKit
@testable import Shelf

/// The script in each chapter, in a real web view laid out in columns as
/// Readium does.
@MainActor
struct PageScriptTests {
    private static let words = (0 ..< 1500).map { "<span id=\"w\($0)\">word\($0)</span>" }.joined(separator: " ")

    @Test(arguments: [("ltr", 700.0), ("ltr", 390.0), ("rtl", 700.0)])
    func resizingKeepsTheFirstWordOnThePage(direction: String, width: Double) async throws {
        let page = try await Page(body: "<p>\(Self.words)</p>", direction: direction)
        defer { page.view.removeFromSuperview() }
        try await page.run("shelfPage.read(); shelfPage.turn(1, false); shelfPage.turn(1, false);")
        let word = try #require(try await page.wordTurnedTo())

        for size in [width, 520, 910, 500] {
            page.view.frame.size.width = size
            #expect(try await page.comesToShow(word), "lost at \(size)")
        }
        #expect(try await page.firstWord() == word)
    }

    @Test func thereIsNoTurningPastTheEnd() async throws {
        let page = try await Page(body: "<p>One short page.</p>", direction: "ltr")
        defer { page.view.removeFromSuperview() }
        #expect(try await page.run("return shelfPage.turn(1, false)") as? Bool == false)
        #expect(try await page.run("return shelfPage.turn(-1, false)") as? Bool == false)
    }

    @MainActor
    private struct Page {
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 500, height: 600))

        init(body: String, direction: String) async throws {
            let styles = """
            :root { column-width: 100vw; column-gap: 0; column-fill: auto; height: 100vh; margin: 0; overflow: hidden; }
            body { margin: 0; padding: 0 20px; direction: ltr; }
            """
            let helpers = """
            window.readium = { link: { href: "chapter.xhtml" } };
            function boxOf(id) { return document.getElementById(id).getBoundingClientRect(); }
            function isShowing(id) { var box = boxOf(id); return box.right > 0 && box.left < innerWidth; }
            """
            // WebKit gives a view outside a window no animation frames, which
            // the script waits for after a new layout.
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            try #require(scenes.first?.windows.first).addSubview(view)
            let content = view.configuration.userContentController
            content.add(Listener(), name: PageScript.messages)
            for source in [helpers, PageScript.source] {
                content.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
            }
            view.loadHTMLString(
                "<!DOCTYPE html><html dir=\"\(direction)\" style=\"--USER__view: readium-paged-on\"><head><style>\(styles)</style></head><body>\(body)</body></html>",
                baseURL: nil
            )
            for _ in 0 ..< 100 {
                if try await run("return document.readyState === 'complete' && !!window.shelfPage") as? Bool == true { return }
                try await Task.sleep(for: .milliseconds(50))
            }
            throw CancellationError()
        }

        @discardableResult
        func run(_ script: String) async throws -> Any? {
            try await view.callAsyncJavaScript(script, contentWorld: .page)
        }

        /// Waits out the page's new layout, which takes longer on a busy Mac,
        /// and says whether the word is there once it has settled.
        func comesToShow(_ word: String) async throws -> Bool {
            var shownInARow = 0
            for _ in 0 ..< 50 {
                try await Task.sleep(for: .milliseconds(100))
                let shows = try await run("return innerWidth === \(Int(view.frame.width)) && isShowing('\(word)')") as? Bool
                shownInARow = shows == true ? shownInARow + 1 : 0
                if shownInARow == 4 { return true }
            }
            return false
        }

        /// The first word on the page once it has turned and settled.
        func wordTurnedTo() async throws -> String? {
            var last: String?, sameInARow = 0
            for _ in 0 ..< 50 {
                try await Task.sleep(for: .milliseconds(100))
                let word = try await firstWord()
                sameInARow = word == last ? sameInARow + 1 : 0
                last = word
                if sameInARow == 4, word != "w0" { return word }
            }
            return nil
        }

        func firstWord() async throws -> String? {
            try await run("return Array.from(document.querySelectorAll('span')).find(s => isShowing(s.id))?.id") as? String
        }
    }

    private final class Listener: NSObject, WKScriptMessageHandler {
        func userContentController(_: WKUserContentController, didReceive _: WKScriptMessage) {}
    }
}
