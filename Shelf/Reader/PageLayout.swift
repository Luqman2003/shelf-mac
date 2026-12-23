import CoreGraphics
import UIKit

/// How the page sits in the room the window gives it.
///
/// Worked out from the page area's width, which is the window less the
/// comments panel. Readium has rules of its own for this, made for tablets;
/// it is told the answer instead.
struct PageLayout: Equatable {
    /// Two pages need this much room.
    static let twoPageWidth: CGFloat = 1100
    /// Between the two pages of a book.
    static let gap: CGFloat = 96
    /// The least space beside the text. The page-turn arrows sit in it.
    static let edge: CGFloat = 72
    /// From the window's top and bottom to the text. The same whether or
    /// not the bars show: a page that changed with them would move the
    /// sentence being read.
    static let textTop: CGFloat = 72
    static let textBottom: CGFloat = 96

    /// Below this the text needs the width more than the margins do, and
    /// starts lower, clear of the Back button.
    static let narrowWidth: CGFloat = 640
    static let narrowEdge: CGFloat = 32
    static let narrowTextTop: CGFloat = 100

    let area: CGSize
    let isTwoPages: Bool
    /// The widest a line of text may be, from the Margins setting.
    let measure: CGFloat

    /// - Parameter wantsTwoPages: the "Two pages side by side" switch, and
    ///   whether the reading format has pages side by side at all.
    init(area: CGSize, margins: PageMargins, wantsTwoPages: Bool) {
        self.area = area
        isTwoPages = wantsTwoPages && area.width >= Self.twoPageWidth
        measure = isTwoPages ? margins.twoPageMeasure : margins.measure
    }

    /// How far in from each side a click turns the page: the margin, never
    /// over the text.
    var turnWidth: CGFloat { area.width < Self.narrowWidth ? Self.narrowEdge : Self.edge }

    /// How wide a book's page view is. A chapter is columns of equal width,
    /// each with its text in the middle, so the two texts can only be `gap`
    /// apart if the view is no wider than they need.
    var bookWidth: CGFloat {
        guard isTwoPages else { return area.width }
        let text = min(measure, (area.width - Self.gap - 2 * Self.edge) / 2)
        return 2 * (text + Self.gap)
    }

    var insets: UIEdgeInsets {
        UIEdgeInsets(
            top: area.width < Self.narrowWidth ? Self.narrowTextTop : Self.textTop,
            left: 0,
            bottom: Self.textBottom,
            right: 0
        )
    }
}
