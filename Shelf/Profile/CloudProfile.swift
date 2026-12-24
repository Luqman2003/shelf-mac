import CloudKit
import Foundation

/// Where the copy your devices share is kept. The tests keep theirs in
/// memory.
protocol ProfileCloud {
    /// Whose iCloud this is, or nil when signed out.
    func account() async throws -> String?
    func fetch() async throws -> CloudProfile.Copy?
    /// Saves over `previous`, or as the first copy. Throws
    /// `changedMeanwhile` rather than write over a copy not seen yet.
    func save(_ data: Data, over previous: CloudProfile.Copy?) async throws -> CloudProfile.Copy
    func delete() async throws
}

/// The profile's copy in the reader's own iCloud, or the library's: one
/// record in the private database, which only their Apple account can open.
///
/// CloudKit rather than iCloud's key-value store, which is simpler but
/// never says whether a copy was made. A backup that cannot tell you it
/// failed is worse than none.
struct CloudProfile: ProfileCloud {
    struct Copy {
        let data: Data
        let savedAt: Date
        /// Changes with every save, by any device.
        let tag: String?
        fileprivate var record: CKRecord?
    }

    enum Problem: LocalizedError {
        case tooBig
        /// Another device saved between this one's look and its save.
        case changedMeanwhile
        case unreadable

        var errorDescription: String? {
            switch self {
            case .tooBig: "There is too much here for iCloud to keep."
            case .changedMeanwhile: "Another device was saving at the same time. Try again."
            case .unreadable: "Shelf can’t read the copy in iCloud. Update Shelf, or turn this off and delete the copy."
            }
        }
    }

    /// Nil in a build signed without iCloud, whose Info.plist names no
    /// container. Asking CloudKit for one there ends the app.
    static var available: CloudProfile? { named("profile") }
    /// The library's copy, kept apart; see `LibrarySync`.
    static var library: CloudProfile? { named("library") }

    private static func named(_ name: String) -> CloudProfile? {
        guard let container = Bundle.main.object(forInfoDictionaryKey: "ShelfCloudContainer") as? String,
              !container.isEmpty
        else { return nil }
        return CloudProfile(container: CKContainer(identifier: container), recordID: CKRecord.ID(recordName: name))
    }

    private let container: CKContainer
    private let recordID: CKRecord.ID
    /// CloudKit takes a megabyte per record, its own bookkeeping included.
    private static let limit = 900_000

    func account() async throws -> String? {
        guard try await container.accountStatus() == .available else { return nil }
        return try await container.userRecordID().recordName
    }

    func fetch() async throws -> Copy? {
        do {
            return try copy(of: await container.privateCloudDatabase.record(for: recordID))
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    func save(_ data: Data, over previous: Copy?) async throws -> Copy {
        let packed = try (data as NSData).compressed(using: .zlib) as Data
        guard packed.count < Self.limit else { throw Problem.tooBig }
        let record = previous?.record ?? CKRecord(recordType: "Profile", recordID: recordID)
        // Encrypted: whom you blocked and what you wrote is in here.
        record.encryptedValues["body"] = packed
        do {
            let saved = try await container.privateCloudDatabase.modifyRecords(
                saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged
            ).saveResults[recordID]?.get()
            guard let saved else { throw CKError(.internalError) }
            return Copy(data: data, savedAt: saved.modificationDate ?? .now, tag: saved.recordChangeTag, record: saved)
        } catch let error as CKError where error.code == .serverRecordChanged {
            throw Problem.changedMeanwhile
        }
    }

    func delete() async throws {
        do {
            _ = try await container.privateCloudDatabase.deleteRecord(withID: recordID)
        } catch let error as CKError where error.code == .unknownItem {}
    }

    private func copy(of record: CKRecord) throws -> Copy {
        guard let packed = record.encryptedValues["body"] as? Data else { throw Problem.unreadable }
        return Copy(
            data: try (packed as NSData).decompressed(using: .zlib) as Data,
            savedAt: record.modificationDate ?? .now,
            tag: record.recordChangeTag,
            record: record
        )
    }

    /// What went wrong, as the Backup section says it.
    static func sentence(for error: Error) -> String {
        guard let error = error as? CKError else { return error.localizedDescription }
        return switch error.code {
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy:
            "Can’t reach iCloud. Shelf will try again next time you open it."
        case .notAuthenticated, .accountTemporarilyUnavailable:
            "Your iCloud account needs attention in System Settings."
        case .quotaExceeded:
            "Your iCloud storage is full."
        default:
            "Couldn’t back up to iCloud. Try again later. (Error \(error.code.rawValue))"
        }
    }
}
