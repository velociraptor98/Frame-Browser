import Foundation
import WebKit

/// Everything that pages leave behind, and the only way to make a tab.
///
/// Normal windows share one (see `BrowsingProfile`). Each private window has its own, which stays in
/// memory and goes with the window, so nothing else may hold on to it.
final class BrowsingContext {
    let isPrivate: Bool
    let dataStore: WKWebsiteDataStore
    let exceptions: SiteExceptions
    /// For site icons, which Frame fetches itself.
    let icons = IconSession()
    /// Normal windows keep theirs when everything is cleared, as files may still be on their way.
    let downloads: DownloadList
    /// `nil` in a private window, which keeps none.
    let history: History?
    private let preparation: Task<Void, Never>?

    /// - Parameter preparation: what pages wait for before they load.
    init(
        isPrivate: Bool, dataStore: WKWebsiteDataStore, exceptions: SiteExceptions, downloads: DownloadList,
        history: History? = nil, preparation: Task<Void, Never>? = nil
    ) {
        self.isPrivate = isPrivate
        self.history = isPrivate ? nil : history
        self.downloads = downloads
        self.dataStore = dataStore
        self.exceptions = exceptions
        self.preparation = preparation
    }

    static func makePrivate(downloads: DownloadList = DownloadList()) -> BrowsingContext {
        BrowsingContext(isPrivate: true, dataStore: .nonPersistent(), exceptions: SiteExceptions(defaults: nil), downloads: downloads)
    }

    func prepare() async { await preparation?.value }

    func makeConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.defaultWebpagePreferences.preferredHTTPSNavigationPolicy = .errorOnFailure
        configuration.preferences.isElementFullscreenEnabled = true
        // Pop-ups only in response to a click.
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.applicationNameForUserAgent = UserAgent.safari
        return configuration
    }
}
