import Foundation
import Testing
import WebKit
@testable import Frame

struct SectionTests {
    /// A tab that isn't just a start page.
    private func openPage(in browser: BrowserModel) -> BrowserTab {
        browser.newTab()
        browser.selectedTab.loadError = .init(title: "Page", message: "", url: URL(string: "https://example.com"))
        return browser.selectedTab
    }

    @Test func thereAreFourAndTheFirstIsCurrent() {
        let browser = BrowserModel.makePrivate()
        #expect(browser.sections.map(\.number) == [1, 2, 3, 4])
        #expect(browser.sections.map(\.name) == ["Personal", "Work", "Reading", "Side project"])
        #expect(browser.sections.map(\.symbol) == [.house, .briefcase, .book, .leaf])
        #expect(browser.currentSection === browser.sections[0])
        #expect(browser.sections.map(\.tabs.count) == [1, 0, 0, 0])
    }

    @Test func eachSectionKeepsItsTabsAndSelection() {
        let browser = BrowserModel.makePrivate()
        browser.newTab(); browser.newTab()
        browser.selectTab(offset: -1)
        let first = browser.tabs.map(\.id), selected = browser.selectedTab
        browser.editAddress()
        browser.selectSection(number: 3)
        #expect(!browser.isEditingAddress)
        #expect(browser.tabs.count == 1)
        #expect(browser.selectedTab.isEmpty)
        browser.newTab()
        #expect(browser.tabs.count == 2)
        browser.selectSection(number: 1)
        #expect(browser.tabs.map(\.id) == first)
        #expect(browser.selectedTab === selected)
    }

    @Test func missingNumbersAreIgnored() {
        let browser = BrowserModel.makePrivate()
        browser.selectSection(number: 0); browser.selectSection(number: 5)
        #expect(browser.currentSection.number == 1)
    }

    @Test func selectingATabGoesToItsSection() {
        let browser = BrowserModel.makePrivate()
        let tab = browser.selectedTab
        browser.newTab()
        browser.selectSection(number: 2)
        browser.select(tab)
        #expect(browser.currentSection.number == 1)
        #expect(browser.selectedTab === tab)
    }

    @Test func closingTheLastTabReturnsToTheSectionUsedBefore() {
        let browser = BrowserModel.makePrivate()
        for number in [1, 3, 2] {
            browser.selectSection(number: number)
            _ = openPage(in: browser)
        }
        browser.selectSection(number: 4)
        let tab = browser.selectedTab
        browser.close(tab)
        #expect(browser.currentSection.number == 2)
        #expect(browser.sections[3].tabs.isEmpty)
        #expect(tab.webView == nil)
    }

    @Test func closingTheLastTabSkipsStartPagesElsewhere() {
        let browser = BrowserModel.makePrivate()
        browser.selectSection(number: 2)
        let tab = browser.selectedTab
        browser.close(tab) // would close the window, which this one doesn't have
        #expect(browser.selectedTab === tab)
    }

    @Test func closingATabElsewhereStaysHere() {
        let browser = BrowserModel.makePrivate()
        let tab = browser.selectedTab
        browser.selectSection(number: 2)
        browser.editAddress()
        browser.close(tab)
        #expect(browser.currentSection.number == 2)
        #expect(browser.isEditingAddress)
        #expect(browser.sections[0].tabs.isEmpty)
        #expect(tab.webView == nil)
    }

    @Test func closingOthersLeavesOtherSectionsAlone() {
        let browser = BrowserModel.makePrivate()
        let elsewhere = openPage(in: browser)
        browser.selectSection(number: 2)
        browser.newTab()
        browser.closeOthers(than: browser.selectedTab)
        #expect(browser.tabs.count == 1)
        #expect(elsewhere.webView != nil)
    }

    @Test func movedTabWaitsInItsNewSection() {
        let browser = BrowserModel.makePrivate()
        let tab = openPage(in: browser)
        browser.selectSection(number: 2)
        let blank = browser.selectedTab
        browser.selectSection(number: 1)
        browser.move(tab, to: browser.sections[1])
        #expect(browser.currentSection.number == 1)
        #expect(browser.selectedTab !== tab)
        #expect(browser.sections[1].tabs.map(\.id) == [tab.id])
        #expect(browser.sections[1].selectedTab === tab)
        #expect(tab.webView != nil)
        #expect(blank.webView == nil) // only held the place
    }

