import Foundation
import Testing
import WebKit
@testable import Frame

@MainActor
struct BrowsingContextTests {
    /// A typo would make Frame stand out instead of blending in.
    @Test func iconRequestsLookLikeWebKits() async throws {
        let webView = WKWebView(frame: .zero, configuration: BrowsingContext.makePrivate().makeConfiguration())
        webView.loadHTMLString("<!doctype html>", baseURL: nil)
        var agent: String?
        for _ in 0..<100 where agent == nil {
            try await Task.sleep(for: .milliseconds(50))
            agent = try? await webView.evaluateJavaScript("navigator.userAgent") as? String
        }
        #expect(agent == UserAgent.full)
        #expect(FaviconLoader.makeSession().configuration.httpAdditionalHeaders?["User-Agent"] as? String == UserAgent.full)
    }

    @Test func everyTabOfAPrivateWindowIsPrivate() throws {
        let browser = BrowserModel.makePrivate()
        let first = try #require(browser.tabs[0].webView?.configuration)
        browser.newTab()
        browser.selectedTab.open(.visit(URL(string: "https://192.0.2.1/")!))
        browser.duplicate(browser.selectedTab)
        let popup = browser.addTab(openedBy: browser.tabs[0], configuration: first)
        #expect(browser.tabs.count == 4)
        #expect(browser.tabs.contains { $0 === popup })
        for tab in browser.tabs {
            #expect(tab.webView?.configuration.websiteDataStore.isPersistent == false)
            #expect(tab.webView?.configuration.websiteDataStore === browser.context.dataStore)
        }
        browser.windowWillClose()
        #expect(browser.tabs[0].webView?.configuration.websiteDataStore.isPersistent == false)
    }

    @Test func privateWindowsShareNothing() {
        let one = BrowserModel.makePrivate(), other = BrowserModel.makePrivate()
        #expect(one.context.dataStore !== other.context.dataStore)
        #expect(one.context.icons !== other.context.icons)
        one.context.exceptions.set(true, for: URL(string: "https://example.com"))
        #expect(!other.context.exceptions.contains(URL(string: "https://example.com")))
    }

    @Test func privateExceptionsAreNotSaved() {
        let site = "private-\(UUID().uuidString.lowercased()).example"
        BrowsingContext.makePrivate().exceptions.set(true, for: URL(string: "https://\(site)"))
        #expect(UserDefaults.standard.stringArray(forKey: SettingsKey.allowedSites)?.contains(site) != true)
    }

    /// SwiftUI may keep the model of a closed window, but its data must go.
    @Test func closingAPrivateWindowDropsItsData() async throws {
        let browser = BrowserModel.makePrivate()
        weak let context = browser.context
        weak let store = browser.context.dataStore
        await store?.httpCookieStore.setCookie(try cookie())
        browser.newTab()
        browser.windowWillClose()
        for _ in 0..<100 where context != nil || store != nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(context == nil)
        #expect(store == nil)
        #expect(await browser.context.dataStore.httpCookieStore.allCookies().isEmpty)
    }

    /// Documentation addresses never answer, so the page stays on screen meanwhile.
    @Test func aPageCannotShedItsRules() async throws {
        let allowed = URL(string: "https://192.0.2.1/")!
        let context = BrowsingContext.makePrivate()
        context.exceptions.set(true, for: allowed)
        let tab = BrowserTab(context: context)
        #expect(await tab.prepare())
        tab.webView?.loadSimulatedRequest(
            URLRequest(url: URL(string: "https://evil.example/")!),
            responseHTML: "<!doctype html><title>evil</title><script>setTimeout(() => location = 'https://192.0.2.1/', 100)</script>")
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(25))
            if tab.loadError != nil { break }
            #expect(tab.installedRules?.blocks == true)
        }
        // The user, on the other hand, gets what they asked for.
        tab.open(.visit(allowed))
        for _ in 0..<40 where tab.installedRules?.blocks != false { try await Task.sleep(for: .milliseconds(25)) }
        #expect(tab.installedRules?.blocks == false)
        tab.stop()
        for _ in 0..<100 where tab.installedRules?.blocks != true { try await Task.sleep(for: .milliseconds(25)) }
        #expect(tab.installedRules?.blocks == true)
        tab.shutDown()
    }
}

/// Each with its own stores and settings; nothing here touches Frame's real ones.
@MainActor
struct BrowsingProfileTests {
    private func emptyLibrary() -> URL { URL.temporaryDirectory.appending(path: UUID().uuidString) }

    /// Deletes the store afterwards, once nothing in the test refers to it any more.
    private func withDefaults(_ body: @MainActor (UserDefaults) async throws -> Void) async throws {
        let name = "FrameTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        try await body(defaults)
        let id = try #require(defaults.string(forKey: SettingsKey.storeID).flatMap(UUID.init))
        var isGone = false
        for _ in 0..<40 where !isGone {
            isGone = (try? await WKWebsiteDataStore.remove(forIdentifier: id)) != nil
            if !isGone { try await Task.sleep(for: .milliseconds(250)) }
        }
        #expect(isGone, "The test left a data store behind")
        defaults.removePersistentDomain(forName: name)
    }

