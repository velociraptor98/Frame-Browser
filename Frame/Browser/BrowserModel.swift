import Foundation
import Observation
import SwiftUI
import WebKit

/// The state of one browser window.
@Observable
final class BrowserModel {
    private(set) var tabs: [BrowserTab]
    private(set) var selectedTab: BrowserTab

    /// Whether the address field is being edited, which keeps the address panel open.
    var isEditingAddress = false
    /// Bumped on every ⌘L so the field refocuses and reselects even when already open.
    private(set) var addressFocusRequest = 0
    /// Text typed on the start page, which the address field takes over.
    @ObservationIgnored private var typedAddress: String?

    init() {
        let tab = BrowserTab()
        tabs = [tab]
        selectedTab = tab
        tab.browser = self
    }

    // MARK: Address

    /// - Parameter typed: what the field starts with, instead of the current address. Adds up until
    ///   the field has taken it.
    func editAddress(typed: String? = nil) {
        if let typed { typedAddress = (typedAddress ?? "") + typed }
        isEditingAddress = true
        addressFocusRequest += 1
    }

    func takeTypedAddress() -> String? {
        defer { typedAddress = nil }
        return typedAddress
    }

    func open(_ action: AddressAction) {
        isEditingAddress = false
        selectedTab.open(action)
    }

    // MARK: Tabs

    func newTab() {
        insert(BrowserTab(), after: tabs.last) // the start page is ready for typing
    }

    /// Adds a tab for a window opened by a page, and shows it.
    func addTab(openedBy opener: BrowserTab, configuration: WKWebViewConfiguration) -> BrowserTab {
        let tab = BrowserTab(configuration: configuration, opener: opener)
        insert(tab, after: opener)
        return tab
    }

    func duplicate(_ tab: BrowserTab) {
        guard let url = tab.url else { return }
        let copy = BrowserTab()
        insert(copy, after: tab)
        copy.open(.visit(url))
    }

    func select(_ tab: BrowserTab) {
        guard tab !== selectedTab, tabs.contains(where: { $0 === tab }) else { return }
        isEditingAddress = false
        selectedTab = tab
    }

    /// Moves the selection, wrapping around.
    func selectTab(offset: Int) {
        guard let index = tabs.firstIndex(where: { $0 === selectedTab }) else { return }
        select(tabs[(index + offset + tabs.count) % tabs.count])
    }

    /// 1-based; 9 means the last tab.
    func selectTab(number: Int) {
        if number == 9 { select(tabs[tabs.count - 1]) } else if tabs.indices.contains(number - 1) { select(tabs[number - 1]) }
    }

    /// Closes a tab. Closing the last one closes the window.
    func close(_ tab: BrowserTab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        guard tabs.count > 1 else {
            tab.webView?.window?.performClose(nil)
            return
        }
        tabs.remove(at: index)
        if selectedTab === tab {
            let opener = tab.opener.flatMap { opener in tabs.first { $0 === opener } }
            isEditingAddress = false
            selectedTab = opener ?? tabs[min(index, tabs.count - 1)]
        }
        shutDown([tab])
    }

    func closeOthers(than tab: BrowserTab) {
        guard tabs.contains(where: { $0 === tab }) else { return }
        select(tab)
        let others = tabs.filter { $0 !== tab }
        tabs = [tab]
        shutDown(others)
    }

    /// The window is closing. SwiftUI may keep this model around, so leave it empty.
    func windowWillClose() {
        let closing = tabs
        let blank = BrowserTab()
        blank.browser = self
        tabs = [blank]
        selectedTab = blank
        isEditingAddress = false
        shutDown(closing)
    }

    private func shutDown(_ closing: [BrowserTab]) {
        for tab in closing {
            // Tabs it opened can no longer go back to it.
            for child in tabs where child.opener === tab { child.opener = nil }
            tab.shutDown()
        }
    }

    func moveTabs(from source: IndexSet, to destination: Int) {
        tabs.move(fromOffsets: source, toOffset: destination)
    }

    private func insert(_ tab: BrowserTab, after neighbour: BrowserTab?) {
        tab.browser = self
        let index = tabs.firstIndex { $0 === neighbour }.map { $0 + 1 } ?? tabs.endIndex
        tabs.insert(tab, at: index)
        isEditingAddress = false
        selectedTab = tab
    }
}
