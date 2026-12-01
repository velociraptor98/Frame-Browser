import Foundation
import Synchronization

/// Downloads a small file, and gives up on anything larger or other than a success.
///
/// Not with `URLSession.bytes`: unless read to its end, that leaks its task and connection, even
/// when cancelled.
nonisolated final class LimitedDownload: NSObject, URLSessionDataDelegate, Sendable {
    private struct State {
        var data = Data()
        var continuation: CheckedContinuation<Data?, Never>?
        /// A cancelled task can end before anyone waits for it.
        var hasEnded = false
    }

    private let maximumBytes: Int
    private let allowsRedirect: @Sendable (URL) -> Bool
    private let state = Mutex(State())

    private init(maximumBytes: Int, allowsRedirect: @escaping @Sendable (URL) -> Bool) {
        self.maximumBytes = maximumBytes
        self.allowsRedirect = allowsRedirect
    }

    static func data(
        from url: URL, session: URLSession, maximumBytes: Int, allowsRedirect: @escaping @Sendable (URL) -> Bool
    ) async -> Data? {
        let download = LimitedDownload(maximumBytes: maximumBytes, allowsRedirect: allowsRedirect)
        let task = session.dataTask(with: url)
        task.delegate = download
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let hasEnded = download.state.withLock {
                    if !$0.hasEnded { $0.continuation = continuation }
                    return $0.hasEnded
                }
                if hasEnded { continuation.resume(returning: nil) } else { task.resume() }
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(request.url.map(allowsRedirect) == true ? request : nil)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let isWanted = (response as? HTTPURLResponse)?.statusCode == 200
            && response.expectedContentLength <= Int64(maximumBytes) // -1 when unknown
        completionHandler(isWanted ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        let fits = state.withLock {
            guard $0.data.count + chunk.count <= maximumBytes else { return false }
            $0.data.append(chunk)
            return true
        }
        if !fits { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let (continuation, data) = state.withLock { state in
            defer { state = State(hasEnded: true) }
            return (state.continuation, state.data)
        }
        continuation?.resume(returning: error == nil ? data : nil)
    }
}
