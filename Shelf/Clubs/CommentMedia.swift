import AVKit
import ImageIO
import SwiftUI
import UIKit

// Photos, videos and GIFs on comments.
//
// Every one of them lives on the group's own server and is handed only
// to members, so nothing here is a bare link: each fetch carries the
// member token, the way `CatalogImage` signs a catalog's covers. GIFs
// come through the same server too, which fetches them from Giphy, so
// a Mac in a group only ever talks to its host.

/// The files themselves, kept in memory for as long as there is room.
actor ClubMediaCache {
    static let shared = ClubMediaCache()

    private let cache = NSCache<NSURL, NSData>()
    private var running: [URL: Task<Data?, Never>] = [:]

    private init() {
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    /// The file at `url`, fetched once however many views ask at once.
    func data(for url: URL, token: String) async -> Data? {
        if let hit = cache.object(forKey: url as NSURL) { return hit as Data }
        if let task = running[url] { return await task.value }
        let task = Task<Data?, Never> {
            var request = URLRequest(url: url)
            request.timeoutInterval = 30
            request.setValue("Bearer \(token)", forHTTPHeaderField: "authorization")
            guard let (data, response) = try? await URLSession.app.data(for: request),
                  let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode)
            else { return nil }
            return data
        }
        running[url] = task
        let data = await task.value
        running[url] = nil
        if let data { cache.setObject(data as NSData, forKey: url as NSURL, cost: data.count) }
        return data
    }
}

enum ClubPicture {
    /// A still, or every frame of a GIF, scaled down to `maxPixel` on
    /// the long side. Off the main thread: a GIF is dozens of frames.
    static func decode(_ data: Data, maxPixel: CGFloat) async -> UIImage? {
        let still = await MainActor.run { UIAccessibility.isReduceMotionEnabled }
        return await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            ]
            let count = CGImageSourceGetCount(source)
            // Still, for one frame, and for anyone who has asked the
            // Mac to keep things from moving.
            if count <= 1 || still {
                guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
                return UIImage(cgImage: image)
            }
            var frames: [UIImage] = []
            var duration = 0.0
            for index in 0 ..< min(count, 120) {
                guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else { continue }
                frames.append(UIImage(cgImage: image))
                duration += delay(of: source, at: index)
            }
            return UIImage.animatedImage(with: frames, duration: duration > 0 ? duration : Double(frames.count) / 12)
        }.value
    }

    /// How long a GIF holds one frame. Browsers treat anything under
    /// two hundredths as a tenth, and so does this.
    private static func delay(of source: CGImageSource, at index: Int) -> Double {
        guard
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
            let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        else { return 0.1 }
        let delay = (gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
            ?? (gif[kCGImagePropertyGIFDelayTime] as? Double)
            ?? 0.1
        return delay < 0.02 ? 0.1 : delay
    }

    /// A video's first frame. The server answers byte ranges, so only
    /// the start of the file is fetched.
    static func poster(of url: URL, token: String) async -> UIImage? {
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": ["Authorization": "Bearer \(token)"]])
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        guard let image = try? await generator.image(at: .zero).image else { return nil }
        return UIImage(cgImage: image)
    }

    static func playerItem(for url: URL, token: String) -> AVPlayerItem {
        AVPlayerItem(asset: AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": ["Authorization": "Bearer \(token)"]]))
    }
}

/// A `UIImageView`, because SwiftUI's `Image` shows only the first
/// frame of an animated image.
struct AnimatedImage: UIViewRepresentable {
    let image: UIImage
    var contentMode: UIView.ContentMode = .scaleAspectFill

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.clipsToBounds = true
        // The frame comes from SwiftUI; the picture's own size must
        // not push it around.
        for axis in [NSLayoutConstraint.Axis.horizontal, .vertical] {
            view.setContentHuggingPriority(.defaultLow, for: axis)
            view.setContentCompressionResistancePriority(.defaultLow, for: axis)
        }
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        view.contentMode = contentMode
        if view.image !== image { view.image = image }
    }
}

/// Where an attachment's file is, and the token that opens it.
struct MediaSource: Hashable {
    let host: URL
    let token: String

    func url(for attachment: CommentAttachment) -> URL? {
        ClubClient(host: host).url(for: attachment)
    }
}

