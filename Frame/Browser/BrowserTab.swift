import AppKit
import Observation
import WebKit

/// One page and its navigation state. Owns its `WKWebView` until shut down.
@Observable
final class BrowserTab: Identifiable {
    struct LoadError: Equatable {
        var title: String
        var message: String
        var url: URL?
    }

    let id = UUID()
    /// `nil` once the tab is shut down, so a closed tab that SwiftUI still caches (its lists keep
    /// removed rows around) holds on to nothing expensive.
    @ObservationIgnored private(set) var webView: WKWebView?
    /// The tab whose page opened this one, if any.
    @ObservationIgnored weak var opener: BrowserTab?
    @ObservationIgnored weak var browser: BrowserModel?

    private(set) var title = ""
    private(set) var url: URL?
    private(set) var isLoading = false
    private(set) var progress = 0.0
    private(set) var canGoForward = false
    private var hasBackHistory = false
    private(set) var hasOnlySecureContent = false
    private(set) var favicon: CGImage?
    private(set) var pageBackground: NSColor?
    var loadError: LoadError?

    @ObservationIgnored private var installedRules: ContentBlocker.Installation?
    @ObservationIgnored private let delegate = TabDelegate()
    @ObservationIgnored private var faviconTask: Task<Void, Never>?
    @ObservationIgnored private var faviconHost: String?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    /// - Parameter configuration: pass the one WebKit supplies when a page opens a window.
    init(configuration: WKWebViewConfiguration? = nil, opener: BrowserTab? = nil) {
        let configuration = configuration ?? .frameDefault()
        // A page-opened tab would otherwise share its opener's, and so its blocking.
        configuration.userContentController = WKUserContentController()
        let webView = FrameWebView(frame: .zero, configuration: configuration)
        self.webView = webView
        self.opener = opener
        browser = opener?.browser

        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        #if DEBUG
        webView.isInspectable = true
        #endif

        delegate.tab = self
        webView.navigationDelegate = delegate
        webView.uiDelegate = delegate
        observe(webView)
        installRules(for: nil)
    }

    var isEmpty: Bool { url == nil && !isLoading && loadError == nil }

    /// With no history of its own, going back from a page-opened tab returns to its opener.
    var canGoBack: Bool { hasBackHistory || opener != nil }

    enum Security { case none, secure, mixed, insecure }

    /// `.none` while an error is showing: the page underneath isn't the address on display.
    var security: Security {
        guard loadError == nil, let url else { return .none }
        switch url.scheme?.lowercased() {
        case "https": return hasOnlySecureContent ? .secure : .mixed
        case "http": return .insecure // shouldn't be possible, but never show a page like this as safe
        default: return .none
        }
    }

    /// Whether the page on screen is dark, or `nil` when Frame's own start or error page is.
    var isPageDark: Bool? {
        guard !isEmpty, loadError == nil, let color = pageBackground?.usingColorSpace(.sRGB) else { return nil }
        return 0.299 * color.redComponent + 0.587 * color.greenComponent + 0.114 * color.blueComponent < 0.5
    }

    var displayTitle: String {
        if let loadError { return loadError.title }
        if !title.isEmpty { return title }
        return displayAddress.isEmpty ? "New Tab" : displayAddress
    }

    /// What the address panel shows: the host, which is the part that matters for trust.
    var displayAddress: String {
        guard let url = loadError?.url ?? url else { return "" }
        guard let host = url.asciiHost, !host.isEmpty else { return url.absoluteString }
        let port = url.port.map { ":\($0)" } ?? ""
        return (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host) + port
    }

    // MARK: Blocking

    /// Whether the user turned blocking off for the site on display.
    var isBlockingOff: Bool { ContentBlocker.shared.isAllowed(loadError?.url ?? url) }

    func toggleBlocking() {
        ContentBlocker.shared.setAllowed(!isBlockingOff, for: loadError?.url ?? url)
        reload()
    }

    /// Sets up blocking for the page about to load, or again for the current one if that failed.
    func installRules(for url: URL?) {
        guard let controller = webView?.configuration.userContentController else { return }
        installedRules = ContentBlocker.shared.install(in: controller, for: url, current: installedRules)
    }

