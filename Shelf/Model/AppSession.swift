import Foundation

extension URLSession {
    /// The session for every request the app makes.
    static let app: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = UnsignedCache(memoryCapacity: 8 << 20, diskCapacity: 100 << 20)
        return URLSession(configuration: configuration)
    }()
}

/// A cache that leaves the sign-in out of what it keeps. `URLCache`
/// writes a request's headers to disk with its answer, and one of them
/// is the password or token.
final class UnsignedCache: URLCache, @unchecked Sendable {
    override func storeCachedResponse(_ response: CachedURLResponse, for request: URLRequest) {
        super.storeCachedResponse(response, for: Self.unsigned(request))
    }

    override func storeCachedResponse(_ response: CachedURLResponse, for task: URLSessionDataTask) {
        guard let request = task.currentRequest else { return }
        super.storeCachedResponse(response, for: Self.unsigned(request))
    }

    private static func unsigned(_ request: URLRequest) -> URLRequest {
        var request = request
        request.setValue(nil, forHTTPHeaderField: "Authorization")
        return request
    }
}
