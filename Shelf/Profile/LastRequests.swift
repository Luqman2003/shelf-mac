import Foundation

/// What is sent as Shelf quits, which it does as soon as it has said so.
enum LastRequests {
    /// Holds Shelf until these are done, but not for a server that is off.
    /// None may need the main thread, which this keeps waiting.
    static func wait(for sent: [Task<Void, Never>]) {
        guard !sent.isEmpty else { return }
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            for request in sent { await request.value }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 2)
    }
}

extension PlaceSync {
    /// Sends the places still waiting. They stay marked as waiting, and go
    /// again at the next launch in case these do not arrive.
    func sendQuitting(to sources: [CatalogSource]) -> [Task<Void, Never>] {
        guard isOn else { return [] }
        save()
        return sources.filter(isKnownToKeepPlaces).flatMap(batches).map { batch in
            Task.detached { try? await batch.send() }
        }
    }
}
