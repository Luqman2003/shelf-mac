import CoreGraphics
import Testing
@testable import Shelf

/// Where a menu opens: whole, on the page, and beside what opened it.
struct DropdownPlacementTests {
    private let page = CGSize(width: 800, height: 600)
    private let card = CGSize(width: 228, height: 200)

    private func frame(from opener: CGRect, card: CGSize? = nil) -> CGRect {
        DropdownPlacement(opener: opener, page: page).frame(for: card ?? self.card)
    }

    @Test func opensUnderItsButtonWithTheirRightEdgesTogether() {
        let opened = frame(from: CGRect(x: 700, y: 20, width: 40, height: 40))
        #expect(opened == CGRect(x: 512, y: 68, width: 228, height: 200))
    }

    @Test func opensAboveAButtonNearTheBottom() {
        #expect(frame(from: CGRect(x: 700, y: 540, width: 40, height: 40)).maxY == 532)
    }

    @Test func aRightClickOpensAtThePointer() {
        let opened = frame(from: CGRect(x: 300, y: 100, width: 0, height: 0))
        #expect(opened.origin == CGPoint(x: 300, y: 100))
    }

    @Test(arguments: [CGPoint(x: 0, y: 0), CGPoint(x: 799, y: 0), CGPoint(x: 0, y: 599), CGPoint(x: 799, y: 599)])
    func staysOnThePage(point: CGPoint) {
        let tall = CGSize(width: 228, height: 2000)
        for card in [card, tall] {
            #expect(CGRect(origin: .zero, size: page).contains(frame(from: CGRect(origin: point, size: .zero), card: card)))
        }
    }
}
