import AppKit
import Foundation
import Observation
import SwiftUI
import WebKit

/// The state of one browser window.
@Observable
final class BrowserModel {
    /// Where this window's pages keep their data.
    @ObservationIgnored private(set) var context: BrowsingContext
    let isPrivate: Bool
    /// The pages kept in each section, which private windows only read.
    let saved: SavedTabs
    let sections = (1...TabSection.count).map { TabSection(number: $0) }
    /// The section on display, which always has a tab.
    private(set) var currentSection: TabSection
    /// Latest first.
    @ObservationIgnored private var recentSections: [TabSection]

    /// The tabs on display, which are those of the current section.
    var tabs: [BrowserTab] { currentSection.tabs }
    /// In a split, the side that has the keyboard, which the toolbar acts on.
    var selectedTab: BrowserTab { currentSection.selectedTab! }
    /// The selected tab, beside its partner in a split.
    var shownTabs: [BrowserTab] { currentSection.shownTabs }

    /// Whether the address field is being edited, which keeps the address panel open.
    var isEditingAddress = false
    /// Bumped on every ⌘L so the field refocuses and reselects even when already open.
    private(set) var addressFocusRequest = 0
    /// Bumped to show or hide the current section's list of tabs.
    private(set) var tabListRequest = 0
    /// Bumped when the keyboard moves to the next or previous tab, which closes any card.
    private(set) var tabStepRequest = 0
    /// Bumped to show that the selected tab is saved.
    private(set) var savedRequest = 0
    /// Bumped to show the list of downloads.
    private(set) var downloadsRequest = 0
    /// Whether the History list is open.
    var isShowingHistory = false

    /// A window that shares its data with the other normal ones.
    convenience init(profile: BrowsingProfile = .shared, saved: SavedTabs = .shared) {
        self.init(context: profile.context, saved: saved)
        profile.register(self)
    }

    static func makePrivate(saved: SavedTabs = .shared) -> BrowserModel {
        BrowserModel(context: .makePrivate(), saved: saved)
    }

    private init(context: BrowsingContext, saved: SavedTabs) {
        self.context = context
        self.saved = saved
        isPrivate = context.isPrivate
        currentSection = sections[0]
        recentSections = sections
        currentSection.insert(makeTab(), after: nil)
    }

    // MARK: Address

    func editAddress() {
        isEditingAddress = true
        addressFocusRequest += 1
    }

    func open(_ action: AddressAction) {
        isEditingAddress = false
        selectedTab.open(action)
    }

    // MARK: Tabs

    func newTab() { insert(makeTab(), after: tabs.last) } // the start page is ready for typing

    /// Adds a tab for a window opened by a page, and shows it unless that page is in another section.
    func addTab(openedBy opener: BrowserTab, configuration: WKWebViewConfiguration) -> BrowserTab {
        let tab = BrowserTab(context: context, configuration: configuration, opener: opener)
        insert(tab, after: opener)
        return tab
    }

    func duplicate(_ tab: BrowserTab) {
        guard let url = tab.url else { return }
        let copy = makeTab()
        insert(copy, after: tab)
        copy.open(.visit(url))
    }

    /// Shows a tab, whichever section it is in.
    func select(_ tab: BrowserTab) {
        guard tab !== selectedTab, let section = section(of: tab) else { return }
        isEditingAddress = false
        section.select(tab)
        select(section)
    }

    /// Moves the selection, wrapping around.
    func selectTab(offset: Int) {
        guard let index = tabs.firstIndex(where: { $0 === selectedTab }) else { return }
        tabStepRequest += 1
        select(tabs[(index + offset + tabs.count) % tabs.count])
    }

    /// Closes a tab. Closing a section's last one goes back to the section used before, or closes
    /// the window when there is nothing in the others.
    func close(_ tab: BrowserTab) {
        guard let section = section(of: tab) else { return }
        if section === currentSection, section.tabs.count == 1 {
            guard let next = recentSections.first(where: { $0 !== section && $0.hasPages }) else {
                tab.webView?.window?.performClose(nil)
                return
            }
            select(next)
        } else if tab === selectedTab {
            isEditingAddress = false
        }
        section.remove(tab)
        shutDown([tab])
    }

