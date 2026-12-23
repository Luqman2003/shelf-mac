import Testing
@testable import Shelf

/// Pictures set inside an `<svg>`, as most covers are.
struct BookImageTests {
    @Test func findsACoverWrappedInAnSVG() {
        let svg = #"<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 1125 1724"><image width="1125" height="1724" xlink:href="2559_cover.jpg"/></svg>"#
        #expect(BookImage.wrappedImage(in: svg) == "2559_cover.jpg")
    }

    @Test func readsAPlainHrefAndUnescapesIt() {
        #expect(BookImage.wrappedImage(in: "<svg><title>Map</title><g><image href='../art/a&amp;b.png'></image></g></svg>") == "../art/a&b.png")
    }

    /// Opening the one picture would drop the labels drawn over it.
    @Test func leavesADrawingWithMoreInItAlone() {
        #expect(BookImage.wrappedImage(in: #"<svg><image href="map.png"/><text>Here</text></svg>"#) == nil)
        #expect(BookImage.wrappedImage(in: #"<svg><image href="a.png"/><image href="b.png"/></svg>"#) == nil)
        #expect(BookImage.wrappedImage(in: #"<svg><path d="M0 0"/></svg>"#) == nil)
    }
}
