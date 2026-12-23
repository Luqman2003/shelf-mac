import PhotosUI
import SwiftUI
import UIKit

/// Your photo, from first launch's "Make it yours" or Settings ›
/// Profile: a small JPEG beside the library. It goes to a group's server
/// only where you chose to be known by your profile (`usesProfile`), and
/// nowhere else. Your colour and initials stay the fallback.
@MainActor @Observable
final class ProfilePhoto {
    static let shared = ProfilePhoto(folder: Paths.support)

    private(set) var image: UIImage?
    /// A new photo, for the iCloud copy.
    @ObservationIgnored var changed: (() -> Void)?

    private let folder: URL
    private var file: URL { folder.appendingPathComponent("profile-photo.jpg") }

    /// The copy for the iCloud profile: smaller, since the whole profile
    /// has to fit in one record. Written once beside the photo, so the
    /// same photo is always the same bytes and an unchanged profile is
    /// not saved again.
    private var backupFile: URL { folder.appendingPathComponent("profile-photo-backup.jpg") }

    var backupData: Data? {
        guard image != nil else { return nil }
        if let data = try? Data(contentsOf: backupFile) { return data }
        guard let original = try? Data(contentsOf: file), let picked = UIImage(data: original),
              let small = Self.square(picked, side: 240, quality: 0.75)
        else { return nil }
        try? small.data.write(to: backupFile, options: .atomic)
        return small.data
    }

    init(folder: URL) {
        self.folder = folder
        if let data = try? Data(contentsOf: file) { image = UIImage(data: data) }
    }

    /// Takes a picked photo: squared from its middle and made small
    /// enough to draw at any size the app shows you at. False when the
    /// picked file is not an image.
    @discardableResult
    func set(_ data: Data) -> Bool {
        guard let picked = UIImage(data: data) else { return false }
        return set(picked)
    }

    /// Takes a photo already moved and scaled (or any image): squared
    /// from its middle, at most 600 points a side.
    @discardableResult
    func set(_ picked: UIImage) -> Bool {
        guard let square = Self.square(picked) else { return false }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? square.data.write(to: file, options: .atomic)
        try? FileManager.default.removeItem(at: backupFile)
        image = square.image
        changed?()
        return true
    }

    /// The photo another device chose, from the iCloud copy. Kept as it
    /// came: made into a JPEG again it would look like a new photo, and be
    /// sent back.
    func receive(_ data: Data) {
        guard data != backupData, let received = UIImage(data: data) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        try? data.write(to: backupFile, options: .atomic)
        image = received
    }

    /// Squared from its middle, at most 600 points a side, with the JPEG
    /// that is written or sent.
    static func square(_ picked: UIImage, side limit: CGFloat = 600, quality: CGFloat = 0.85) -> (image: UIImage, data: Data)? {
        let side = min(picked.size.width, picked.size.height)
        let target = min(side, limit)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let squared = UIGraphicsImageRenderer(size: CGSize(width: target, height: target), format: format).image { _ in
            let scale = target / side
            let drawn = CGSize(width: picked.size.width * scale, height: picked.size.height * scale)
            picked.draw(in: CGRect(
                x: (target - drawn.width) / 2, y: (target - drawn.height) / 2,
                width: drawn.width, height: drawn.height
            ))
        }
        guard side > 0, let jpeg = squared.jpegData(compressionQuality: quality) else { return nil }
        return (squared, jpeg)
    }

    /// Loads what the photo picker handed back.
    func take(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self) else { return }
        set(data)
    }
}

/// You, as a circle: your photo, or your colour with your initials when
/// there is none.
struct YouDot: View {
    let index: Int
    let name: String
    var size: CGFloat = 34

    var body: some View {
        ColourDot(index: index, initials: ColourDot.initials(name.isEmpty ? "?" : name), size: size, isYou: true)
    }
}
