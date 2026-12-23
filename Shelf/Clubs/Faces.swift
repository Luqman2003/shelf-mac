import CryptoKit
import SwiftUI
import UIKit

// The photos members and groups are drawn with.
//
// A photo lives on the group's own server and is handed only to its
// members, so it is asked for with the member token, like a photo on a
// comment. Its id never names another picture, so once fetched it is
// kept: a face is on nearly every row of a group's screens.

/// Where one photo is, and the token that opens it.
struct FaceRef: Hashable {
    let host: URL
    let token: String
    let id: String

    var url: URL? { URL(string: "club/media/\(id)", relativeTo: host) }

    /// Hashed, because the id comes from someone else's server and this
    /// becomes a file name.
    var fileName: String {
        SHA256.hash(data: Data("\(host.absoluteString)|\(id)".utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Faces already fetched: in memory, and in Caches for the next launch.
@MainActor
final class FaceCache {
    static let shared = FaceCache()

    private let memory = NSCache<NSString, UIImage>()
    private var running: [String: Task<UIImage?, Never>] = [:]

    private init() {
        memory.countLimit = 200
    }

    private static var folder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("faces")
    }

    func held(_ ref: FaceRef) -> UIImage? {
        memory.object(forKey: ref.fileName as NSString)
    }

    func image(_ ref: FaceRef) async -> UIImage? {
        let name = ref.fileName
        if let hit = held(ref) { return hit }
        if let task = running[name] { return await task.value }
        let file = Self.folder.appendingPathComponent(name)
        let task = Task<UIImage?, Never> {
            if let data = await Task.detached(operation: { try? Data(contentsOf: file) }).value,
               let image = await ClubPicture.decode(data, maxPixel: 600) {
                return image
            }
            guard let url = ref.url,
                  let data = await ClubMediaCache.shared.data(for: url, token: ref.token),
                  let image = await ClubPicture.decode(data, maxPixel: 600)
            else { return nil }
            try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            return image
        }
        running[name] = task
        let image = await task.value
        running[name] = nil
        if let image { memory.setObject(image, forKey: name as NSString) }
        return image
    }

    /// Yours, just chosen: shown at once instead of fetched back.
    func keep(_ image: UIImage, data: Data, as ref: FaceRef) {
        memory.setObject(image, forKey: ref.fileName as NSString)
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try? data.write(to: Self.folder.appendingPathComponent(ref.fileName), options: .atomic)
    }
}

/// A photo from a group's server, or `fallback` until it is here and
/// wherever there is none.
struct FacePhoto<Fallback: View>: View {
    let ref: FaceRef?
    @ViewBuilder var fallback: Fallback

    @State private var loaded: (ref: FaceRef, image: UIImage)?

    var body: some View {
        Group {
            if let image {
                Color.clear
                    .overlay { Image(uiImage: image).resizable().scaledToFill() }
                    .clipped()
            } else {
                fallback
            }
        }
        .task(id: ref) {
            guard let ref, image == nil, let fetched = await FaceCache.shared.image(ref) else { return }
            loaded = (ref, fetched)
        }
    }

    private var image: UIImage? {
        guard let ref else { return nil }
        if let loaded, loaded.ref == ref { return loaded.image }
        return FaceCache.shared.held(ref)
    }
}

/// Somebody in a group, or the group itself, as a circle is drawn for
/// them.
struct Face: Hashable {
    let index: Int
    var initials: String?
    var photo: FaceRef?
    var isYou = false
}

extension Membership {
    func photoRef(_ id: String?) -> FaceRef? {
        guard let id, !token.isEmpty else { return nil }
        return FaceRef(host: host, token: token, id: id)
    }

    /// The group as a circle: its photo, else its colour and initials.
    var face: Face {
        Face(
            index: color ?? Identity.fallback(for: clubName),
            initials: ColourDot.initials(clubName),
            photo: photoRef(photo)
        )
    }
}

extension ClubStore {
    /// Whether this group's server keeps photos of people and groups.
    func takesPhotos(_ id: Membership.ID) -> Bool { features[id]?.photos == true }

    /// A member as a circle.
    ///
    /// On a server that keeps photos you are drawn as the others see
    /// you. An older one can't show them your photo, so there the one on
    /// this Mac stands in, as it did before groups had photos.
    func face(of name: String, color: Int?, photo: String?, isYou: Bool, in membership: Membership, initials: Bool = true) -> Face {
        Face(
            index: color ?? Identity.fallback(for: name),
            initials: initials ? ColourDot.initials(name) : nil,
            photo: membership.photoRef(photo),
            isYou: isYou && !takesPhotos(membership.id)
        )
    }

    func face(_ reader: GroupBook.Reader, in membership: Membership, initials: Bool = true) -> Face {
        face(of: reader.displayName, color: reader.color, photo: reader.photo, isYou: reader.isYou, in: membership, initials: initials)
    }

    func face(_ member: ClubMember, in membership: Membership, initials: Bool = true) -> Face {
        face(of: member.displayName, color: member.color, photo: member.photo, isYou: member.isYou, in: membership, initials: initials)
    }

    /// By colour alone where there is no photo: the design draws the
    /// people in a conversation without initials.
    func face(_ comment: ClubComment, in membership: Membership) -> Face {
        face(of: comment.author, color: comment.color, photo: comment.photo, isYou: comment.isMine, in: membership, initials: false)
    }

    /// You, in this group.
    func yourFace(in membership: Membership, initials: Bool = false) -> Face {
        if let you = members[membership.id]?.first(where: \.isYou) { return face(you, in: membership, initials: initials) }
        return Face(
            index: Profile.color(in: self),
            initials: initials ? ColourDot.initials(membership.displayName) : nil,
            isYou: !takesPhotos(membership.id)
        )
    }

    // MARK: Choosing one

    /// Sends a photo for you in this group, or takes yours off (nil).
    @discardableResult
    func setYourPhoto(_ image: UIImage?, in membership: Membership) async throws -> GroupState {
        let id = try await sendFace(image, in: membership)
        let state = try await ClubClient(host: membership.host)
            .setYourPhoto(id, clubID: membership.clubID, token: membership.token)
        apply(state, to: membership.id)
        return state
    }

    /// The group's own photo. Host only.
    @discardableResult
    func setGroupPhoto(_ image: UIImage?, in membership: Membership) async throws -> GroupState {
        let id = try await sendFace(image, in: membership)
        let state = try await ClubClient(host: membership.host)
            .setGroupPhoto(id, clubID: membership.clubID, token: membership.token)
        apply(state, to: membership.id)
        return state
    }

    /// The photos chosen while joining or starting a group, sent once
    /// there is a membership to send them with. The group is open by
    /// then, so one that fails is not worth stopping for: Group settings
    /// has the same choice.
    func sendFirstPhotos(yours: UIImage?, group: UIImage? = nil, to id: Membership.ID) {
        guard yours != nil || group != nil, let membership = memberships.first(where: { $0.id == id }) else { return }
        Task {
            _ = try? await refresh(membership)
            guard takesPhotos(id) else { return }
            if let group { _ = try? await setGroupPhoto(group, in: membership) }
            if let yours { _ = try? await setYourPhoto(yours, in: membership) }
        }
    }

    private func sendFace(_ image: UIImage?, in membership: Membership) async throws -> String? {
        guard let image, let square = ProfilePhoto.square(image) else { return nil }
        let side = Int(square.image.size.width)
        let sent = try await ClubClient(host: membership.host).upload(
            square.data, clubID: membership.clubID, token: membership.token,
            width: side, height: side, duration: nil
        )
        if let ref = membership.photoRef(sent.id) { FaceCache.shared.keep(square.image, data: square.data, as: ref) }
        return sent.id
    }

    /// Your profile photo has changed: the groups that know you by your
    /// profile get the new one.
    ///
    /// Only those. A group you joined under another name, or before
    /// photos were sent anywhere, never hears of it.
    func shareProfilePhoto() {
        let image = ProfilePhoto.shared.image
        for membership in memberships where membership.usesProfile == true && !membership.needsRejoining {
            Task { try? await setYourPhoto(image, in: membership) }
        }
    }
}
