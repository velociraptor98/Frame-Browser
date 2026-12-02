import AppKit
import WebKit

/// WebKit callbacks for one tab: navigation policy, errors, pop-ups, dialogs and permissions.
final class TabDelegate: NSObject {
    weak var tab: BrowserTab?
    /// The page being loaded, as of its latest redirect. Errors only name the first address.
    private var requestedURL: URL?
    private var dialogs = DialogLimiter()
    /// The address last loaded without its tracking parameters.
    private var cleanedURL: URL?
    private var downloads = DownloadLimiter()
    /// Whether the user is being asked about a download, so that a page can't line up more.
    private var isAskingToDownload = false

    /// The user asked for a page, so it gets to show dialogs again, and may download what it is.
    func userNavigated() {
        dialogs = DialogLimiter()
        downloads = DownloadLimiter()
        downloads.userActed()
    }
}

// MARK: - Navigation

extension TabDelegate: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        preferences: WKWebpagePreferences
    ) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        let url = action.request.url
        // A click of the user's: a script's comes without a mouse button.
        if action.navigationType == .linkActivated, action.buttonNumber != 0 { downloads.userActed() }

        // A file to save is no page, so `data:` is fine for one: that is how pages save what they make.
        let isWholePage = (action.targetFrame?.isMainFrame ?? true) && !action.shouldPerformDownload
        switch PagePolicy.destination(of: url, isWholePage: isWholePage) {
        case .web: break
        case .blocked: return (.cancel, preferences)
        case .otherApp:
            // mailto:, zoommtg: and friends. Only for a link in the page itself, never from an
            // embedded frame, so an ad can't launch apps.
            if let url, action.navigationType == .linkActivated, action.sourceFrame.isMainFrame {
                await offerToOpenInOtherApp(url, for: action.sourceFrame, in: webView)
            }
            return (.cancel, preferences)
        }
        if let clean = cleanedAddress(for: action, in: webView) {
            var request = action.request
            request.url = clean
            cleanedURL = clean
            webView.load(request)
            return (.cancel, preferences)
        }

        preferences.preferredHTTPSNavigationPolicy = .errorOnFailure
        // Nothing loads before the rules that filter it are in place.
        guard let tab, await tab.prepare() else { return (.cancel, preferences) }
        let isMainFrame = action.targetFrame?.isMainFrame == true
        guard ContentBlocker.shared.enforcesHTTPS else {
            if isMainFrame { showProtectionError(url, canContinue: false) }
            return (.cancel, preferences)
        }
        if action.shouldPerformDownload {
            return (await mayDownload(url?.lastPathComponent, in: webView) ? .download : .cancel, preferences)
        }
        if isMainFrame {
            requestedURL = url
            if ContentBlocker.shared.refusesPages, !tab.isBlockingOff(for: url) {
                showProtectionError(url, canContinue: true)
                return (.cancel, preferences)
            }
            tab.installRulesForNavigation(to: url)
        }
        return (.allow, preferences)
    }

    /// The address to load instead, when a page is about to load another with tracking parameters,
    /// by a link or a redirect. WebKit has no way to change a navigation, so it is replaced.
    ///
    /// Not a page with blocking turned off, in case that was what broke it; not one the history
    /// already holds, or a move within the page on screen; and not a form's data, which a new
    /// load wouldn't send. A site that puts the parameters back itself, by a redirect or a script,
    /// gets to keep them, rather than going round for ever.
    private func cleanedAddress(for action: WKNavigationAction, in webView: WKWebView) -> URL? {
        // Nor a link to a file: loaded again, it would lose being one.
        guard let url = action.request.url, action.targetFrame?.isMainFrame == true, !action.shouldPerformDownload,
              action.request.httpMethod?.uppercased() ?? "GET" == "GET",
              ![.backForward, .reload].contains(action.navigationType),
              tab?.isBlockingOff(for: url) == false,
              let clean = LinkCleaner.cleaned(url) else { return nil }
        if clean == cleanedURL, action.navigationType != .linkActivated { cleanedURL = nil; return nil }
        if let page = webView.url, Self.withoutFragment(page) == Self.withoutFragment(url) { return nil }
        return clean
    }

    private static func withoutFragment(_ url: URL) -> URL? {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.fragment = nil
        return parts?.url
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor response: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        if response.canShowMIMEType, !PagePolicy.isAttachment(response.response) {
            if response.isForMainFrame { tab?.installRules(for: response.response.url) }
            return .allow
        }
        // A file in a frame isn't downloaded: an ad could start one.
        guard response.isForMainFrame else { return .cancel }
        return await mayDownload(response.response.suggestedFilename, in: webView) ? .download : .cancel
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        tab?.didStartDownload(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        tab?.didStartDownload(download)
    }

    /// Asks first if the page has already downloaded something on its own.
    private func mayDownload(_ name: String?, in webView: WKWebView) async -> Bool {
        // The page on screen, not what is loading: that may be the file.
        let host = webView.backForwardList.currentItem?.url.host() ?? ""
        if downloads.request(from: host) { return true }
        guard let window = webView.window, !isAskingToDownload else { return false }
        isAskingToDownload = true
        defer { isAskingToDownload = false }
        let alert = NSAlert()
        alert.messageText = host.isEmpty ? "Allow this page to download files?" : "Allow \(host) to download files?"
        alert.informativeText = "It has started a download by itself already, and now wants to save “\(DownloadFile.safeName(name))”."
        // A page can bring this up just as Return is pressed for something else.
        alert.addButton(withTitle: "Allow").keyEquivalent = ""
        alert.addButton(withTitle: "Don’t Allow")
        guard await alert.beginSheetModal(for: window) == .alertFirstButtonReturn else { return false }
        downloads.allow()
        return true
    }

    private func showProtectionError(_ url: URL?, canContinue: Bool) {
        tab?.navigationDidFail()
        tab?.loadError = canContinue
            ? .init(
                title: "Blocking isn’t available",
                message: "Frame couldn’t set up its filter lists, so this page could load ads and trackers.",
                url: url, isForLackOfBlocking: true)
            : .init(
                title: "Frame can’t load pages safely",
                message: "The rule that keeps connections on HTTPS couldn’t be set up.", url: url)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        tab?.navigationDidStart(navigation)
        tab?.loadError = nil
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        tab?.pageDidCommit()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        tab?.pageDidFinish()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        tab?.navigationDidFail(navigation)
        show(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        show(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        tab?.loadError = .init(
            title: "This page stopped working",
            message: "Reload to try again.",
            url: webView.url)
    }

    private func show(_ error: any Error) {
        let error = error as NSError
        // The user stopped the load, or a newer one replaced it.
        if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled { return }
        // "Frame load interrupted": we cancelled it in a policy decision, or a plug-in took over.
        if error.domain == "WebKitErrorDomain", [102, 204].contains(error.code) { return }

        let url = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL ?? tab?.url
        tab?.loadError = describe(error, url: url)
    }

    private func describe(_ error: NSError, url: URL?) -> BrowserTab.LoadError {
        let wasBlocked = error.domain == "WebKitErrorDomain" && error.code == 104 // by a rule
        let keptRedirectingToHTTP = error.domain == "WebKitErrorDomain" && error.code == 304
        if keptRedirectingToHTTP || wasBlocked && requestedURL?.scheme?.lowercased() == "http" {
            return .init(
                title: "This page isn’t secure",
                message: "It uses HTTP, and Frame only opens HTTPS connections.", url: url)
        }
        if wasBlocked {
            return .init(
                title: "Frame blocked this page",
                message: "It’s on a list of advertising and tracking sites.", url: url)
        }
        let tlsErrors = [
            NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasBadDate,
            NSURLErrorServerCertificateNotYetValid, NSURLErrorServerCertificateHasUnknownRoot,
            NSURLErrorAppTransportSecurityRequiresSecureConnection,
        ]
        if error.domain == NSURLErrorDomain, tlsErrors.contains(error.code) {
            return .init(
                title: "Can’t connect securely",
                message: "Frame only opens HTTPS connections, and this site didn’t offer one it can trust. "
                    + error.localizedDescription, url: url)
        }
        return .init(title: "Can’t open this page", message: error.localizedDescription, url: url)
    }

    private func offerToOpenInOtherApp(_ url: URL, for frame: WKFrameInfo, in webView: WKWebView) async {
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: url) else { return }
        let alert = NSAlert()
        alert.messageText = "Open this link in \(app.deletingPathExtension().lastPathComponent)?"
        let host = frame.securityOrigin.host
        alert.informativeText = "\(host.isEmpty ? "This page" : host) wants to open:\n\(url.absoluteString.prefix(200))"
        // A page can bring this up just as Return is pressed for something else.
        alert.addButton(withTitle: "Open").keyEquivalent = ""
        alert.addButton(withTitle: "Cancel")
        if await run(alert, for: frame, in: webView) == .alertFirstButtonReturn {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Pop-ups, dialogs, permissions

extension TabDelegate: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let tab, let browser = tab.browser else { return nil }
        return browser.addTab(openedBy: tab, configuration: configuration).webView
    }

    func webViewDidClose(_ webView: WKWebView) {
        // A page may close its own tab, but not the window, nor take the user to another section.
        guard let tab, let browser = tab.browser, let section = browser.section(of: tab),
              section !== browser.currentSection || section.tabs.count > 1 else { return }
        browser.close(tab)
    }

    func webView(
        _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo
    ) async {
        _ = await run(Self.pageAlert(message, frame: frame, cancellable: false), for: frame, in: webView)
    }

    func webView(
        _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo
    ) async -> Bool {
        await run(Self.pageAlert(message, frame: frame, cancellable: true), for: frame, in: webView) == .alertFirstButtonReturn
    }

    func webView(
        _ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?, initiatedByFrame frame: WKFrameInfo
    ) async -> String? {
        let alert = Self.pageAlert(prompt, frame: frame, cancellable: true)
        let field = NSTextField(string: defaultText ?? "")
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        return await run(alert, for: frame, in: webView) == .alertFirstButtonReturn ? field.stringValue : nil
    }

    func webView(
        _ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo
    ) async -> [URL]? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        let response = if let window = webView.window {
            await panel.beginSheetModal(for: window)
        } else {
            await panel.begin()
        }
        return response == .OK ? panel.urls : nil
    }

    /// Denied until per-site permissions exist (Phase 3).
    func webView(
        _ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
        initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType
    ) async -> WKPermissionDecision {
        .deny
    }

    /// Denied likewise. Before macOS 27 WebKit doesn’t ask; Frame has no entitlement for it either.
    @available(macOS 27, *)
    func webView(
        _ webView: WKWebView, requestGeolocationPermissionFor origin: WKSecurityOrigin, initiatedBy frame: WKFrameInfo
    ) async -> WKPermissionDecision {
        .deny
    }

    private static func pageAlert(_ message: String, frame: WKFrameInfo, cancellable: Bool) -> NSAlert {
        let alert = NSAlert()
        // Name the site so a page can't pass its dialog off as Frame's own.
        let host = frame.securityOrigin.host
        alert.messageText = host.isEmpty ? "This page says" : "\(host) says"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if cancellable { alert.addButton(withTitle: "Cancel") }
        return alert
    }

    /// As a sheet when the page is on screen, so it can't block other windows.
    private func run(_ alert: NSAlert, for frame: WKFrameInfo, in webView: WKWebView) async -> NSApplication.ModalResponse {
        guard let window = webView.window else { return .abort }
        let (allowed, offersSilence) = dialogs.request(from: frame.securityOrigin.host)
        guard allowed else { return .abort }
        if offersSilence {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "Don’t let this page show more dialogs"
        }
        let response = await alert.beginSheetModal(for: window)
        if alert.suppressionButton?.state == .on { dialogs.silence() }
        return response
    }
}
