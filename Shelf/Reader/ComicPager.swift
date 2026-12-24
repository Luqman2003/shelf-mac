import SwiftUI

/// Which pages of a comic are side by side.
///
/// The first page is a cover and stands alone; the rest pair up. A page
/// drawn across two, wider than it is tall, takes the whole screen.
struct ComicSpreads: Equatable {
    /// Page numbers from 0, each spread in reading order.
    let spreads: [[Int]]

    init(count: Int, isPaired: Bool, wide: Set<Int> = []) {
        guard isPaired else {
            spreads = (0 ..< count).map { [$0] }
            return
        }
        var spreads: [[Int]] = []
        for page in 0 ..< count {
            if let last = spreads.last, last.count == 1, last != [0], !wide.contains(last[0]), !wide.contains(page) {
                spreads[spreads.count - 1].append(page)
            } else {
                spreads.append([page])
            }
        }
        self.spreads = spreads
    }

    func index(of page: Int) -> Int {
        spreads.firstIndex { $0.contains(page) } ?? 0
    }
}

/// Where a comic is, and the way through it. The page on screen, the keys
/// and the progress card all go through this.
@MainActor
@Observable
final class ComicPager {
    private(set) var count = 0
    /// The page on screen: the first of two, in reading order.
    private(set) var page = 0

    /// One column that scrolls, rather than pages that turn.
    var isStrip = false
    var isPaired = false { didSet { if isPaired != oldValue { pairUp() } } }
    private(set) var spreads = ComicSpreads(count: 0, isPaired: false)

    /// Width over height for each page that has loaded.
    private(set) var shapes: [Int: CGFloat] = [:]
    /// The shape taken for every page that has not loaded: that of the page
    /// you landed on, by opening the comic or by going somewhere in it.
    ///
    /// Land on page 28 of a strip and the pages above are all sized by this
    /// guess. When one loads at another height, everything under it moves.
    /// So the guess has to be good and hold still. The page you land on is
    /// the one most like its neighbors and loads first, while nobody is
    /// reading yet.
    private(set) var usualShape: CGFloat = 0.7
    @ObservationIgnored private var landing: Int?

    /// How the strip is scrolled, for the keys: down it, and how much of it
    /// there is.
    var scroll = ScrollPosition()
    @ObservationIgnored var scrolled = StripScroll() {
        didSet {
            let isAtEnd = scrolled.room > 0 && scrolled.isAtBottom
            if isAtEnd != isStripAtEnd { isStripAtEnd = isAtEnd }
        }
    }
    private var isStripAtEnd = false
    /// Whether you have scrolled the strip, by hand or with the keys, since
    /// it was last put on a page.
    ///
    /// Until you do, a page across the top is not one you went to. The first
    /// page is there before the strip has moved to yours, and the page before
    /// yours can be while those above change height. Counting either would
    /// save it as your place, here and on your other devices.
    @ObservationIgnored var isScrolledByHand = false

    let zoom = PageZoom()

    struct StripScroll: Equatable {
        var offset: CGFloat = 0
        var room: CGFloat = 0
        var height: CGFloat = 0

        var isAtTop: Bool { offset <= 2 }
        var isAtBottom: Bool { offset >= room - 2 }
    }

    func open(count: Int, at page: Int) {
        self.count = count
        self.page = clamped(page)
        landing = self.page
        pairUp()
    }

    /// Every page on screen, in reading order. Only the one across the top
    /// counts while scrolling, except at the very end: a last page shorter
    /// than the window never gets to the top.
    var showing: [Int] {
        guard count > 0 else { return [] }
        if isStrip { return isStripAtEnd ? Array(page ..< count) : [page] }
        return spreads.spreads[spread]
    }

    var spread: Int { spreads.index(of: page) }

    /// How far through, 0 to 1: the whole of it once the last page shows.
    var progress: Double {
        guard count > 1, showing.last != count - 1 else { return 1 }
        return Double(page) / Double(count - 1)
    }

    /// Where a fraction of the whole lands.
    static func page(at fraction: Double, of count: Int) -> Int {
        min(max(Int((fraction * Double(count - 1)).rounded()), 0), max(count - 1, 0))
    }

    func go(to page: Int) {
        zoom.reset()
        self.page = clamped(page)
        if !isStrip, count > 0 { self.page = spreads.spreads[spread][0] }
        if shapes[self.page] == nil { landing = self.page }
    }

    /// One turn, or most of a screen down the strip. False at the end.
    func turn(_ way: ReadingWay) -> Bool {
        if isStrip { return scroll(by: (way == .forward ? 1 : -1) * scrolled.height * 0.85) }
        let next = spread + (way == .forward ? 1 : -1)
        guard spreads.spreads.indices.contains(next) else { return false }
        withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .easeOut(duration: 0.24)) {
            go(to: spreads.spreads[next][0])
        }
        return true
    }

    func scroll(by distance: CGFloat) -> Bool {
        guard distance > 0 ? !scrolled.isAtBottom : !scrolled.isAtTop else { return false }
        isScrolledByHand = true
        withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .easeOut(duration: 0.2)) {
            scroll.scrollTo(y: min(max(scrolled.offset + distance, 0), scrolled.room))
        }
        return true
    }

    /// The strip has been scrolled to another page.
    func scrolled(to page: Int) {
        if self.page != page { self.page = page }
    }

    func measured(_ page: Int, shape: CGFloat) {
        guard shapes[page] != shape else { return }
        if page == landing {
            landing = nil
            usualShape = shape
        }
        shapes[page] = shape
        if shape > 1 { pairUp() }
    }

    private func pairUp() {
        spreads = ComicSpreads(count: count, isPaired: isPaired, wide: Set(shapes.filter { $0.value > 1 }.keys))
    }

    private func clamped(_ page: Int) -> Int { min(max(page, 0), max(count - 1, 0)) }
}
