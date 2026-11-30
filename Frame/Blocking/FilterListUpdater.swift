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
        guard let (file, response) = try? await session.download(from: list.source, delegate: SameHost(list.source)) else { return nil }
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < maximumBytes,
              let text = try? String(contentsOf: file, encoding: .utf8), FilterList.isPlausible(text)
        else { return nil }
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
