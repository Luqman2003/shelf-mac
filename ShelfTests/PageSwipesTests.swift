import SwiftUI
import Testing
@testable import Shelf

struct PageSwipesTests {
    private func direction(
        _ x: CGFloat, _ y: CGFloat = 0, speed: CGPoint = .zero, hasEnded: Bool = false,
        _ swipes: PageGestures.Swipes = .turn(.horizontal)
    ) -> PageSwipes.Direction? {
        PageSwipes.direction(moved: CGPoint(x: x, y: y), velocity: speed, hasEnded: hasEnded, swipes: swipes)
    }

    @Test func aShortSwipeTurns() {
        #expect(direction(-14) == .left)
        #expect(direction(14) == .right)
        #expect(direction(-8) == nil)
        #expect(direction(0, -14, .turn(.vertical)) == .up)
    }

    @Test func aQuickFlickTurnsAsTheFingersLift() {
        let fast = CGPoint(x: -300, y: 0)
        #expect(direction(-5, speed: fast, hasEnded: true) == .left)
        #expect(direction(-5, speed: fast) == nil)
        // Resting fingers, and ones that turned back.
        #expect(direction(-5, speed: CGPoint(x: -20, y: 0), hasEnded: true) == nil)
        #expect(direction(5, speed: fast, hasEnded: true) == nil)
    }

    @Test func aSwipeTheOtherWayTurnsNothing() {
        #expect(direction(10, -60) == nil)
        #expect(direction(-60, 10, .turn(.vertical)) == nil)
    }

    @Test func leavingAScrolledChapterTakesALongerSwipe() {
        #expect(direction(0, -30, .scroll) == nil)
        #expect(direction(0, -40, .scroll) == .up)
        #expect(direction(-60, 0, .ignore) == nil)
    }
}
