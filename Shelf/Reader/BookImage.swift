@_spi(ExperimentalTargetElement) import ReadiumNavigator
import ReadiumShared
import SwiftUI

/// A picture in a book's text that a double-click opens on its own.
struct BookImage: Identifiable, Equatable {
    let id = UUID()
    let link: ReadiumShared.Link
    /// The book's own words for it, read out by VoiceOver.
    let label: String?

    /// Both sides of a picture must be at least this long on the page.
    /// Under it are the ornaments between scenes and the pictures
    /// standing in for a letter, where a click means the page.
    static let shortestSide: CGFloat = 60

    /// Nil when the pointer was on nothing worth opening.
    init?(_ target: PointerEvent.TargetElement) {
        guard min(target.frame.width, target.frame.height) >= Self.shortestSide else { return nil }

        switch target.content {
        case let image as ImageContentElement:
            self.init(link: image.embeddedLink, label: image.text)

        case let drawing as SVGContentElement:
            guard
                let href = Self.wrappedImage(in: drawing.svg),
                let url = AnyURL(string: href),
                let resolved = drawing.locator.href.resolve(url)
            else { return nil }
            self.init(link: ReadiumShared.Link(href: resolved.string), label: drawing.text)

        default:
            return nil
        }
    }

    private init?(link: ReadiumShared.Link, label: String?) {
        // ImageIO cannot draw one, so the viewer would open on nothing.
        guard !link.href.lowercased().hasSuffix(".svg") else { return nil }
        self.link = link
        self.label = label
    }

    /// The picture inside an `<svg>` that holds nothing else.
    ///
    /// Covers are very often set this way, Project Gutenberg's and
    /// Calibre's among them, because it is how a picture is made to fill
    /// a page. A drawing with shapes or words of its own is left alone:
    /// opening the one picture in it would lose the rest.
    static func wrappedImage(in svg: String) -> String? {
        let tags = svg.matches(of: /<([A-Za-z][\w:.-]*)/).map { $0.1.lowercased() }
        let plain: Set<String> = ["svg", "g", "image", "title", "desc", "metadata"]
        guard tags.allSatisfy(plain.contains), tags.filter({ $0 == "image" }).count == 1 else { return nil }
        guard let match = svg.firstMatch(of: /<image\b[^>]*?\s(?:xlink:)?href\s*=\s*(?:"([^"]+)"|'([^']+)')/.ignoresCase()) else {
            return nil
        }
        return (match.1 ?? match.2).map { $0.replacingOccurrences(of: "&amp;", with: "&") }
    }
}

/// A book's picture on its own: pinch, double-click, or ⌘+ and ⌘− to zoom,
/// and a click to go back to the page.
struct BookImageViewer: View {
    let image: BookImage
    let publication: Publication

    @Environment(\.dismiss) private var dismiss
    @State private var picture: UIImage?
    @State private var hasFailed = false
    @State private var zoom = PageZoom()

    var body: some View {
        DarkViewer {
            if let picture {
                Zoomable(maxScale: 6, zoom: zoom, gestures: .none(click: { dismiss() })) {
                    AnimatedImage(image: picture, contentMode: .scaleAspectFit)
                }
                .accessibilityElement()
                .accessibilityLabel(image.label ?? "Picture")
                .accessibilityAddTraits(.isImage)
            } else if hasFailed {
                Text("This picture can’t be opened.")
                    .textStyle(.callout)
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                ProgressView().tint(.white)
            }
        }
        .menuCommand(.biggerText, title: "Zoom In") { zoom.zoom(larger: true) }
        .menuCommand(.smallerText, title: "Zoom Out") { zoom.zoom(larger: false) }
        .menuCommand(.actualSize) { zoom.reset() }
        .menuLayer()
        .task { await load() }
    }

    private func load() async {
        guard let resource = publication.get(image.link), let data = await resource.readAll(upTo: 100 << 20) else {
            hasFailed = true
            return
        }
        // Enough for the deepest zoom to stay sharp, and no more: a
        // scanned plate can be a hundred megabytes once decoded.
        picture = await ClubPicture.decode(data, maxPixel: 4096)
        hasFailed = picture == nil
    }
}