    /// Closes the other tabs of its section.
    func closeOthers(than tab: BrowserTab) {
        guard let section = section(of: tab) else { return }
        select(tab)
        let others = section.tabs.filter { $0 !== tab }
        section.replaceTabs(with: tab)
        shutDown(others)
    }

    // MARK: Sections

    func section(of tab: BrowserTab) -> TabSection? { sections.first { $0.contains(tab) } }

    func select(_ section: TabSection) {
        guard section !== currentSection else { return }
        if section.tabs.isEmpty { section.insert(makeTab(), after: nil) }
        isEditingAddress = false
        currentSection = section
        recentSections.removeAll { $0 === section }
        recentSections.insert(section, at: 0)
    }

    /// 1-based.
    func selectSection(number: Int) {
        if sections.indices.contains(number - 1) { select(sections[number - 1]) }
    }

    func newTab(in section: TabSection) {
        let hadPages = section.hasPages
        select(section)
        if hadPages { newTab() } // otherwise it shows its start page
    }

    /// Shows or hides the current section's list of tabs.
    func toggleTabList() {
        isEditingAddress = false
        tabListRequest += 1
    }

    /// Adds a tab to the end of another section, without going there.
    func move(_ tab: BrowserTab, to section: TabSection) {
        guard let source = self.section(of: tab), source !== section else { return }
        if tab === selectedTab { isEditingAddress = false }
        unlinkChildren(of: tab)
        tab.opener = nil
        source.separate(tab)
        // The section on display is never empty.
        if source === currentSection, source.tabs.count == 1 { source.insert(makeTab(), after: tab) }
        source.remove(tab)
        let blank = section.hasPages ? [] : section.tabs
        section.insert(tab, after: section.tabs.last)
        blank.forEach(section.remove)
        shutDown(blank)
    }

    // MARK: Saved tabs

    /// Not from a private window, which leaves nothing behind.
    func canSave(_ tab: BrowserTab) -> Bool { !isPrivate && SavedTab.address(tab.pageURL) != nil }

    /// Whether the tab's section has its page.
    func isSaved(_ tab: BrowserTab) -> Bool { savedTab(for: tab) != nil }

    func toggleSaved(_ tab: BrowserTab) {
        guard canSave(tab), let section = section(of: tab) else { return }
        if let kept = savedTab(for: tab) { saved.remove(kept, from: section) } else { save(tab, in: section) }
    }

    /// - Returns: whether the tab's page can be saved.
    func saveSelectedTab() -> Bool {
        guard canSave(selectedTab) else { return false }
        save(selectedTab, in: currentSection) // does nothing if it is already
        savedRequest += 1
        return true
    }

    /// A page has its title and icon.
    func pageDidSettle(_ tab: BrowserTab) {
        guard !isPrivate, let section = section(of: tab) else { return }
        saved.complete(tab.pageURL, title: tab.title, icon: tab.favicon, in: section)
    }

    /// Opens a page in the tab on display if that is a start page, or else in a new tab.
    func visit(_ url: URL) {
        if !selectedTab.isEmpty { newTab() }
        open(.visit(url))
    }

    func showHistory() {
        isEditingAddress = false
        isShowingHistory = true
    }

    func openInNewTab(_ tab: SavedTab) {
        newTab()
        open(.visit(tab.url))
    }

    private func savedTab(for tab: BrowserTab) -> SavedTab? { section(of: tab).flatMap { saved.find(tab.pageURL, in: $0) } }

    private func save(_ tab: BrowserTab, in section: TabSection) {
        saved.save(tab.pageURL, title: tab.title.isEmpty ? tab.pageURL?.displayHost ?? "" : tab.title, icon: tab.favicon, in: section)
    }

    // MARK: Last time

    /// The pages open in this window, or `nil` if there are none. Start pages and pages that couldn't
    /// be opened again, such as plain HTTP ones, are left out.
    func session(icon: (BrowserTab) -> Data?) -> Session.Window? {
        guard !isPrivate else { return nil }
        let kept = sections.map { section in
            let tabs = section.tabs.compactMap { tab in SavedTab.address(tab.loadError?.url ?? tab.url).map { (tab, $0) } }
            let position = { (tab: BrowserTab) in tabs.firstIndex { $0.0 === tab } }
            return Session.Section(
                tabs: tabs.map { tab, url in Session.Tab(url: url, title: tab.title, icon: icon(tab)) },
                selected: section.selectedTab.flatMap(position),
                pairs: section.pairs.compactMap { pair in
                    guard let leading = position(pair.leading), let trailing = position(pair.trailing) else { return nil }
                    return Session.Pair(leading: leading, trailing: trailing)
                })
        }
        guard kept.contains(where: { !$0.tabs.isEmpty }) else { return nil }
        return Session.Window(sections: kept, current: currentSection.number)
    }