    @Test func cookiesCarryOver() async throws {
        try await withDefaults { defaults in
            let old = WKWebsiteDataStore.nonPersistent()
            await old.httpCookieStore.setCookie(try cookie())
            do {
                let profile = BrowsingProfile(defaults: defaults, oldStore: old, library: emptyLibrary())
                await profile.context.prepare()
                let copy = try #require(await profile.context.dataStore.httpCookieStore.allCookies().first)
                #expect(copy.name == "n" && copy.value == "v" && copy.isSecure && copy.isHTTPOnly)
                #expect(defaults.bool(forKey: SettingsKey.hasCarriedOver))
            }
            // Only once: a second start keeps the store as it is.
            await old.httpCookieStore.setCookie(try cookie(name: "later"))
            do {
                let profile = BrowsingProfile(defaults: defaults, oldStore: old, library: emptyLibrary())
                await profile.context.prepare()
                #expect(await profile.context.dataStore.httpCookieStore.allCookies().map(\.name) == ["n"])
            }
        }
    }

    @Test func clearingEverything() async throws {
        try await withDefaults { defaults in
            let old = WKWebsiteDataStore.nonPersistent()
            await old.httpCookieStore.setCookie(try cookie())
            let profile = BrowsingProfile(defaults: defaults, oldStore: old, library: emptyLibrary())
            await profile.context.prepare()
            let oldID = try #require(profile.context.dataStore.identifier)
            profile.context.exceptions.set(true, for: URL(string: "https://example.com"))
            let browser = BrowserModel(profile: profile)
            browser.newTab()
            let privateBrowser = BrowserModel.makePrivate()
            privateBrowser.newTab()

            await profile.clear(.everything)

            #expect(await old.httpCookieStore.allCookies().isEmpty)
            #expect(await profile.context.dataStore.httpCookieStore.allCookies().isEmpty)
            #expect(profile.context.exceptions.sites.isEmpty)
            #expect(defaults.stringArray(forKey: SettingsKey.allowedSites) == [])
            #expect(browser.tabs.count == 1)
            #expect(browser.context === profile.context)
            #expect(browser.selectedTab.webView?.configuration.websiteDataStore.identifier != oldID)
            #expect(privateBrowser.tabs.count == 2)
            #expect(defaults.string(forKey: SettingsKey.storeID) != oldID.uuidString)
            #expect(await !WKWebsiteDataStore.allDataStoreIdentifiers.contains(oldID))
            #expect(defaults.stringArray(forKey: SettingsKey.discardedStores) == [])
            #expect(defaults.bool(forKey: SettingsKey.erasesOldStore))
            browser.windowWillClose()
        }
    }

    @Test func clearingByTimeKeepsTheStore() async throws {
        try await withDefaults { defaults in
            let profile = BrowsingProfile(defaults: defaults, oldStore: .nonPersistent(), library: emptyLibrary())
            await profile.context.prepare()
            let context = profile.context
            await context.dataStore.httpCookieStore.setCookie(try cookie())
            context.exceptions.set(true, for: URL(string: "https://example.com"))
            await profile.clear(.hour)
            #expect(profile.context === context)
            #expect(await context.dataStore.httpCookieStore.allCookies().isEmpty)
            #expect(context.exceptions.sites == ["example.com"])
        }
    }

    @Test func clearingOneSiteKeepsTheOthers() async throws {
        try await withDefaults { defaults in
            let profile = BrowsingProfile(defaults: defaults, oldStore: .nonPersistent(), library: emptyLibrary())
            await profile.context.prepare()
            await profile.context.dataStore.httpCookieStore.setCookie(try cookie(domain: "example.com"))
            await profile.context.dataStore.httpCookieStore.setCookie(try cookie(domain: "example.org"))
            #expect(await profile.sites() == ["example.com", "example.org"])
            await profile.clear(sites: ["example.com"])
            #expect(await profile.sites() == ["example.org"])
        }
    }

    @Test func eraseOnlyWhatBelongsToTheDefaultStore() async throws {
        try await withDefaults { defaults in
            defaults.set(true, forKey: SettingsKey.erasesOldStore)
            defaults.set(true, forKey: SettingsKey.hasCarriedOver)
            let library = emptyLibrary()
            let gone = ["WebKit/WebsiteData/Default/a", "Caches/WebKit/HSTS/a", "Cookies/Cookies.binarycookies"]
            let kept = ["WebKit/WebsiteDataStore/a", "WebKit/ContentRuleLists/a", "Preferences/a"]
            for path in gone + kept {
                let file = library.appending(path: path)
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data().write(to: file)
            }
            _ = BrowsingProfile(defaults: defaults, oldStore: .nonPersistent(), library: library)
            for path in gone { #expect(!FileManager.default.fileExists(atPath: library.appending(path: path).path)) }
            for path in kept { #expect(FileManager.default.fileExists(atPath: library.appending(path: path).path)) }
            #expect(!defaults.bool(forKey: SettingsKey.erasesOldStore))
        }
    }
}

private func cookie(name: String = "n", domain: String = "example.com") throws -> HTTPCookie {
    try #require(HTTPCookie(properties: [
        .domain: domain, .path: "/", .name: name, .value: "v", .secure: "TRUE",
        .expires: Date(timeIntervalSinceNow: 3600), HTTPCookiePropertyKey("HttpOnly"): "TRUE",
    ]))
}