    // MARK: Actions

    func open(_ action: AddressAction) {
        loadError = nil
        webView?.load(URLRequest(url: action.url))
    }

    func goBack() {
        if loadError != nil, url != nil { loadError = nil; return }
        if hasBackHistory { webView?.goBack() } else if opener != nil { browser?.close(self) }
    }

    func goForward() {
        loadError = nil
        webView?.goForward()
    }

    func reload() {
        if let error = loadError {
            loadError = nil
            if let url = error.url { webView?.load(URLRequest(url: url)) } else { webView?.reload() }
        } else {
            webView?.reload()
        }
    }

    func stop() { webView?.stopLoading() }

    /// Ends the page for good. Removing a tab from the list isn't enough: a web view keeps running
    /// its page, sound included, for as long as anything still refers to it.
    func shutDown() {
        guard let webView else { return }
        self.webView = nil
        faviconTask?.cancel()
        observations.forEach { $0.invalidate() }
        observations = []
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        opener = nil
        browser = nil

        webView.stopLoading()
        webView.closeAllMediaPresentations(completionHandler: nil) // full screen, picture in picture
        webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        webView.removeFromSuperview()
        // Replaces the page, which stops its scripts and connections as well.
        if !Self.tmpNoBlank { webView.load(URLRequest(url: URL(string: "about:blank")!)) }
    }
    static var tmpNoBlank = false

    /// Drops the icon as soon as a different site is on screen.
    func pageDidCommit() {
        guard webView?.url?.asciiHost != faviconHost else { return }
        faviconTask?.cancel()
        favicon = nil
        faviconHost = nil
    }

    func pageDidFinish() {
        guard let page = webView?.url, page.asciiHost != nil else { return }
        faviconTask?.cancel()
        faviconTask = Task { [weak self] in
            guard let webView = self?.webView else { return }
            let links = await FaviconLoader.links(in: webView)
            let image = await FaviconLoader.load(from: FaviconLoader.candidates(from: links, page: page), page: page)
            guard let self, !Task.isCancelled, self.webView?.url?.asciiHost == page.asciiHost else { return }
            if let image {
                favicon = image
                faviconHost = page.asciiHost
            }
        }
    }

    private func observe(_ webView: WKWebView) {
        // WebKit posts these changes on the main thread.
        func watch<Value>(_ keyPath: KeyPath<WKWebView, Value>, _ apply: @escaping @MainActor (BrowserTab, WKWebView) -> Void) {
            observations.append(webView.observe(keyPath, options: [.initial]) { [weak self] webView, _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    apply(self, webView)
                }
            })
        }
        watch(\.title) { $0.title = $1.title ?? "" }
        watch(\.url) { $0.url = $1.url }
        watch(\.isLoading) { $0.isLoading = $1.isLoading }
        watch(\.estimatedProgress) { $0.progress = $1.estimatedProgress }
        watch(\.canGoBack) { $0.hasBackHistory = $1.canGoBack }
        watch(\.canGoForward) { $0.canGoForward = $1.canGoForward }
        watch(\.underPageBackgroundColor) { $0.pageBackground = $1.underPageBackgroundColor }
        watch(\.hasOnlySecureContent) { $0.hasOnlySecureContent = $1.hasOnlySecureContent }
    }
}

extension WKWebViewConfiguration {
    static func frameDefault() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.preferredHTTPSNavigationPolicy = .errorOnFailure
        configuration.preferences.isElementFullscreenEnabled = true
        // Pop-ups only in response to a click.
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        // Without a Safari token many sites serve their "unsupported browser" page.
        // Safari's version matches macOS from 26 on; before that it was three ahead.
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let safari = os.majorVersion >= 26 ? "\(os.majorVersion).\(os.minorVersion)" : "\(os.majorVersion + 3).\(os.minorVersion)"
        configuration.applicationNameForUserAgent = "Version/\(safari) Safari/605.1.15"
        return configuration
    }
}