    @Test func movingTheOnlyTabLeavesAStartPage() {
        let browser = BrowserModel.makePrivate()
        let tab = browser.selectedTab
        browser.move(tab, to: browser.sections[3])
        #expect(browser.tabs.count == 1)
        #expect(browser.selectedTab !== tab)
        #expect(browser.sections[3].tabs.map(\.id) == [tab.id])
    }

    @Test func movedTabsAndTheirOpenersPartWays() {
        let browser = BrowserModel.makePrivate()
        let opener = openPage(in: browser)
        let child = browser.addTab(openedBy: opener, configuration: browser.context.makeConfiguration())
        browser.move(opener, to: browser.sections[1])
        #expect(child.opener == nil)
        let grandchild = browser.addTab(openedBy: child, configuration: browser.context.makeConfiguration())
        browser.move(grandchild, to: browser.sections[1])
        #expect(grandchild.opener == nil)
    }

    @Test func aPageElsewhereCannotTakeOver() {
        let browser = BrowserModel.makePrivate()
        let opener = openPage(in: browser)
        browser.selectSection(number: 2)
        let here = browser.selectedTab
        browser.editAddress()
        let child = browser.addTab(openedBy: opener, configuration: browser.context.makeConfiguration())
        #expect(browser.selectedTab === here)
        #expect(browser.isEditingAddress)
        #expect(browser.sections[0].selectedTab === child)
        #expect(browser.tabs.count == 1)
    }

    @Test func newTabInASectionGoesThere() {
        let browser = BrowserModel.makePrivate()
        browser.newTab(in: browser.sections[1])
        #expect(browser.currentSection.number == 2)
        #expect(browser.tabs.count == 1)
        _ = openPage(in: browser)
        browser.selectSection(number: 1)
        browser.newTab(in: browser.sections[1])
        #expect(browser.tabs.count == 3)
        #expect(browser.selectedTab.isEmpty)
    }

    @Test func closingTheWindowEmptiesEverySection() {
        let browser = BrowserModel.makePrivate()
        for number in 1...4 { browser.selectSection(number: number) }
        let tabs = browser.sections.flatMap(\.tabs)
        browser.windowWillClose()
        #expect(tabs.count == 4)
        #expect(tabs.allSatisfy { $0.webView == nil })
        #expect(browser.sections.map(\.tabs.count) == [1, 0, 0, 0])
    }

    @Test func aPageCanOnlyCloseItselfWithoutMovingTheUser() throws {
        let browser = BrowserModel.makePrivate()
        let tab = browser.selectedTab
        browser.selectSection(number: 2)
        _ = openPage(in: browser)
        browser.selectSection(number: 1)
        let webView = try #require(tab.webView)
        webView.uiDelegate?.webViewDidClose?(webView)
        #expect(browser.selectedTab === tab)
        browser.selectSection(number: 2)
        webView.uiDelegate?.webViewDidClose?(webView)
        #expect(browser.sections[0].tabs.isEmpty)
        #expect(browser.currentSection.number == 2)
    }
}

struct SectionCardTests {
    @Test func keyboardCardStaysUntilDismissed() async throws {
        let hover = TabHover()
        hover.show(TabSection(number: 2), highlight: 0)
        hover.left()
        try await Task.sleep(for: .milliseconds(500))
        #expect(hover.shown == .section(2))
        hover.dismiss()
        #expect(hover.shown == nil)
        #expect(hover.highlight == nil)
    }

    @Test func pointerTakesOverFromTheKeyboard() {
        let hover = TabHover()
        hover.show(TabSection(number: 2), highlight: 0)
        hover.enteredRow(.section(3))
        #expect(hover.shown == .section(3))
        #expect(hover.highlight == nil)
    }

    @Test func onlyClosedTabsAreForgotten() {
        let hover = TabHover(), open = UUID(), closed = UUID()
        hover.frames = [.tab(open): .zero, .tab(closed): .zero, .section(1): .zero]
        hover.keepOnly([open])
        #expect(Set(hover.frames.keys) == [.tab(open), .section(1)])
    }
}
