import Foundation
import ImageIO
import UniformTypeIdentifiers
import WebKit

/// Where a browsing context's icons come from: one for each, so that no icon request can be linked
/// to another context's.
///
/// A session that isn't invalidated stays in memory for good, with its last request, and using one
/// that is crashes. So it goes once nobody can use it any more, loads under way included.
nonisolated final class IconSession: Sendable {
    let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 10
        // Otherwise it names Frame and the exact version of macOS to every site.
        configuration.httpAdditionalHeaders = ["User-Agent": UserAgent.full]
        session = URLSession(configuration: configuration)
    }

    deinit { session.finishTasksAndInvalidate() }

    func data(from url: URL, maximumBytes: Int, allowsRedirect: @escaping @Sendable (URL) -> Bool) async -> Data? {
        defer { withExtendedLifetime(self) {} }
        return await LimitedDownload.data(from: url, session: session, maximumBytes: maximumBytes, allowsRedirect: allowsRedirect)
    }
}

/// Finds and downloads a page's icon.
///
/// Icons are fetched without cookies or an on-disk cache, only over HTTPS, and decoded as bitmaps only: SVG is skipped because
/// parsing it here would happen outside WebKit's sandboxed web process.
nonisolated enum FaviconLoader {
    struct Link: Decodable, Equatable, Sendable {
        var href: String
        var rel: String
        var sizes: String
        var type: String
    }

    private static let maximumBytes = 512 * 1024

    /// Runs in an isolated world, so page scripts can't interfere with the query.
    @MainActor
    static func links(in webView: WKWebView) async -> [Link] {
        let script = """
        return JSON.stringify([...document.querySelectorAll('link[rel~="icon" i],link[rel~="apple-touch-icon" i]')]
            .slice(0, 20).map(l => ({href: l.href, rel: l.rel, sizes: l.getAttribute('sizes') || '', type: l.type || ''})))
        """
        guard let result = try? await webView.callAsyncJavaScript(
            script, arguments: [:], in: nil, contentWorld: .world(name: "FrameFavicon")) as? String
        else { return [] }
        return (try? JSONDecoder().decode([Link].self, from: Data(result.utf8))) ?? []
    }

    /// Addresses to try, best first, ending with `/favicon.ico`.
    static func candidates(from links: [Link], page: URL) -> [URL] {
        func pixels(_ link: Link) -> Int {
            let declared = link.sizes.lowercased().split(separator: " ")
                .compactMap { $0.split(separator: "x").first.flatMap { Int($0) } }.max()
            return declared ?? (link.rel.lowercased().contains("apple-touch") ? 180 : 16)
        }
        // Smallest icon that is sharp at 2x; otherwise the largest available.
        func rank(_ link: Link) -> (Int, Int) {
            let size = pixels(link)
            return size >= 48 ? (0, size) : (1, -size)
        }
        var urls = links
            .filter { !$0.type.lowercased().contains("svg") }
            .sorted { rank($0) < rank($1) }
            .compactMap { URL(string: $0.href, relativeTo: page)?.absoluteURL }
            .filter { !$0.path().lowercased().hasSuffix(".svg") }
        if let fallback = URL(string: "/favicon.ico", relativeTo: page)?.absoluteURL { urls.append(fallback) }

        var seen = Set<URL>()
        return Array(urls.filter { isAllowed($0, page: page) && seen.insert($0).inserted }.prefix(4))
    }

    static func isAllowed(_ url: URL, page: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.asciiHost else { return false }
        // A public page must not make Frame reach into the local network.
        return !HTTPSPolicy.isLocal(host: host) || HTTPSPolicy.isLocal(host: page.asciiHost ?? "")
    }

    @concurrent
    static func load(from candidates: [URL], page: URL, session: IconSession) async -> CGImage? {
        for url in candidates {
            if Task.isCancelled { return nil }
            if let image = await download(url, page: page, session: session) { return image }
        }
        return nil
    }

    private static func download(_ url: URL, page: URL, session: IconSession) async -> CGImage? {
        // Redirects follow the same rules.
        let data = await session.data(from: url, maximumBytes: maximumBytes) { isAllowed($0, page: page) }
        return data.flatMap(decode)
    }

    /// Only the formats icons come in. ImageIO knows dozens more, all decoded in Frame's own process.
    private static let formats = [UTType.png, .ico, .jpeg, .gif, .webP, .bmp].map(\.identifier)
    /// A small file can unpack into an enormous picture.
    private static let maximumSide = 2048

    static func decode(_ data: Data) -> CGImage? {
        var options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        if #available(macOS 27, *) { options[kCGImageSourceAllowableTypes] = formats }
        guard let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary),
              let type = CGImageSourceGetType(source) as String?, formats.contains(type) else { return nil }
        let count = min(CGImageSourceGetCount(source), 32)
        guard count > 0 else { return nil }
        // .ico files hold several sizes; take the widest.
        let index = (0..<count).max { size(source, $0).width < size(source, $1).width } ?? 0
        let (width, height) = size(source, index)
        guard (1...maximumSide).contains(width), (1...maximumSide).contains(height) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, index, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
        ] as CFDictionary)
    }

    private static func size(_ source: CGImageSource, _ index: Int) -> (width: Int, height: Int) {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        return (properties?[kCGImagePropertyPixelWidth] as? Int ?? 0, properties?[kCGImagePropertyPixelHeight] as? Int ?? 0)
    }
}
