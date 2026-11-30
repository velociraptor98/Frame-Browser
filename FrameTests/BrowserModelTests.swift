import Foundation
import Testing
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

    @Test func textTypedOnTheStartPageIsTakenOverOnce() {
        let browser = BrowserModel()
        browser.editAddress(typed: "a")
        #expect(browser.isEditingAddress)
        #expect(browser.takeTypedAddress() == "a")
        #expect(browser.takeTypedAddress() == nil)
        browser.editAddress()
        #expect(browser.takeTypedAddress() == nil)
    }

    @Test func closingSelectsANeighbour() {
        let browser = BrowserModel()
        browser.newTab(); browser.newTab()
        browser.selectTab(number: 2)
        browser.close(browser.selectedTab)
        #expect(browser.tabs.count == 2)
        #expect(browser.selectedTab === browser.tabs[1])
    }

    @Test func selectionWrapsAndIgnoresMissingNumbers() {
        let browser = BrowserModel()
        browser.newTab(); browser.newTab()
        browser.selectTab(offset: 1)
        #expect(browser.selectedTab === browser.tabs[0])
        browser.selectTab(offset: -1)
        #expect(browser.selectedTab === browser.tabs[2])
        browser.selectTab(number: 7)
        #expect(browser.selectedTab === browser.tabs[2])
        browser.selectTab(number: 1); browser.selectTab(number: 9)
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
        browser.moveTabs(from: [0], to: 3)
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
        let child = browser.addTab(openedBy: opener, configuration: .frameDefault())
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
