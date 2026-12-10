import DeckCore
import Foundation

/// The host's only internet requests (security.md 5.6, 5.7): allowed URLs only, no cookies or
/// cache, no redirects, a time limit, and the transfer stops once it passes `maxBytes`.
final class BoundedDownloader: NSObject, URLSessionDataDelegate {
    /// Spotify covers (security.md 5.6).
    static let artwork = BoundedDownloader(maxBytes: NowPlayingArtwork.maxBytes, timeout: 5,
                                           isAllowed: PlaybackApp.isAllowedArtworkURL)
    /// Open-Meteo geocoding and forecasts (security.md 5.7).
    static let weather = BoundedDownloader(maxBytes: OpenMeteo.maxBytes, timeout: 10, isAllowed: OpenMeteo.isAllowed)

    private let maxBytes: Int
    private let timeout: TimeInterval
    private let isAllowed: (URL) -> Bool

    init(maxBytes: Int, timeout: TimeInterval, isAllowed: @escaping (URL) -> Bool) {
        self.maxBytes = maxBytes
        self.timeout = timeout
        self.isAllowed = isAllowed
    }

    private struct Transfer {
        var data = Data()
        let completion: (Data?) -> Void
    }
    /// Touched only on the session's serial delegate queue.
    private var transfers: [Int: Transfer] = [:]
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        return q
    }()

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        return URLSession(configuration: config, delegate: self, delegateQueue: queue)
    }()

    /// Calls back on the main queue with the body, or nil.
    func get(_ url: URL, completion: @escaping (Data?) -> Void) {
        guard isAllowed(url) else { return completion(nil) }
        let task = session.dataTask(with: url)
        queue.addOperation {
            self.transfers[task.taskIdentifier] = Transfer { data in DispatchQueue.main.async { completion(data) } }
            task.resume()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let http = response as? HTTPURLResponse
        let ok = http?.statusCode == 200 && response.expectedContentLength <= Int64(maxBytes)
        completionHandler(ok ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard var t = transfers[dataTask.taskIdentifier] else { return }
        t.data.append(data)
        transfers[dataTask.taskIdentifier] = t
        if t.data.count > maxBytes { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let t = transfers.removeValue(forKey: task.taskIdentifier) else { return }
        let ok = error == nil && !t.data.isEmpty && t.data.count <= maxBytes
        t.completion(ok ? t.data : nil)
    }

    /// No redirects: the cover must come from the allowed host itself.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
