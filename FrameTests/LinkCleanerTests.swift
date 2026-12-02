import Foundation
import Testing
@testable import Frame

struct LinkCleanerTests {
    @Test(arguments: [
        ("https://a.example/p?utm_source=news&utm_medium=email", "https://a.example/p"),
        ("https://a.example/p?id=7&utm_campaign=x&page=2", "https://a.example/p?id=7&page=2"),
        ("https://a.example/?fbclid=abc#top", "https://a.example/#top"),
        ("https://a.example/?GCLID=abc&q=a+b%26c", "https://a.example/?q=a+b%26c"),
        ("https://a.example/?q=1&mc_eid=x&_hsenc=y&msclkid=z", "https://a.example/?q=1"),
        ("https://a.example/?utm%5Fsource=x&a", "https://a.example/?a"),
        ("https://a.example/?a=1&&b=2&igshid=x", "https://a.example/?a=1&&b=2"),
    ])
    func removesTrackingParameters(address: String, expected: String) throws {
        let cleaned = try #require(LinkCleaner.cleaned(URL(string: address)!))
        #expect(cleaned.absoluteString == expected)
    }

    @Test(arguments: [
        "https://a.example/p",
        "https://a.example/p?id=7&page=2",
        "https://a.example/?utm_=1&utm=2&notutm_source=3", // only the names themselves
        "https://a.example/?tag=creator-20&ref=home", // affiliate codes and a site's own
        "https://a.example/#utm_source=x",
        "mailto:a@example.com?utm_source=x",
    ])
    func leavesOtherAddressesAlone(address: String) {
        #expect(LinkCleaner.cleaned(URL(string: address)!) == nil)
    }
}

/// With real pages: nothing here reaches the network, or needs it to answer.
@MainActor
struct LinkCleaningTests {
    private func page(in context: BrowsingContext = .makePrivate()) async throws -> BrowserTab {
        await ContentBlocker.shared.prepare()
        let tab = BrowserTab(context: context)
        tab.webView?.loadSimulatedRequest(
            URLRequest(url: URL(string: "https://site.example/")!), responseHTML: "<!doctype html><title>site</title>")
        for _ in 0..<100 where tab.title != "site" { try await Task.sleep(for: .milliseconds(20)) }
        try #require(tab.title == "site")
        return tab
    }

    /// Where WebKit is headed, which it reports as soon as a load begins.
    private func destination(of tab: BrowserTab, otherThan start: URL?) async throws -> URL? {
        for _ in 0..<150 where tab.webView?.url == start { try await Task.sleep(for: .milliseconds(20)) }
        return tab.webView?.url
    }

    @Test func whatTheUserOpensIsCleanedBeforeItShows() async throws {
        let tab = try await page()
        // Documentation address: never answers.
        tab.open(.visit(URL(string: "https://192.0.2.1/a?utm_source=x&id=7")!))
        #expect(tab.url?.absoluteString == "https://192.0.2.1/a?id=7")
        tab.shutDown()
    }

    @Test func aPagesNavigationIsCleaned() async throws {
        let tab = try await page()
        let start = tab.webView?.url
        _ = try await tab.webView?.evaluateJavaScript("location = 'https://192.0.2.1/a?fbclid=x&id=7'")
        #expect(try await destination(of: tab, otherThan: start)?.absoluteString == "https://192.0.2.1/a?id=7")
        tab.shutDown()
    }

    /// Started again from the tab a link opened, as no page of the user's own.
    @Test func aNewTabIsCleaned() async throws {
        let browser = BrowserModel.makePrivate()
        let tab = browser.selectedTab
        await ContentBlocker.shared.prepare()
        tab.webView?.loadSimulatedRequest(
            URLRequest(url: URL(string: "https://site.example/")!), responseHTML: "<!doctype html><title>site</title>")
        for _ in 0..<100 where tab.title != "site" { try await Task.sleep(for: .milliseconds(20)) }
        _ = try await tab.webView?.evaluateJavaScript("open('https://192.0.2.1/a?gclid=x&id=7'); 1")
        let opened = try #require(browser.tabs.first { $0 !== tab })
        #expect(try await destination(of: opened, otherThan: nil)?.absoluteString == "https://192.0.2.1/a?id=7")
        browser.windowWillClose()
    }

    @Test func notWhereBlockingIsOff() async throws {
        let context = BrowsingContext.makePrivate()
        context.exceptions.set(true, for: URL(string: "https://192.0.2.1/")!)
        let tab = try await page(in: context)
        let start = tab.webView?.url
        _ = try await tab.webView?.evaluateJavaScript("location = 'https://192.0.2.1/a?fbclid=x'")
        #expect(try await destination(of: tab, otherThan: start)?.absoluteString == "https://192.0.2.1/a?fbclid=x")
        tab.shutDown()
    }
}
