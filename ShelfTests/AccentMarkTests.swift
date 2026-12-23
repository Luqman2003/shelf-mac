import Testing
import UIKit
@testable import Shelf

/// A commented passage has to show on every page, in every accent,
/// without making its words hard to read.
@MainActor
struct AccentMarkTests {
    /// Page and ink of Light, E-ink, Dim and Black.
    private static let pages: [(page: UInt32, ink: UInt32, isDark: Bool)] = [
        (0xFFFFFF, 0x17181A, false), (0xDCDEDA, 0x2A2C2B, false), (0x26272B, 0xE9E9E6, true), (0x000000, 0xD8D8D8, true),
    ]

    @Test(arguments: Accent.presets.map(\.id) + ["DDDDDD", "101010", "FFF59D"])
    func marksShowAndWordsStayReadable(accent: String) {
        let before = Accent.current
        Accent.current = accent
        defer { Accent.current = before }
        for (page, ink, isDark) in Self.pages {
            let mark = Accent.mark(on: page, ink: ink, isDark: isDark)
            let under = Theme.mix(page, mark.colour, mark.strength)
            #expect(Token.contrast(under, page) >= 1.35, "\(accent) on \(String(page, radix: 16))")
            #expect(Token.contrast(Theme.mix(ink, mark.colour, mark.strength), under) >= 4.5, "\(accent) on \(String(page, radix: 16))")
            #expect(Token.contrast(Accent.line(on: page, ink: ink), page) >= 3)
        }
    }
}
