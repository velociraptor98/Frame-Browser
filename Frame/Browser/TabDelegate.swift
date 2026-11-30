import AppKit
import WebKit

/// WebKit callbacks for one tab: navigation policy, errors, pop-ups, dialogs and permissions.
final class TabDelegate: NSObject {
    weak var tab: BrowserTab?
    /// The page being loaded, as of its latest redirect. Errors only name the first address.
    private var requestedURL: URL?

    /// Schemes WebKit loads itself. Everything else belongs to another app.
    private static let webSchemes: Set<String> = ["http", "https", "about", "blob", "data", "file", "javascript"]
}

// MARK: - Navigation

extension TabDelegate: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        preferences: WKWebpagePreferences
    ) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        let url = action.request.url

        if let url, let scheme = url.scheme?.lowercased(), !Self.webSchemes.contains(scheme) {
            // mailto:, zoommtg: and friends. Only for a click in the page itself, never from an
            // embedded frame, so an ad can't launch apps.
            if action.navigationType == .linkActivated, action.sourceFrame.isMainFrame {
                await offerToOpenInOtherApp(url, from: webView)
            }
            return (.cancel, preferences)
        }

        preferences.preferredHTTPSNavigationPolicy = .errorOnFailure
        // Nothing loads before the rules that filter it are in place.
        await ContentBlocker.shared.prepare()
        guard ContentBlocker.shared.enforcesHTTPS, let tab else { return (.cancel, preferences) }
        if action.targetFrame?.isMainFrame == true {
            requestedURL = url
            tab.installRules(for: url)
        }
        return (.allow, preferences)
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor response: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        if response.canShowMIMEType { return .allow }
        if response.isForMainFrame {
            tab?.installRules(for: webView.url)
            tab?.loadError = .init(
                title: "Frame can’t download files yet",
                message: "“\(response.response.suggestedFilename ?? "This file")” can’t be shown in a page.",
                url: nil)
        }
        return .cancel
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        tab?.loadError = nil
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        tab?.pageDidCommit()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        tab?.pageDidFinish()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        tab?.installRules(for: webView.url) // the previous page stays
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

    private func offerToOpenInOtherApp(_ url: URL, from webView: WKWebView) async {
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: url) else { return }
        let alert = NSAlert()
        alert.messageText = "Open this link in \(app.deletingPathExtension().lastPathComponent)?"
        alert.informativeText = Self.origin(of: webView.url) + " wants to open another app."
        alert.addButton(withTitle: "Open")
        alert.addButton(withTitle: "Cancel")
        if await Self.run(alert, in: webView) == .alertFirstButtonReturn {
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
        // A page may close its own tab, but not the window.
        guard let tab, let browser = tab.browser, browser.tabs.count > 1 else { return }
        browser.close(tab)
    }

    func webView(
        _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo
    ) async {
        _ = await Self.run(Self.pageAlert(message, frame: frame, cancellable: false), in: webView)
    }

    func webView(
        _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo
    ) async -> Bool {
        await Self.run(Self.pageAlert(message, frame: frame, cancellable: true), in: webView) == .alertFirstButtonReturn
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
        return await Self.run(alert, in: webView) == .alertFirstButtonReturn ? field.stringValue : nil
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

    private static func origin(of url: URL?) -> String {
        url?.asciiHost ?? "This page"
    }

    /// As a sheet when the page is on screen, so it can't block other windows.
    private static func run(_ alert: NSAlert, in webView: WKWebView) async -> NSApplication.ModalResponse {
        guard let window = webView.window else { return .abort }
        return await alert.beginSheetModal(for: window)
    }
}
