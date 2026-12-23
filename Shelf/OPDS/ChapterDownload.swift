import Foundation

extension LibraryStore {
    enum DownloadError: LocalizedError {
        case noSource

        var errorDescription: String? { "This chapter can’t be downloaded." }
    }

    /// Downloads a chapter the library knows about but has no file for, and
    /// returns it with the file. It keeps its place: only
    /// `downloadedFilename` changes.
    @MainActor
    func download(_ work: Work) async throws -> Work {
        guard let url = work.acquisitionURL, let source = source(matching: url) else { throw DownloadError.noSource }
        let name = OPDSClient.filename(for: work, url: url)
        var updated = self.work(id: work.id) ?? work
        updated.downloadedFilename = try await OPDSClient(source: source).download(from: url, named: name)
        update(updated)
        return updated
    }
}
