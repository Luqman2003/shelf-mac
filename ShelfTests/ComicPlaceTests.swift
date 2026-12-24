@testable import Shelf
import SwiftUI
import Testing
import UIKit

/// A scrolling comic opens at your page, and opening it is not reading: no
/// other page may be reported on the way there.
@MainActor
struct ComicPlaceTests {
    @Test(arguments: [0, 18, 56, 57], [true, false])
    func opensAtYourPage(page: Int, isLate: Bool) async throws {
        let reading = Reading()
        reading.isReady = !isLate
        reading.pager.isStrip = true
        reading.pager.open(count: 58, at: page)

        let host = UIHostingController(rootView: LateReader(reading: reading))
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = UIWindow(windowScene: try #require(scenes.first))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }

        // The server has been asked, with the reader already on screen.
        try await Task.sleep(for: .milliseconds(300))
        reading.isReady = true
        try await Task.sleep(for: .milliseconds(1200))
        #expect(reading.pager.page == page)
        #expect(reading.loaded.contains(page))

        // A window that changes size keeps the page.
        host.additionalSafeAreaInsets = UIEdgeInsets(top: 30, left: 40, bottom: 0, right: 40)
        try await Task.sleep(for: .milliseconds(400))
        #expect(reading.pager.page == page)

        reading.pager.go(to: 30)
        try await Task.sleep(for: .milliseconds(600))
        #expect(reading.pager.page == 30)
        #expect(reading.loaded.contains(30))

        // Reading on still counts, from the keys as well as from a trackpad.
        for _ in 0 ..< 4 {
            #expect(reading.pager.turn(.forward))
            try await Task.sleep(for: .milliseconds(350))
        }
        #expect(reading.pager.page > 30)

        // A wheel only moves it, a notch at a time.
        reading.pager.go(to: 40)
        try await Task.sleep(for: .milliseconds(400))
        for _ in 0 ..< 30 {
            reading.pager.scroll.scrollTo(y: reading.pager.scrolled.offset + 100)
            try await Task.sleep(for: .milliseconds(30))
        }
        #expect(reading.pager.page > 40)
    }
}

@MainActor
@Observable
private final class Reading {
    let pager = ComicPager()
    var isReady = false
    /// Pages it asked for: those on screen, and the ones close by.
    @ObservationIgnored var loaded: Set<Int> = []
}

private struct LateReader: View {
    let reading: Reading

    var body: some View {
        if reading.isReady {
            ComicReader(
                pages: Blank(reading: reading), pager: reading.pager, isVertical: false, isRightToLeft: true,
                palette: ReaderTheme.light.palette, gestures: .none {}, onComment: nil
            )
        }
    }
}

private struct Blank: ComicPages {
    let reading: Reading
    var count: Int { 58 }

    func page(_ index: Int) async -> Data? {
        await MainActor.run { _ = reading.loaded.insert(index) }
        try? await Task.sleep(for: .milliseconds(80))
        return await MainActor.run {
            UIGraphicsImageRenderer(size: CGSize(width: 60, height: 90)).jpegData(withCompressionQuality: 0.5) { context in
                UIColor.white.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 60, height: 90))
            }
        }
    }
}
