import Foundation
import Observation
import SwiftUI

/// One of a window's four groups of tabs. The rail shows the tabs of one section at a time.
@Observable
final class TabSection: Identifiable {
    static let names = ["Personal", "Work", "Reading", "Side project"]
    static let count = names.count

    /// 1-based, as in its shortcut.
    let number: Int
    private(set) var tabs: [BrowserTab] = []
    /// `nil` only while there are no tabs.
    private(set) var selectedTab: BrowserTab?

    init(number: Int) { self.number = number }

    var id: Int { number }
    var name: String { Self.names[number - 1] }
    /// Whether there is more here than the start page.
    var hasPages: Bool { tabs.contains { !$0.isEmpty } }

    func contains(_ tab: BrowserTab) -> Bool { tabs.contains { $0 === tab } }

    func select(_ tab: BrowserTab) {
        if tab !== selectedTab, contains(tab) { selectedTab = tab }
    }

    /// Adds a tab and selects it.
    func insert(_ tab: BrowserTab, after neighbour: BrowserTab?) {
        let index = tabs.firstIndex { $0 === neighbour }.map { $0 + 1 } ?? tabs.endIndex
        tabs.insert(tab, at: index)
        selectedTab = tab
    }

    /// Selects the tab's opener or a neighbour in its place.
    func remove(_ tab: BrowserTab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        tabs.remove(at: index)
        guard selectedTab === tab else { return }
        let opener = tab.opener.flatMap { opener in tabs.first { $0 === opener } }
        selectedTab = opener ?? (tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)])
    }

    func replaceTabs(with tab: BrowserTab?) {
        tabs = tab.map { [$0] } ?? []
        selectedTab = tab
    }

    func move(from source: IndexSet, to destination: Int) {
        var moved = tabs
        moved.move(fromOffsets: source, toOffset: destination)
        tabs = moved
    }
}
