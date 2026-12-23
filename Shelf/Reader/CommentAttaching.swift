import AVFoundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// A movie from the photo library, copied somewhere it can be read
/// after the picker has let go of it.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

/// Something waiting to go with the comment being written. Photos and videos
/// are sent when the comment is, to whichever group it goes to: an upload
/// belongs to one group, and the group can still change.
struct PendingAttachment: Identifiable {
    enum Content {
        case gif(CommentAttachment)
        case photo(Data, width: Int, height: Int)
        case video(URL, width: Int?, height: Int?, duration: Double)
    }

    let id = UUID()
    let content: Content
    let preview: UIImage?

    var isVideo: Bool { if case .video = content { true } else { false } }

    /// What a group's server takes.
    struct Limits {
        let bytes: Int
        let seconds: Double

        init(_ features: GroupState.Features?) {
            bytes = Int((features?.maxUploadMB ?? 25) * 1_048_576)
            seconds = features?.maxVideoSeconds ?? 60
        }

        func check(bytes size: Int) throws {
            if size > bytes { throw Refusal.tooBig(bytes / 1_048_576) }
        }
    }

    enum Refusal: LocalizedError {
        case unreadable
        case tooBig(Int)
        case tooLong(Int)

        var errorDescription: String? {
            switch self {
            case .unreadable: "Couldn’t open that photo or video. Try another."
            case let .tooBig(megabytes): "Photos and videos can be up to \(megabytes) MB."
            case let .tooLong(seconds): "Videos can be up to \(seconds) seconds."
            }
        }
    }

    // MARK: Reading

    /// From the photo library.
    static func load(_ item: PhotosPickerItem, limits: Limits) async throws -> PendingAttachment {
        if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
            guard let picked = try? await item.loadTransferable(type: PickedMovie.self) else { throw Refusal.unreadable }
            defer { try? FileManager.default.removeItem(at: picked.url) }
            return try await video(picked.url, limits: limits)
        }
        guard let data = try? await item.loadTransferable(type: Data.self) else { throw Refusal.unreadable }
        return try photo(data, limits: limits)
    }

    /// From a file chosen in the open panel, which the sandbox lends us only
    /// while it is being read.
    static func load(file: URL, limits: Limits) async throws -> PendingAttachment {
        let isLent = file.startAccessingSecurityScopedResource()
        defer { if isLent { file.stopAccessingSecurityScopedResource() } }
        if UTType(filenameExtension: file.pathExtension)?.conforms(to: .movie) == true {
            return try await video(file, limits: limits)
        }
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { throw Refusal.unreadable }
        return try photo(data, limits: limits)
    }

    /// A photo is redrawn as a JPEG no more than 2,048 pixels across, which
    /// also leaves behind where it was taken.
    private static func photo(_ data: Data, limits: Limits) throws -> PendingAttachment {
        guard let image = UIImage(data: data) else { throw Refusal.unreadable }
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let scale = min(1, 2048 / max(pixels.width, pixels.height, 1))
        let size = CGSize(width: (pixels.width * scale).rounded(), height: (pixels.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let drawn = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let jpeg = drawn.jpegData(compressionQuality: 0.85) else { throw Refusal.unreadable }
        try limits.check(bytes: jpeg.count)
        return PendingAttachment(content: .photo(jpeg, width: Int(size.width), height: Int(size.height)), preview: drawn)
    }

    private static func video(_ original: URL, limits: Limits) async throws -> PendingAttachment {
        let seconds = (try? await AVURLAsset(url: original).load(.duration)).map(CMTimeGetSeconds) ?? 0
        guard seconds <= limits.seconds + 0.5 else { throw Refusal.tooLong(Int(limits.seconds)) }
        guard let movie = await withoutPlace(original) else { throw Refusal.unreadable }
        do {
            try limits.check(bytes: movie.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        } catch {
            try? FileManager.default.removeItem(at: movie)
            throw error
        }

        let asset = AVURLAsset(url: movie)
        var shape: CGSize?
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let (size, turn) = try? await track.load(.naturalSize, .preferredTransform) {
            shape = CGRect(origin: .zero, size: size).applying(turn).size
        }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 240)
        let poster = try? await generator.image(at: .zero).image
        return PendingAttachment(
            content: .video(
                movie,
                width: shape.map { Int($0.width.rounded()) },
                height: shape.map { Int($0.height.rounded()) },
                duration: seconds
            ),
            preview: poster.map(UIImage.init(cgImage:))
        )
    }

    /// A copy of a video without where it was filmed, or anything else
    /// Apple counts as not for sharing. A photo loses its place by being
    /// redrawn; a video is copied as it is, less that. Nil if it cannot
    /// be copied, which is then a video that cannot be sent.
    private static func withoutPlace(_ url: URL) async -> URL? {
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else { return nil }
        let type: AVFileType = url.pathExtension.lowercased() == "mp4" ? .mp4 : .mov
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(type == .mp4 ? "mp4" : "mov")
        session.metadataItemFilter = .forSharing()
        do {
            try await session.export(to: copy, as: type)
        } catch {
            try? FileManager.default.removeItem(at: copy)
            return nil
        }
        return copy
    }

    /// Sends it to `group`'s server and returns what to attach. A GIF
    /// needs no sending: it is a Giphy id.
    func upload(to group: Membership) async throws -> CommentAttachment {
        let client = ClubClient(host: group.host)
        switch content {
        case let .gif(attachment):
            return attachment
        case let .photo(data, width, height):
            return try await client.upload(data, clubID: group.clubID, token: group.token, width: width, height: height, duration: nil)
        case let .video(url, width, height, duration):
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            return try await client.upload(data, clubID: group.clubID, token: group.token, width: width, height: height, duration: duration)
        }
    }

    /// Lets go of a video's copy once it has been sent.
    func discard() {
        if case let .video(url, _, _, _) = content { try? FileManager.default.removeItem(at: url) }
    }
}

/// A picture waiting to be sent, with an x to take it off again.
struct PendingTile: View {
    let item: PendingAttachment
    let source: MediaSource?
    let palette: ReaderPalette
    let remove: () -> Void

    @State private var image: UIImage?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ZStack(alignment: .bottomLeading) {
                Rectangle().fill(palette.fill)
                if let shown = item.preview ?? image {
                    AnimatedImage(image: shown)
                }
                if item.isVideo {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.white)
                        .padding(5)
                        .background(.black.opacity(0.5), in: Circle())
                        .padding(4)
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            Button(action: remove) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(.black.opacity(0.6), in: Circle())
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.drawn(in: Circle()))
            .offset(x: 9, y: -9)
            .accessibilityLabel("Remove")
        }
        .task(id: item.id) {
            guard item.preview == nil, case let .gif(attachment) = item.content,
                  let source, let url = source.url(for: attachment),
                  let data = await ClubMediaCache.shared.data(for: url, token: source.token)
            else { return }
            image = await ClubPicture.decode(data, maxPixel: 168)
        }
    }
}
