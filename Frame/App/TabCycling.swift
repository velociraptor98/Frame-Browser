import AppKit

/// ⌃⇥ and ⌃⇧⇥ go to the next and previous tab of the section, wherever the keyboard is.
///
/// Not menu shortcuts: AppKit uses Control-Tab to move between fields, and a page or the address
/// field would take it first. A menu item also has room for only one shortcut, and the Tab menu's
/// are ⇧⌘] and ⇧⌘[.
enum TabCycling {
    private static var monitor: Any?

    static func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard let offset = offset(for: event), let browser = ActiveBrowser.shared.current else { return event }
            browser.selectTab(offset: offset)
            return nil
        }
    }

    /// 1 for the next tab, -1 for the previous one, `nil` for any other key.
    nonisolated static func offset(for event: NSEvent) -> Int? {
        guard event.type == .keyDown, event.keyCode == 48 else { return nil } // Tab, on any keyboard layout
        switch event.modifierFlags.intersection([.command, .shift, .option, .control]) {
        case .control: return 1
        case [.control, .shift]: return -1
        default: return nil
        }
    }
}
