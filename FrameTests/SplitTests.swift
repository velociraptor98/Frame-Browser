import Foundation
import Testing
@testable import Frame

/// Two tabs side by side.
struct SplitTests {
    /// A window with tabs a, b, c and d in its first section; d is selected.
    private func browser() -> (BrowserModel, [BrowserTab]) {
        let browser = BrowserModel.makePrivate()
        browser.newTab(); browser.newTab(); browser.newTab()
        return (browser, browser.tabs)
    }

    @Test func aTabDroppedOnThePageJoinsTheOneOnDisplay() {
        let (browser, tabs) = browser()
        browser.split(tabs[0], on: .trailing)
        #expect(browser.shownTabs.map(\.id) == [tabs[3].id, tabs[0].id])
        #expect(browser.selectedTab === tabs[0]) // the keyboard goes with the dropped tab
        #expect(browser.tabs.map(\.id) == [tabs[1], tabs[2], tabs[3], tabs[0]].map(\.id)) // next to each other
        #expect(browser.isSplit(tabs[3]))
    }

    @Test func onTheLeadingSideItComesFirst() {
        let (browser, tabs) = browser()
        browser.split(tabs[1], on: .leading)
        #expect(browser.shownTabs.map(\.id) == [tabs[1].id, tabs[3].id])
        #expect(browser.tabs.map(\.id) == [tabs[0], tabs[2], tabs[1], tabs[3]].map(\.id))
    }

    @Test func aTabCannotBeSplitWithItself() {
        let (browser, tabs) = browser()
        #expect(!browser.canSplit(tabs[3], on: .leading))
        #expect(!browser.canSplit(tabs[3], on: .trailing))
        browser.split(tabs[3], on: .leading)
        #expect(browser.shownTabs.count == 1)
    }

    @Test func droppingOnTheOtherSideSwaps() {
        let (browser, tabs) = browser()
        browser.split(tabs[0], on: .trailing)
        #expect(!browser.canSplit(tabs[0], on: .trailing)) // there already
        browser.split(tabs[0], on: .leading)
        #expect(browser.shownTabs.map(\.id) == [tabs[0].id, tabs[3].id])
    }

    @Test func aThirdTabTakesThePlaceOfTheOneOnItsSide() {
        let (browser, tabs) = browser()
        browser.split(tabs[0], on: .trailing)
        browser.split(tabs[1], on: .trailing)
        #expect(browser.shownTabs.map(\.id) == [tabs[3].id, tabs[1].id])
        #expect(!browser.isSplit(tabs[0]))
        #expect(browser.currentSection.pairs.count == 1)
    }

    @Test func pairsStayWhileOtherTabsAreShown() {
        let (browser, tabs) = browser()
        browser.split(tabs[0], on: .trailing)
        browser.select(tabs[1])
        #expect(browser.shownTabs.map(\.id) == [tabs[1].id])
        // A second pair, beside the first.
        browser.split(tabs[2], on: .leading)
        #expect(browser.currentSection.pairs.count == 2)
        browser.select(tabs[3])
        #expect(browser.shownTabs.map(\.id) == [tabs[3].id, tabs[0].id])
        #expect(browser.selectedTab === tabs[3])
    }

    @Test func closingOneSideLeavesTheOther() {
        let (browser, tabs) = browser()
        browser.split(tabs[0], on: .trailing)
        browser.close(tabs[0])
        #expect(browser.selectedTab === tabs[3])
        #expect(browser.shownTabs.count == 1)
        #expect(browser.currentSection.pairs.isEmpty)
    }

    @Test func exitingKeepsBothTabs() {
        let (browser, tabs) = browser()
        browser.split(tabs[0], on: .trailing)
        browser.separate(tabs[3])
        #expect(browser.shownTabs.map(\.id) == [tabs[0].id])
        #expect(browser.tabs.count == 4)
    }

    @Test func movingOneSideToAnotherSectionEndsTheSplit() {
        let (browser, tabs) = browser()
        browser.split(tabs[0], on: .trailing)
        browser.move(tabs[3], to: browser.sections[1])
        #expect(browser.currentSection.pairs.isEmpty)
        #expect(browser.shownTabs.count == 1)
        #expect(browser.sections[1].pairs.isEmpty)
    }

    @Test func newTabsGoAfterThePairNotBetween() {
        let (browser, tabs) = browser()
        browser.split(tabs[1], on: .trailing) // d, b at the end
        browser.select(tabs[3])
        browser.duplicate(tabs[3]) // no address: nothing
        let child = browser.addTab(openedBy: tabs[3], configuration: browser.context.makeConfiguration())
        let ids = browser.tabs.map(\.id)
        let pairStart = try! #require(ids.firstIndex(of: tabs[3].id))
        #expect(ids[pairStart + 1] == tabs[1].id)
        #expect(ids.firstIndex(of: child.id)! > pairStart + 1)
    }

    @Test func aTabPassesAPairWhole() {
        let (browser, tabs) = browser()
        browser.split(tabs[2], on: .trailing) // a, b, d, c
        #expect(browser.tabs.map(\.id) == [tabs[0], tabs[1], tabs[3], tabs[2]].map(\.id))
        #expect(browser.step(tabs[1], by: 1) == 2)
        #expect(browser.tabs.map(\.id) == [tabs[0], tabs[3], tabs[2], tabs[1]].map(\.id))
        #expect(browser.step(tabs[3], by: -1) == 0) // half of a pair stays put
        #expect(browser.step(tabs[1], by: -1) == 2)
        #expect(browser.step(tabs[1], by: -1) == 1)
        #expect(browser.tabs.map(\.id) == [tabs[1], tabs[0], tabs[3], tabs[2]].map(\.id))
    }

    @Test func closingOtherTabsEndsTheSplit() {
        let (browser, tabs) = browser()
        browser.split(tabs[0], on: .trailing)
        browser.closeOthers(than: tabs[0])
        #expect(browser.currentSection.pairs.isEmpty)
        #expect(browser.tabs.map(\.id) == [tabs[0].id])
    }
}
