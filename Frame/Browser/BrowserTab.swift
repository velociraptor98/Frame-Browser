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
        /// Only because blocking isn't available, which the user may accept.
        var isForLackOfBlocking = false
    }

    let id = UUID()
    /// `nil` once the tab is shut down, so a closed tab that SwiftUI still caches (its lists keep
    /// removed rows around) holds on to nothing expensive.
    @ObservationIgnored private(set) var webView: WKWebView?
    /// What goes on screen: the web view, and Web Inspector when it is attached beside it. WebKit puts the inspector in the web view's superview, so the two move between windows
    /// and splits together only if that superview belongs to the tab.
    @ObservationIgnored private(set) var pageView: PageView?
    /// The tab whose page opened this one, if any.
    @ObservationIgnored weak var opener: BrowserTab?
    @ObservationIgnored weak var browser: BrowserModel?
    /// `nil` once the tab is shut down, as its data may have to go.
    @ObservationIgnored private var context: BrowsingContext?

    private(set) var title = ""
    /// The address of what is on screen, or of what the user asked for while that loads.
    private(set) var url: URL?
    private(set) var isLoading = false
    private(set) var progress = 0.0
    private(set) var canGoForward = false
    private var hasBackHistory = false
    private(set) var hasOnlySecureContent = false
    private(set) var favicon: CGImage?
    var loadError: LoadError?
    /// What blocking stopped on the page on screen.
    private(set) var blocked = BlockedCount()

    /// What the user asked for in the address bar, until it arrives or something else is loaded.
    private var requested: (url: URL, navigation: WKNavigation?)?
    /// A page from last time, which loads once the tab is shown.
    private var restored: URL?
    @ObservationIgnored private var committedURL: URL?
    /// The page on screen as history has it, which moves on within a page that changes its address.
    @ObservationIgnored private var visitedURL: URL?
    @ObservationIgnored private var visitedAt = Date.distantPast
    @ObservationIgnored private var titleWrite: Task<Void, Never>?
    /// A title waiting to settle before it is written.
    @ObservationIgnored private var unwrittenTitle: (url: URL, title: String)?
    /// A view the page moved to by itself, kept once it has stayed a moment.
    @ObservationIgnored private var pendingVisit: Task<Void, Never>?
    /// Opened by a page, which can write into it before anything is loaded.
    @ObservationIgnored private let isPopup: Bool

    @ObservationIgnored private(set) var installedRules: ContentBlocker.Installation?
    @ObservationIgnored private let delegate = TabDelegate()
    @ObservationIgnored private var faviconTask: Task<Void, Never>?
    @ObservationIgnored private var faviconHost: String?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    /// Find in page, and its bar.
    let finding = PageFind()

    /// - Parameter configuration: pass the one WebKit supplies when a page opens a window.
    init(context: BrowsingContext, configuration: WKWebViewConfiguration? = nil, opener: BrowserTab? = nil) {
        let configuration = configuration ?? context.makeConfiguration()
        self.context = context
        // A page-opened tab would otherwise share its opener's, and so its blocking.
        configuration.userContentController = WKUserContentController()
        configuration.preferences.enableDeveloperExtras()
        let webView = FrameWebView(frame: .zero, configuration: configuration)
        webView.autoresizingMask = [.width, .height]
        let pageView = PageView(webView: webView)
        self.webView = webView
        self.pageView = pageView
        self.opener = opener
        isPopup = opener != nil
        browser = opener?.browser

        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        // Lets Safari's Develop menu attach to the page, in all builds.
        webView.isInspectable = true

        delegate.tab = self
        finding.webView = webView
        webView.owner = self
        webView.navigationDelegate = delegate
        webView.uiDelegate = delegate
        observe(webView)
        installRules(for: nil)
    }

    /// A tab that was never shut down.
    isolated deinit {
        if let webView { HidingScript.remove(from: webView.configuration.userContentController) }
    }

    var isEmpty: Bool { url == nil && !isLoading && loadError == nil }

    /// With no history of its own, going back from a page-opened tab returns to its opener.
    var canGoBack: Bool { hasBackHistory || opener != nil }

    enum Security { case none, secure, mixed, insecure }

    /// `.none` while the address on display isn't that of the page on screen.
    var security: Security {
        guard loadError == nil, requested == nil, restored == nil, let url else { return .none }
        switch url.scheme?.lowercased() {
        case "https": return hasOnlySecureContent ? .secure : .mixed
        case "http": return .insecure // shouldn't be possible, but never show a page like this as safe
        default: return .none
        }
    }

    var displayTitle: String {
        if let loadError { return loadError.title }
        if !title.isEmpty { return title }
        return displayAddress.isEmpty ? "New Tab" : displayAddress
    }

    /// What the address panel shows: the host, which is the part that matters for trust.
    var displayAddress: String {
        guard let url = loadError?.url ?? url else { return "" }
        guard let host = url.displayHost else { return url.absoluteString }
        return host + (url.port.map { ":\($0)" } ?? "")
    }

    /// The address of the page on screen; `nil` while another loads, as its title isn't known yet.
    var pageURL: URL? { loadError == nil && requested == nil ? url : nil }

    // MARK: Blocking

    /// Whether the user turned blocking off for the site on display.
    var isBlockingOff: Bool { isBlockingOff(for: loadError?.url ?? url) }

    func isBlockingOff(for url: URL?) -> Bool { context?.exceptions.contains(url) ?? false }

    func toggleBlocking() {
        context?.exceptions.set(!isBlockingOff, for: loadError?.url ?? url)
        reload()
    }

    /// A rule list stopped a request the page made.
    func didBlock(_ url: URL, list: String) { blocked.record(url, list: list) }

    /// Sets up blocking for the page about to load, or again for the current one if that failed.
    func installRules(for url: URL?) {
        guard let controller = webView?.configuration.userContentController else { return }
        installedRules = ContentBlocker.shared.install(
            in: controller, for: url, blocking: !isBlockingOff(for: url), current: installedRules)
    }

    /// The rules also apply to the page still on screen. It must not be able to shed its own by
    /// starting to load a site without blocking, so those go once that site answers.
    func installRulesForNavigation(to url: URL?) {
        if !isBlockingOff(for: url) || isBlockingOff(for: committedURL) || requested?.url == url { installRules(for: url) }
    }

    /// Pages wait until everything that protects them is in place.
    /// - Returns: whether this tab is still open.
    func prepare() async -> Bool {
        await ContentBlocker.shared.prepare()
        await context?.prepare()
        return webView != nil
    }

    // MARK: Actions

    /// Shows a page from last time, with its title and icon, without loading it yet.
    func restore(_ url: URL, title: String, icon: CGImage?) {
        restored = url
        self.title = title
        favicon = icon
        faviconHost = icon == nil ? nil : url.asciiHost
        updateURL()
    }

    /// The tab is on screen. A page from last time loads now.
    func loadIfRestored() {
        guard let restored else { return }
        // It loads by being shown, which isn't asking for it: if it turns out to be a file, the user is asked.
        delegate.nextLoadIsRestored()
        load(restored)
    }

    func open(_ action: AddressAction) {
        loadError = nil
        load(action.url)
    }

    private func load(_ url: URL) {
        guard let webView else { return }
        restored = nil
        // Before it is shown, so the address field never has the tracking parameters.
        let url = isBlockingOff(for: url) ? url : LinkCleaner.cleaned(url) ?? url
        delegate.userNavigated()
        requested = (url, webView.load(URLRequest(url: url)))
        updateURL()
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
        if let restored { return load(restored) }
        if let error = loadError {
            loadError = nil
            if let url = error.url { load(url) } else { webView?.reload() }
        } else {
            delegate.userNavigated()
            webView?.reload()
        }
    }

    func stop() {
        webView?.stopLoading()
        endRequest()
        installRules(for: committedURL) // WebKit reports nothing for a load that hadn't really begun
    }

    /// A link or a response became a file to save. The page stays as it was.
    func didStartDownload(_ download: WKDownload) {
        guard let context else { return }
        context.downloads.add(download, page: committedURL ?? opener?.committedURL, isPrivate: context.isPrivate)
        guard let browser else { return }
        browser.downloadDidStart()
        // A tab a link opened only for the file has nothing to show. Not straight away: WebKit is
        // still telling this tab about it.
        guard isPopup, committedURL == nil else { return }
        Task { [weak self] in
            guard let self, self.committedURL == nil, let section = browser.section(of: self),
                  section !== browser.currentSection || section.tabs.count > 1 else { return }
            browser.close(self)
        }
    }

    // MARK: Find

    /// Not on the start page, nor an error.
    var canFind: Bool { webView != nil && !isEmpty && loadError == nil }

    func showFind() { if canFind { finding.show() } else { NSSound.beep() } }
    func findNext() { if canFind { finding.next() } else { NSSound.beep() } }
    func findPrevious() { if canFind { finding.previous() } else { NSSound.beep() } }

    func useSelectionForFind() {
        guard canFind else { return NSSound.beep() }
        Task { await finding.useSelection() }
    }

    /// Ends the page for good. Removing a tab from the list isn't enough: a web view keeps running
    /// its page, sound included, for as long as anything still refers to it.
    func shutDown() {
        guard let webView else { return }
        self.webView = nil
        pageView?.removeFromSuperview()
        pageView = nil
        faviconTask?.cancel()
        writeTitle()
        pendingVisit?.cancel()
        observations.forEach { $0.invalidate() }
        observations = []
        HidingScript.remove(from: webView.configuration.userContentController)
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        opener = nil
        browser = nil
        context = nil

        webView.stopLoading()
        webView.closeAllMediaPresentations(completionHandler: nil) // full screen, picture in picture
        webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        webView.removeFromSuperview()
        // The page ends with the web view. If something still holds on to that, it gets replaced, which
        // stops its scripts and connections. Not right away: WebKit would leak its history entry.
        Task { [weak webView] in
            try? await Task.sleep(for: .seconds(1))
            webView?.load(URLRequest(url: URL(string: "about:blank")!))
        }
    }

    /// The page itself moved on while the user's address was loading.
    func navigationDidStart(_ navigation: WKNavigation?) {
        if let requested, requested.navigation !== navigation { endRequest() }
    }

    /// - Parameter navigation: `nil` when Frame refused the page itself.
    func navigationDidFail(_ navigation: WKNavigation? = nil) {
        // An older load, cancelled by the user's request, doesn't end that.
        if let requested, let navigation, requested.navigation !== navigation { return }
        endRequest()
        installRules(for: committedURL) // the previous page stays
    }

    private func endRequest() {
        requested = nil
        updateURL()
    }

    private func updateURL() {
        let shown = requested?.url ?? PagePolicy.shownURL(reported: webView?.url, committed: committedURL)
            ?? restored ?? (isPopup ? URL(string: "about:blank") : nil)
        if shown != url { url = shown }
    }

    /// Drops the icon as soon as a different site is on screen.
    func pageDidCommit() {
        committedURL = webView?.url
        blocked = BlockedCount()
        visited(committedURL, title: "") // what the tab has is still the last page's; set once known
        finding.pageDidChange()
        installRules(for: committedURL)
        endRequest()
        guard webView?.url?.asciiHost != faviconHost else { return }
        faviconTask?.cancel()
        favicon = nil
        faviconHost = nil
    }

    /// The page changed its address itself (`history.pushState`), as many apps do for each view.
    func pageDidChangeWithinDocument() {
        // Only within the site on screen: WebKit's address may be that of a page still loading.
        guard let url = PagePolicy.shownURL(reported: webView?.url, committed: committedURL), url != visitedURL else { return }
        // Kept once it has stayed a second: a page could change its address over and over, by script.
        visited(url, title: nil)
        pendingVisit = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, !Task.isCancelled, visitedURL == url else { return }
            context?.history?.record(url, title: title) // the view's own by now, as a rule
        }
    }

    /// Titles from now on are this page's.
    /// - Parameter title: `nil` to leave it to whoever records it.
    private func visited(_ url: URL?, title: String?) {
        writeTitle() // the page being left keeps its last one
        visitedURL = url
        visitedAt = .now
        pendingVisit?.cancel()
        if let url, let title { context?.history?.record(url, title: title) }
    }

    /// Written once it settles, and only in a visit's first minute: some pages keep changing their
    /// title, with a count of unread messages or a ticker, and history would be written all the time.
    private func titleDidChange() {
        // WebKit empties it as the next page starts loading, which mustn't take the place of the real one.
        guard let url = visitedURL, !title.isEmpty, Date.now.timeIntervalSince(visitedAt) < 60 else { return }
        unwrittenTitle = (url, title)
        titleWrite?.cancel()
        titleWrite = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.writeTitle() }
        }
    }

    private func writeTitle() {
        titleWrite?.cancel()
        if let (url, title) = unwrittenTitle { context?.history?.setTitle(title, of: url) }
        unwrittenTitle = nil
    }

    func pageDidFinish() {
        finding.pageDidFinish()
        if let visitedURL { // at once, and in case it didn't change
            unwrittenTitle = (visitedURL, title)
            writeTitle()
        }
        guard let page = webView?.url, page.asciiHost != nil, let session = context?.icons else { return }
        faviconTask?.cancel()
        faviconTask = Task { [weak self] in
            guard let webView = self?.webView else { return }
            let links = await FaviconLoader.links(in: webView)
            let image = await FaviconLoader.load(from: FaviconLoader.candidates(from: links, page: page), page: page, session: session)
            guard let self, !Task.isCancelled, self.webView?.url?.asciiHost == page.asciiHost else { return }
            if let image {
                favicon = image
                faviconHost = page.asciiHost
            }
            browser?.pageDidSettle(self)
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
        watch(\.title) { tab, webView in
            tab.title = webView.title ?? ""
            tab.titleDidChange()
        }
        watch(\.url) { tab, _ in tab.updateURL() }
        watch(\.isLoading) { tab, webView in
            tab.isLoading = webView.isLoading
            // Also when it was cancelled before it really began, which nothing else reports.
            if !webView.isLoading, tab.requested != nil { tab.endRequest() }
            if !webView.isLoading { tab.installRules(for: tab.committedURL) }
        }
        watch(\.estimatedProgress) { $0.progress = $1.estimatedProgress }
        watch(\.canGoBack) { $0.hasBackHistory = $1.canGoBack }
        watch(\.canGoForward) { $0.canGoForward = $1.canGoForward }
        watch(\.hasOnlySecureContent) { $0.hasOnlySecureContent = $1.hasOnlySecureContent }
    }
}

extension WKPreferences {
    /// Puts WebKit's Inspect Element in the page's right-click menu, which opens Web Inspector.
    ///
    /// `isInspectable` alone does not add it. There is no public setting, so this uses WebKit's
    /// private one, and does nothing if a later macOS no longer has it.
    func enableDeveloperExtras() {
        guard responds(to: NSSelectorFromString("_setDeveloperExtrasEnabled:")) else { return }
        setValue(true, forKey: "developerExtrasEnabled")
    }
}
