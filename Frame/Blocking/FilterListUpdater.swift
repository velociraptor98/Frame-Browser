import Foundation

/// Downloads newer filter lists: over HTTPS, without cookies, and only from each list's own host.
nonisolated enum FilterListUpdater {
    static let interval: TimeInterval = 24 * 60 * 60
    static let maximumBytes = 20 * 1024 * 1024

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 30
        return URLSession(configuration: configuration)
    }()

    enum Result { case changed, unchanged, failed }

    @concurrent
    static func update() async -> Result {
        var changed = false, failed = false
        for list in FilterList.allCases {
            guard let text = await download(list) else { failed = true; continue }
            guard FilterList.version(of: text) > FilterList.version(of: list.text ?? "") else { continue }
            do {
                try list.save(text)
                changed = true
            } catch { failed = true }
        }
        return changed ? .changed : failed ? .failed : .unchanged
    }

    private static func download(_ list: FilterList) async -> String? {
        guard let (bytes, response) = try? await session.bytes(from: list.source, delegate: SameHost(list.source)),
              (response as? HTTPURLResponse)?.statusCode == 200, response.expectedContentLength < Int64(maximumBytes)
        else { return nil }
        var data = Data()
        data.reserveCapacity(4 * 1024 * 1024)
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count >= maximumBytes { return nil } // rather than filling the disk
            }
        } catch { return nil }
        guard let text = String(data: data, encoding: .utf8), FilterList.isPlausible(text) else { return nil }
        return text
    }

    private final class SameHost: NSObject, URLSessionTaskDelegate {
        private let source: URL
        init(_ source: URL) { self.source = source }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? {
            request.url?.scheme == "https" && request.url?.asciiHost == source.asciiHost ? request : nil
        }
    }
}
