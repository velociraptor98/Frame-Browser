import AppKit
import Observation
import SwiftUI

/// Decides which tab's card is showing. The card waits briefly before opening, switches at once
/// between icons, and lingers long enough to move the pointer onto it.
@Observable
final class TabHover {
    private(set) var tabID: BrowserTab.ID?
    /// The row under the pointer, close button included.
    private(set) var rowID: BrowserTab.ID?
    var frames: [BrowserTab.ID: CGRect] = [:]
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var rowExit: Task<Void, Never>?

    func enteredRow(_ id: BrowserTab.ID) {
        rowExit?.cancel()
        if rowID != id { rowID = id }
        entered(id)
    }

    /// Deferred, because the pointer may have moved between the row and its close button.
    func leftRow(_ id: BrowserTab.ID) {
        guard rowID == id else { return }
        rowExit?.cancel()
        rowExit = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(30))
            guard let self, !Task.isCancelled else { return }
            rowID = nil
        }
        left()
    }

    private func entered(_ id: BrowserTab.ID) {
        if tabID != nil {
            pending?.cancel()
            tabID = id
        } else {
            schedule(after: .milliseconds(250)) { $0.tabID = id }
        }
    }

    func enteredCard() { pending?.cancel() }

    func left() { schedule(after: .milliseconds(220)) { $0.tabID = nil } }

    func dismiss() {
        pending?.cancel()
        tabID = nil
    }

    /// Called when tabs change rather than when rows disappear: the list also drops and re-creates
    /// the rows of open tabs, and wouldn't report their positions again.
    func keepOnly(_ open: [BrowserTab.ID]) {
        let open = Set(open)
        frames = frames.filter { open.contains($0.key) }
        if let rowID, !open.contains(rowID) { self.rowID = nil }
        if let tabID, !open.contains(tabID) { dismiss() }
    }

    private func schedule(after delay: Duration, _ change: @escaping (TabHover) -> Void) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled else { return }
            change(self)
        }
    }
}

/// Glass card beside a tab icon with that tab's details and controls.
struct TabHoverCard: View {
    @Environment(BrowserModel.self) private var browser
    let tab: BrowserTab
    let hover: TabHover
    /// Transparent strip between the icon and the card, so the pointer can cross without closing it.
    let gap: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                FaviconView(tab: tab, size: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(tab.displayTitle).font(.headline).lineLimit(2)
                    if !tab.displayAddress.isEmpty {
                        HStack(spacing: 4) {
                            SecurityIcon(security: tab.security)
                            Text(tab.displayAddress).truncationMode(.head).foregroundStyle(Color.frameSecondary)
                        }
                        .font(.callout)
                        .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            Divider()
            HStack(spacing: 2) {
                ToolButton("Copy Link", "link", enabled: tab.url != nil, action: tab.copyLink)
                ToolButton("Duplicate Tab", "plus.square.on.square", enabled: tab.url != nil) {
                    hover.dismiss()
                    browser.duplicate(tab)
                }
                ToolButton("Close Other Tabs", "rectangle.stack.badge.minus", enabled: browser.tabs.count > 1) {
                    hover.dismiss()
                    browser.closeOthers(than: tab)
                }
            }
        }
        .padding(14)
        .frame(width: 300)
        .foregroundStyle(Color.frameText)
        .floating(.framePanel, radius: 16, border: 0.1)
        .compositingGroup()
        .shadow(color: .black.opacity(0.35), radius: 22, y: 14)
        .padding(.leading, gap)
        .contentShape(.rect)
        .onHover { inside in
            if inside { hover.enteredCard() } else { hover.left() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tab controls")
    }
}

/// Context menu of a tab icon.
struct TabActions: View {
    @Environment(BrowserModel.self) private var browser
    let tab: BrowserTab

    var body: some View {
        Button("Reload", systemImage: "arrow.clockwise", action: tab.reload).disabled(tab.isEmpty)
        Button("Copy Link", systemImage: "link", action: tab.copyLink).disabled(tab.url == nil)
        Button("Duplicate Tab", systemImage: "plus.square.on.square") { browser.duplicate(tab) }.disabled(tab.url == nil)
        Divider()
        Button("Close Tab", systemImage: "xmark") { browser.close(tab) }
        Button("Close Other Tabs", systemImage: "rectangle.stack.badge.minus") { browser.closeOthers(than: tab) }
            .disabled(browser.tabs.count < 2)
    }
}

extension BrowserTab {
    func copyLink() {
        guard let url else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }
}