/// One photo, video or GIF on a comment: a tile in the page's quiet
/// fill until it arrives, then the picture, cropped to the tile. A GIF
/// is marked GIF in its corner and a video carries a play button, as
/// the design draws them. A click opens it on its own, with the comment's
/// others either side.
struct CommentAttachmentView: View {
    let attachments: [CommentAttachment]
    let index: Int
    let source: MediaSource
    let palette: ReaderPalette
    let width: CGFloat
    let height: CGFloat

    @State private var image: UIImage?
    @State private var failed = false
    @State private var viewing = false

    private var attachment: CommentAttachment { attachments[index] }

    var body: some View {
        Button { viewing = true } label: { tile }
            .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: 12)))
            .accessibilityLabel(attachment.isGIF ? "GIF" : attachment.isVideo ? "Video" : "Photo")
            .task(id: attachment.id) { await load() }
            .cover(isPresented: $viewing) {
                MediaViewer(attachments: attachments, index: index, source: source)
            }
    }

    private var tile: some View {
        ZStack(alignment: .bottomLeading) {
            Rectangle().fill(palette.fill)
            if let image {
                AnimatedImage(image: image)
            } else if failed {
                Image(systemName: attachment.isVideo ? "video" : "photo")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(palette.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if attachment.isVideo {
                Image(systemName: "play.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(.black.opacity(0.45), in: Circle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if attachment.isGIF {
                Text("GIF")
                    .font(Token.sans(10, 540))
                    .tracking(0.5)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 5))
                    .padding(8)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .contentShape(RoundedRectangle(cornerRadius: 12))
    }

    private func load() async {
        guard let url = source.url(for: attachment) else {
            failed = true
            return
        }
        if attachment.isVideo {
            image = await ClubPicture.poster(of: url, token: source.token)
        } else if let data = await ClubMediaCache.shared.data(for: url, token: source.token) {
            image = await ClubPicture.decode(data, maxPixel: max(width, height) * 3)
        }
        failed = image == nil
    }
}

/// A comment's photos, GIFs and videos, one at a time. ← and → go between
/// them.
struct MediaViewer: View {
    let attachments: [CommentAttachment]
    @State var index: Int
    let source: MediaSource

    var body: some View {
        DarkViewer(keys: [
            HeldKey(input: UIKeyCommand.inputLeftArrow) { show(index - 1) },
            HeldKey(input: UIKeyCommand.inputRightArrow) { show(index + 1) },
        ]) {
            MediaView(attachment: attachments[index], source: source)
                .id(index)
            if attachments.count > 1 {
                HStack {
                    arrow("chevron.left", "Previous", to: index - 1)
                    Spacer()
                    arrow("chevron.right", "Next", to: index + 1)
                }
                .padding(.horizontal, 20)
            }
        }
        .menuLayer()
    }

    @ViewBuilder
    private func arrow(_ symbol: String, _ label: String, to next: Int) -> some View {
        if attachments.indices.contains(next) {
            RoundButton(systemImage: symbol, label: label, style: .glass, size: 44) { show(next) }
        }
    }

    private func show(_ next: Int) {
        if attachments.indices.contains(next) { index = next }
    }
}

private struct MediaView: View {
    let attachment: CommentAttachment
    let source: MediaSource

    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var hasFailed = false

    var body: some View {
        Group {
            if let player {
                VideoPlayer(player: player)
                    .onAppear { player.play() }
            } else if let image {
                AnimatedImage(image: image, contentMode: .scaleAspectFit)
            } else if hasFailed {
                Text("This picture can’t be opened.")
                    .textStyle(.callout)
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                ProgressView().tint(.white)
            }
        }
        .task { await load() }
        .onDisappear { player?.pause() }
    }

    private func load() async {
        guard let url = source.url(for: attachment) else {
            hasFailed = true
            return
        }
        if attachment.isVideo {
            player = AVPlayer(playerItem: ClubPicture.playerItem(for: url, token: source.token))
        } else {
            if let data = await ClubMediaCache.shared.data(for: url, token: source.token) {
                image = await ClubPicture.decode(data, maxPixel: 2048)
            }
            hasFailed = image == nil
        }
    }
}
