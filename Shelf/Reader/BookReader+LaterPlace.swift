import ReadiumShared
import SwiftUI

/// A place read later on another device, that a slow server told of once
/// the book was open.
struct LaterPlace {
    let progress: Double
    /// Nil for a streamed chapter, which has only pages.
    let locator: Locator?
}

/// Offering to go where another device left off, when the server was too
/// slow to say so before the book opened. The page never moves by itself.
extension BookReader {
    func findLaterPlace() async {
        guard let place = await places.late(for: work.id) else { return }
        let found: LaterPlace
        if let publication {
            // Nowhere in this file to go: there is nothing to offer.
            guard let locator = await place.locator(in: publication) else { return }
            found = LaterPlace(progress: place.progress, locator: locator)
        } else {
            found = LaterPlace(progress: place.progress(ofPages: pager.count), locator: nil)
        }
        guard !isShowing(found) else { return }
        withAnimation(fade) { laterPlace = found }
        AccessibilityNotification.Announcement("Another device left off at \(placeName(at: found.progress))").post()
    }

    /// At the top across from Back, and there whether the bars are or not:
    /// it goes when it is used, closed, or read up to.
    @ViewBuilder
    var laterPlaceOffer: some View {
        if let laterPlace {
            HStack(spacing: 8) {
                Button { go(to: laterPlace) } label: {
                    Label("Continue at \(placeName(at: laterPlace.progress))", systemImage: "arrow.uturn.forward")
                }
                .buttonStyle(.shelf(.primary, fullWidth: false))
                .help("Where you left off on another device")
                glassButton("xmark", label: "Stay here") { closeLaterPlace() }
            }
            // Clear of the first line of text, which it may be over for long.
            .padding(.top, 26)
            .padding(.trailing, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .transition(.opacity)
            .onChange(of: progress) { if isShowing(laterPlace) { closeLaterPlace() } }
        }
    }

    private func closeLaterPlace() {
        withAnimation(fade) { laterPlace = nil }
        // A button that goes from under the pointer never says it left, and
        // the bars would stay up.
        isPointerOnBar = false
    }

    private func go(to later: LaterPlace) {
        discardingDraft {
            closeLaterPlace()
            if isComic {
                pager.go(to: page(of: later))
            } else if let locator = later.locator {
                Task { await controller.go(to: locator) }
            }
        }
    }

    private func page(of later: LaterPlace) -> Int {
        later.locator.flatMap(comicPage(at:)) ?? ComicPager.page(at: later.progress, of: pager.count)
    }

    /// Whether the page showing is the one it would go to.
    private func isShowing(_ later: LaterPlace) -> Bool {
        if isComic { return pager.showing.contains(page(of: later)) }
        guard let locator = later.locator, let report,
              AnyURL(string: report.href)?.isEquivalentTo(locator.href.removingFragment()) == true
        else { return false }
        let progression = locator.locations.progression ?? 0
        guard let page = report.page, let pages = report.pages else { return abs(report.fraction - progression) < 0.01 }
        return min(Int(progression * Double(pages) + 0.001), pages - 1) == page
    }
}
