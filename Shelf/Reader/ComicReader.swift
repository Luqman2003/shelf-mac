import SwiftUI
import UIKit

/// A comic, drawn by this app rather than by Readium.
///
/// Readium has no continuous scrolling for pictures, and a chapter streamed
/// from a source is not a file it could open, only a URL per page. So this
/// takes pages from a `ComicPages` and does not ask where they came from.
struct ComicReader: View {
    let pages: any ComicPages
    let pager: ComicPager
    /// Pages turn upward rather than sideways.
    let isVertical: Bool
    /// Manga order. Kept to how pages are laid out: the pager, progress and
    /// what is saved all count in reading order.
    let isRightToLeft: Bool
    let palette: ReaderPalette
    let gestures: PageGestures
    /// Comment was picked in a page's right-click menu. Nil when no group
    /// is reading this.
    let onComment: ((Int) -> Void)?

    @State private var cache = PageCache()

    var body: some View {
        if pager.isStrip {
            ComicStrip(pager: pager, palette: palette, gestures: gestures) { page($0, fit: .width) }
        } else {
            paged
        }
    }

    /// The spread on screen, with the ones either side of it already loaded
    /// and waiting just out of sight.
    private var paged: some View {
        GeometryReader { area in
            let current = pager.spread
            let nearby = pager.spreads.spreads.indices.filter { abs($0 - current) <= 1 }
            ZStack {
                ForEach(nearby, id: \.self) { index in
                    Zoomable(
                        isActive: index == current,
                        zoom: pager.zoom,
                        gestures: gestures
                    ) {
                        spread(pager.spreads.spreads[index])
                    }
                    .offset(offset(of: index - current, in: area.size))
                    .accessibilityHidden(index != current)
                }
            }
            .frame(width: area.size.width, height: area.size.height)
        }
        .clipped()
        .background(palette.bg)
    }

    private func offset(of steps: Int, in size: CGSize) -> CGSize {
        isVertical
            ? CGSize(width: 0, height: CGFloat(steps) * size.height)
            : CGSize(width: CGFloat(isRightToLeft ? -steps : steps) * size.width, height: 0)
    }

    /// One page in the middle, or two that meet there.
    private func spread(_ pages: [Int]) -> some View {
        HStack(spacing: 0) {
            ForEach(isRightToLeft ? pages.reversed() : pages, id: \.self) { index in
                let isFirst = index == pages.first
                page(index, fit: .whole)
                    .frame(
                        maxWidth: .infinity,
                        maxHeight: .infinity,
                        alignment: pages.count == 1 ? .center : isFirst == isRightToLeft ? .leading : .trailing
                    )
            }
        }
    }

    private func page(_ index: Int, fit: ComicPage.Fit) -> some View {
        ComicPage(
            index: index,
            pages: pages,
            cache: cache,
            palette: palette,
            fit: fit,
            shape: pager.shapes[index] ?? pager.usualShape,
            onMeasured: { pager.measured(index, shape: $0) }
        )
        .contextMenu {
            if let onComment {
                Button("Comment on This Page", systemImage: "text.bubble") { onComment(index) }
            }
        }
    }
}

// MARK: - The strip

/// Every page in one column that scrolls. It zooms as one: the column keeps
/// scrolling, larger, with a sideways scroll to reach the edges.
private struct ComicStrip<Page: View>: View {
    @Bindable var pager: ComicPager
    let palette: ReaderPalette
    let gestures: PageGestures
    @ViewBuilder let page: (Int) -> Page

    static var widest: CGFloat { 800 }

    /// The page across the top, as the strip last saw it. A pager page that
    /// differs is somewhere to go: the scrubber, or a comment's page.
    @State private var topPage: Int?
    /// Sent to a page, and not yet seen to move.
    @State private var isGoing = false
    var body: some View {
        Zoomable(zoom: pager.zoom, gestures: gestures) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(0 ..< pager.count, id: \.self) { index in
                            page(index)
                                .onGeometryChange(for: Bool.self) { geometry in
                                    let frame = geometry.frame(in: .scrollView)
                                    return frame.minY <= 1 && frame.maxY > 1
                                } action: { isAtTop in
                                    guard pager.isScrolledByHand, isAtTop, topPage != index else { return }
                                    topPage = index
                                    pager.scrolled(to: index)
                                }
                        }
                    }
                    .frame(maxWidth: Self.widest)
                    .frame(maxWidth: .infinity)
                }
                .scrollEdgeEffectHidden(true, for: .top)
                .scrollIndicators(.hidden)
                .scrollPosition($pager.scroll)
                .onScrollGeometryChange(for: ComicPager.StripScroll.self) { geometry in
                    ComicPager.StripScroll(
                        offset: geometry.contentOffset.y,
                        room: geometry.contentSize.height - geometry.containerSize.height,
                        height: geometry.containerSize.height
                    )
                } action: { old, now in
                    pager.scrolled = now
                    // A mouse wheel may have no phases to go by. This moved
                    // with nothing laid out anew, and `go` did not move it.
                    guard old.room == now.room, old.height == now.height else { return }
                    if isGoing { isGoing = false } else { pager.isScrolledByHand = true }
                }
                .onAppear { go(to: pager.page, with: proxy) }
                .onScrollPhaseChange { _, phase in if phase != .idle { pager.isScrolledByHand = true } }
                .onChange(of: pager.page) { _, now in
                    if now != topPage { go(to: now, with: proxy) }
                }
                // Both change the height of every page above this one.
                .onChange(of: pager.usualShape) { go(to: pager.page, with: proxy) }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { old, new in
                    if old != new { go(to: pager.page, with: proxy) }
                }
            }
        }
        .background(palette.bg)
    }

    private func go(to page: Int, with proxy: ScrollViewProxy) {
        topPage = page
        pager.isScrolledByHand = false
        isGoing = true
        proxy.scrollTo(page, anchor: .top)
    }
}

// MARK: - One page

struct ComicPage: View {
    /// Filling the column, or whole in the room there is.
    enum Fit { case width, whole }

    let index: Int
    let pages: any ComicPages
    let cache: PageCache
    let palette: ReaderPalette
    let fit: Fit
    /// Width over height, for the room it takes before it has loaded.
    let shape: CGFloat
    let onMeasured: (CGFloat) -> Void

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                placeholder
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel("Page \(index + 1)")
        .accessibilityAddTraits(.isImage)
        .task(id: index) { await load() }
    }

    private var placeholder: some View {
        Rectangle()
            .fill(palette.surface.opacity(failed ? 1 : 0.4))
            .aspectRatio(fit == .whole ? nil : shape, contentMode: .fit)
            .overlay {
                if failed {
                    VStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 18, weight: .light))
                        Text("Couldn’t load page \(index + 1)")
                            .textStyle(.footnote)
                    }
                    .foregroundStyle(palette.muted)
                } else {
                    ProgressView().tint(palette.muted)
                }
            }
    }

    private func load() async {
        failed = false
        if let ready = cache.image(at: index) {
            show(ready)
        } else if let loaded = await cache.load(index: index, from: pages) {
            show(loaded)
        } else {
            failed = true
        }
        // The next few, so a steady read does not stop at every page
        // waiting on a zip entry or a round trip to the source.
        await cache.warm(around: index, from: pages)
    }

    private func show(_ loaded: UIImage) {
        image = loaded
        onMeasured(loaded.size.width / max(loaded.size.height, 1))
    }
}