    /// Opens the tabs of a window from last time, in place of the start page. They load once shown.
    func restore(_ window: Session.Window) {
        let blank = sections.flatMap(\.tabs)
        for (section, saved) in zip(sections, window.sections.map { $0.valid() }) where !saved.tabs.isEmpty {
            let tabs = saved.tabs.map { saved in
                let tab = makeTab()
                tab.restore(saved.url, title: saved.title, icon: saved.icon.flatMap(FaviconLoader.decode))
                return tab
            }
            section.restore(tabs, selected: saved.selected, pairs: saved.pairs)
        }
        let current = sections.indices.contains(window.current - 1) ? sections[window.current - 1] : sections[0]
        if current.tabs.isEmpty { current.insert(makeTab(), after: nil) }
        // Only the section on display needs a start page.
        for section in sections where section !== current && section.tabs.allSatisfy({ tab in blank.contains { $0 === tab } }) {
            section.replaceTabs(with: nil)
        }
        isEditingAddress = false
        currentSection = current
        recentSections = [current] + sections.filter { $0 !== current }
        shutDown(blank.filter { section(of: $0) == nil })
    }

    // MARK: Closing

    /// The window is closing. SwiftUI may keep this model around, so leave it empty, and let go of
    /// a private window's data.
    func windowWillClose() {
        // A private window's downloads end with it; their files, once whole, stay.
        if isPrivate { context.downloads.stopAll() }
        reset(to: isPrivate ? .makePrivate() : context)
    }

    // MARK: Downloads

    /// This window's downloads: its own if private, those of every normal window otherwise.
    var downloads: DownloadList { context.downloads }

    func downloadDidStart() { downloadsRequest += 1 }

    func showDownloads() {
        if downloads.items.isEmpty { NSSound.beep() } else { downloadsRequest += 1 }
    }

    /// Closes every tab, leaving an empty one.
    func reset(to context: BrowsingContext) {
        self.context = context
        let closing = sections.flatMap(\.tabs)
        isEditingAddress = false
        currentSection = sections[0]
        recentSections = sections
        for section in sections { section.replaceTabs(with: section === currentSection ? makeTab() : nil) }
        shutDown(closing)
    }

    private func shutDown(_ closing: [BrowserTab]) {
        for tab in closing {
            unlinkChildren(of: tab)
            tab.shutDown()
        }
    }

    /// Tabs it opened can no longer go back to it.
    private func unlinkChildren(of tab: BrowserTab) {
        for child in sections.flatMap(\.tabs) where child.opener === tab { child.opener = nil }
    }

    /// - Returns: how many places it moved.
    @discardableResult
    func step(_ tab: BrowserTab, by direction: Int) -> Int { currentSection.step(tab, by: direction) }

    // MARK: Split

    func canSplit(_ tab: BrowserTab, on side: SplitSide) -> Bool { currentSection.canSplit(tab, on: side) }

    /// Shows the tab on that side of the page, beside the tab on display.
    func split(_ tab: BrowserTab, on side: SplitSide) {
        guard canSplit(tab, on: side) else { return }
        isEditingAddress = false
        currentSection.split(tab, on: side)
    }

    func separate(_ tab: BrowserTab) { section(of: tab)?.separate(tab) }

    func isSplit(_ tab: BrowserTab) -> Bool { section(of: tab)?.pair(of: tab) != nil }

    private func makeTab() -> BrowserTab {
        let tab = BrowserTab(context: context)
        tab.browser = self
        return tab
    }

    /// Into the neighbour's section, where it is selected.
    private func insert(_ tab: BrowserTab, after neighbour: BrowserTab?) {
        tab.browser = self
        let section = neighbour.flatMap(section(of:)) ?? currentSection
        if section === currentSection { isEditingAddress = false }
        section.insert(tab, after: neighbour)
    }
}
