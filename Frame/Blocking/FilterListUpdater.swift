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
        let source = list.source
        let data = await LimitedDownload.data(from: source, session: session, maximumBytes: maximumBytes) {
            $0.scheme == "https" && $0.asciiHost == source.asciiHost
        }
        guard let data else { return nil }
        guard let text = String(data: data, encoding: .utf8), FilterList.isPlausible(text) else { return nil }
        return text
    }
}
