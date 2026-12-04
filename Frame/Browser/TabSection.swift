import Foundation
import Observation
import SwiftUI

/// Which half of the page a tab of a split takes.
nonisolated enum SplitSide: Sendable { case leading, trailing }

/// Two tabs shown side by side. They stay together in the list, the leading one first.
struct TabPair {
    let leading: BrowserTab
    let trailing: BrowserTab

    var tabs: [BrowserTab] { [leading, trailing] }

    func contains(_ tab: BrowserTab) -> Bool { leading === tab || trailing === tab }
    func side(of tab: BrowserTab) -> SplitSide? { leading === tab ? .leading : trailing === tab ? .trailing : nil }
    func partner(of tab: BrowserTab) -> BrowserTab? { leading === tab ? trailing : trailing === tab ? leading : nil }
}

/// One of a window's four groups of tabs. The rail shows the tabs of one section at a time.
@Observable
final class TabSection: Identifiable {
    static let names = ["Personal", "Work", "Reading", "Side project"]
    static let count = names.count

    /// 1-based, as in its shortcut.
    let number: Int
    private(set) var tabs: [BrowserTab] = []
    /// `nil` only while there are no tabs. In a split, the side that has the keyboard.
    private(set) var selectedTab: BrowserTab?
    private(set) var pairs: [TabPair] = []

    init(number: Int) { self.number = number }

    var id: Int { number }
    var name: String { Self.names[number - 1] }
    /// Whether there is more here than the start page.
    var hasPages: Bool { tabs.contains { !$0.isEmpty } }

    func contains(_ tab: BrowserTab) -> Bool { tabs.contains { $0 === tab } }

    func pair(of tab: BrowserTab) -> TabPair? { pairs.first { $0.contains(tab) } }

    /// The selected tab, beside its partner if it has one.
    var shownTabs: [BrowserTab] {
        guard let selectedTab else { return [] }
        return pair(of: selectedTab)?.tabs ?? [selectedTab]
    }

    /// Whether dropping the tab on that side of the page would change anything.
    func canSplit(_ tab: BrowserTab, on side: SplitSide) -> Bool {
        guard contains(tab), let shown = selectedTab else { return false }
        if let pair = pair(of: shown), let current = pair.side(of: tab) { return current != side } // swaps
        return tab !== shown
    }

    /// Shows the tab on that side of the page, beside the one on display: it joins it, takes the
    /// place of the tab on that side, or swaps sides with its partner. It gets the keyboard.
    func split(_ tab: BrowserTab, on side: SplitSide) {
        guard canSplit(tab, on: side), let shown = selectedTab else { return }
        let other: BrowserTab
        if let pair = pair(of: shown) {
            other = pair.contains(tab) ? pair.partner(of: tab)! : (side == .leading ? pair.trailing : pair.leading)
            pairs.removeAll { $0.contains(shown) }
        } else {
            other = shown
        }
        pairs.removeAll { $0.contains(tab) }
        pairs.append(side == .leading ? TabPair(leading: tab, trailing: other) : TabPair(leading: other, trailing: tab))
        // Next to each other, where the one already on display was.
        var reordered = tabs.filter { $0 !== tab }
        let index = reordered.firstIndex { $0 === other }!
        reordered.insert(tab, at: side == .leading ? index : index + 1)
        tabs = reordered
        normalize()
        selectedTab = tab
    }

    /// The two tabs go back to being shown one at a time.
    func separate(_ tab: BrowserTab) {
        pairs.removeAll { $0.contains(tab) }
    }

    func select(_ tab: BrowserTab) {
        if tab !== selectedTab, contains(tab) { selectedTab = tab }
    }

    /// Adds a tab and selects it.
    func insert(_ tab: BrowserTab, after neighbour: BrowserTab?) {
        // Not between the two of a pair.
        let after = neighbour.flatMap { pair(of: $0)?.trailing } ?? neighbour
        let index = tabs.firstIndex { $0 === after }.map { $0 + 1 } ?? tabs.endIndex
        tabs.insert(tab, at: index)
        selectedTab = tab
    }

    /// Selects its partner in a split, or else its opener or a neighbour in its place.
    func remove(_ tab: BrowserTab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        let partner = pair(of: tab)?.partner(of: tab)
        pairs.removeAll { $0.contains(tab) }
        tabs.remove(at: index)
        guard selectedTab === tab else { return }
        let opener = tab.opener.flatMap { opener in tabs.first { $0 === opener } }
        selectedTab = partner ?? opener ?? (tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)])
    }

    /// Its tabs from last time. Pairs that don't fit, such as a tab in two, are left apart.
    func restore(_ restored: [BrowserTab], selected: Int?, pairs restoredPairs: [Session.Pair]) {
        tabs = restored
        pairs = []
        for pair in restoredPairs {
            guard pair.leading != pair.trailing, restored.indices.contains(pair.leading), restored.indices.contains(pair.trailing)
            else { continue }
            let (leading, trailing) = (restored[pair.leading], restored[pair.trailing])
            guard self.pair(of: leading) == nil, self.pair(of: trailing) == nil else { continue }
            pairs.append(TabPair(leading: leading, trailing: trailing))
        }
        normalize()
        selectedTab = selected.flatMap { restored.indices.contains($0) ? restored[$0] : nil } ?? restored.last
    }

    func replaceTabs(with tab: BrowserTab?) {
        tabs = tab.map { [$0] } ?? []
        pairs = []
        selectedTab = tab
    }

    /// Moves a tab one place up or down the list, past a whole pair at once. The two of a pair
    /// don't move on their own.
    /// - Returns: how many places it moved, which is 0 at either end.
    @discardableResult
    func step(_ tab: BrowserTab, by direction: Int) -> Int {
        guard pair(of: tab) == nil, let index = tabs.firstIndex(where: { $0 === tab }) else { return 0 }
        let neighbour = index + direction
        guard tabs.indices.contains(neighbour) else { return 0 }
        let distance = pair(of: tabs[neighbour]) == nil ? 1 : 2
        var moved = tabs
        moved.remove(at: index)
        moved.insert(tab, at: index + direction * distance)
        tabs = moved
        return distance
    }

    /// Puts the two of each pair next to each other, the leading one first, where the leading one is.
    private func normalize() {
        for pair in pairs {
            var reordered = tabs.filter { $0 !== pair.trailing }
            let index = reordered.firstIndex { $0 === pair.leading }!
            reordered.insert(pair.trailing, at: index + 1)
            tabs = reordered
        }
    }
}
