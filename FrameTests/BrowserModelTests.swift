import Foundation
import Testing
import WebKit
@testable import Frame

struct BrowserModelTests {
    @Test func newTabIsSelectedAndShowsTheStartPage() {
        let browser = BrowserModel()
        browser.editAddress()
        browser.newTab()
        #expect(browser.tabs.count == 2)
        #expect(browser.selectedTab === browser.tabs[1])
        #expect(!browser.isEditingAddress)
        #expect(browser.selectedTab.isEmpty)
    }

    @Test func closingSelectsANeighbour() {
        let browser = BrowserModel()
        browser.newTab(); browser.newTab()
        browser.select(browser.tabs[1])
        browser.close(browser.selectedTab)
        #expect(browser.tabs.count == 2)
        #expect(browser.selectedTab === browser.tabs[1])
    }

    @Test func selectionWraps() {
        let browser = BrowserModel()
        browser.newTab(); browser.newTab()
        browser.selectTab(offset: 1)
        #expect(browser.selectedTab === browser.tabs[0])
        browser.selectTab(offset: -1)
        #expect(browser.selectedTab === browser.tabs[2])
    }

    @Test func closeOthersKeepsTheGivenTab() {
        let browser = BrowserModel()
        browser.newTab(); browser.newTab()
        let kept = browser.tabs[0]
        browser.closeOthers(than: kept)
        #expect(browser.tabs.count == 1)
        #expect(browser.selectedTab === kept)
    }

    @Test func movingTabsKeepsTheSelection() {
        let browser = BrowserModel()
        browser.newTab(); browser.newTab()
        let ids = browser.tabs.map(\.id), selected = browser.selectedTab
        browser.step(browser.tabs[0], by: 1)
        browser.step(browser.tabs[1], by: 1)
        #expect(browser.step(browser.tabs[2], by: 1) == 0) // the end
        #expect(browser.tabs.map(\.id) == [ids[1], ids[2], ids[0]])
        #expect(browser.selectedTab === selected)
    }
}

/// A closed page must stop: it would otherwise keep playing sound.
struct TabShutdownTests {
    @Test func closingATabReleasesItsPage() {
        let browser = BrowserModel()
        browser.newTab()
        let tab = browser.selectedTab
        browser.close(tab)
        #expect(tab.webView == nil)
        #expect(browser.selectedTab.webView != nil)
    }

    @Test func closingOthersReleasesTheirPages() {
        let browser = BrowserModel()
        browser.newTab(); browser.newTab()
        let others = Array(browser.tabs.dropFirst())
        browser.closeOthers(than: browser.tabs[0])
        #expect(others.allSatisfy { $0.webView == nil })
    }

    @Test func closingTheWindowReleasesEveryPage() {
        let browser = BrowserModel()
        browser.newTab()
        let tabs = browser.tabs
        browser.windowWillClose()
        #expect(tabs.allSatisfy { $0.webView == nil })
        #expect(browser.tabs.count == 1)
        #expect(browser.selectedTab.isEmpty)
    }

    @Test func childOfAClosedTabCannotGoBackToIt() {
        let browser = BrowserModel()
        let opener = browser.selectedTab
        let child = browser.addTab(openedBy: opener, configuration: BrowsingContext.makePrivate().makeConfiguration())
        #expect(child.canGoBack)
        browser.close(opener)
        #expect(!child.canGoBack)
    }

    @Test func aClosedTabIgnoresFurtherActions() {
        let browser = BrowserModel()
        browser.newTab()
        let tab = browser.selectedTab
        browser.close(tab)
        tab.reload(); tab.goBack(); tab.goForward(); tab.stop()
        tab.open(.visit(URL(string: "https://example.com")!))
        browser.close(tab)
        #expect(tab.webView == nil)
        #expect(browser.tabs.count == 1)
    }
}

/// Nothing a tab leaves behind may stay in memory.
struct TabMemoryTests {
    /// Waits for what WebKit releases a little later.
    private func isGone(_ object: () -> AnyObject?) async throws -> Bool {
        for _ in 0..<100 where object() != nil { try await Task.sleep(for: .milliseconds(50)) }
        return object() == nil
    }

    @Test func closedTabsLeaveNothing() async throws {
        let browser = BrowserModel.makePrivate()
        browser.newTab()
        weak var tab: BrowserTab?, webView: WKWebView?, controller: WKUserContentController?
        do {
            let closing = browser.selectedTab
            #expect(await closing.prepare())
            closing.installRules(for: URL(string: "https://example.com"))
            #expect(closing.installedRules?.hides == true)
            (tab, webView) = (closing, closing.webView)
            controller = webView?.configuration.userContentController
            browser.close(closing)
        }
        #expect(try await isGone { controller })
        #expect(try await isGone { webView })
        #expect(try await isGone { tab })
    }

    @Test func aBrowserThatIsNeverShownLeavesNothing() async throws {
        weak var model: BrowserModel?, controller: WKUserContentController?
        do {
            let browser = BrowserModel.makePrivate()
            #expect(await browser.selectedTab.prepare())
            browser.selectedTab.installRules(for: URL(string: "https://example.com"))
            model = browser
            controller = browser.selectedTab.webView?.configuration.userContentController
        }
        #expect(try await isGone { model })
        #expect(try await isGone { controller })
    }

    @Test func closedWindowsLeaveNoTabsInAnySection() async throws {
        let browser = BrowserModel.makePrivate()
        for number in 1...4 { browser.selectSection(number: number); browser.newTab() }
        let tabs = NSHashTable<BrowserTab>.weakObjects()
        for tab in browser.sections.flatMap(\.tabs) { tabs.add(tab) }
        #expect(tabs.allObjects.count == 8)
        browser.windowWillClose()
        #expect(try await isGone { tabs.allObjects.first })
    }
}
