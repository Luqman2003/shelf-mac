import UIKit
import WebKit

/// What a book may reach outside itself.
///
/// An EPUB is a set of web pages by someone unknown, and its scripts run.
/// On a Mac that page could call any site, or any server on the Mac or
/// its network, and say what is being read. A book is whole in its own
/// file, so it gets nothing from anywhere else.
enum UntrustedBook {
    /// Everything but the book itself, which Readium serves as
    /// `readium:`, and what a page makes in memory.
    @MainActor
    static func offlineRules() async throws -> WKContentRuleList {
        let rules = try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "offline",
            encodedContentRuleList: """
            [
              {"trigger": {"url-filter": ".*"}, "action": {"type": "block"}},
              {"trigger": {"url-filter": "^readium:"}, "action": {"type": "ignore-previous-rules"}},
              {"trigger": {"url-filter": "^data:"}, "action": {"type": "ignore-previous-rules"}},
              {"trigger": {"url-filter": "^blob:"}, "action": {"type": "ignore-previous-rules"}},
              {"trigger": {"url-filter": "^about:"}, "action": {"type": "ignore-previous-rules"}}
            ]
            """
        )
        guard let rules else { throw CocoaError(.featureUnsupported) }
        return rules
    }

    /// Whether a link out of a book should open. Only to a web page or an
    /// email, since any other scheme starts another app; and only just
    /// after a click, since a script can follow a link by itself.
    static func opens(_ url: URL, sinceClick seconds: TimeInterval?) -> Bool {
        guard ["http", "https", "mailto"].contains(url.scheme?.lowercased()), let seconds else { return false }
        return seconds < 2
    }
}
