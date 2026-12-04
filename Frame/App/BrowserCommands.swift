import AppKit
import SwiftUI

/// Items are never disabled: SwiftUI may not refresh a menu until it is opened, and a stale
/// disabled item swallows its shortcut. Commands that don't apply simply do nothing.
struct BrowserCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    private var browser: BrowserModel? { ActiveBrowser.shared.current }
    private var tab: BrowserTab? { browser?.selectedTab }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Window") { openWindow(id: FrameApp.browserWindowID) }
                .keyboardShortcut("n")
            Button("New Private Window") { openWindow(id: FrameApp.privateWindowID) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("New Tab") { withBrowser { $0.newTab() } }
                .keyboardShortcut("t")
            Button("Open Location…") { withBrowser { $0.editAddress() } }
                .keyboardShortcut("l")
        }

        CommandGroup(replacing: .saveItem) {
            // In a browser window ⌘W closes a tab; anywhere else (Settings) it closes the window.
            Button("Close Tab") {
                if let browser { browser.close(browser.selectedTab) } else { NSApp.keyWindow?.performClose(nil) }
            }
            .keyboardShortcut("w")
            Button("Close Window") { NSApp.keyWindow?.performClose(nil) }
                .keyboardShortcut("w", modifiers: [.command, .shift])
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            // The page sees these keys first, as in Safari, so web apps can have their own Find.
            Menu("Find") {
                Button("Find…") { tab?.showFind() }
                    .keyboardShortcut("f")
                Button("Find Next") { tab?.findNext() }
                    .keyboardShortcut("g")
                Button("Find Previous") { tab?.findPrevious() }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                Button("Use Selection for Find") { tab?.useSelectionForFind() }
                    .keyboardShortcut("e")
            }
        }

        CommandGroup(before: .toolbar) {
            Button("Reload Page") { tab?.reload() }
                .keyboardShortcut("r")
            Button("Stop Loading") { tab?.stop() }
                .keyboardShortcut(".")
            Divider()
            Button("Show Downloads") { browser?.showDownloads() }
                .keyboardShortcut("l", modifiers: [.command, .option])
            Divider()
        }

        CommandMenu("History") {
            Button("Back") { tab?.goBack() }
                .keyboardShortcut("[")
            Button("Forward") { tab?.goForward() }
                .keyboardShortcut("]")
            Divider()
            Button("Show History") { withBrowser { $0.showHistory() } }
                .keyboardShortcut("y")
            Button("Clear Browsing Data…") { openSettings() }
        }

        CommandMenu("Tab") {
            Button("Next Tab") { browser?.selectTab(offset: 1) }
                .keyboardShortcut("}") // ⌘⇧]: Shift turns the key into a brace
            Button("Previous Tab") { browser?.selectTab(offset: -1) }
                .keyboardShortcut("{")
            Button("Exit Split View") { if let browser { browser.separate(browser.selectedTab) } }
            Divider()
            Button("Save Tab to Section") {
                if let browser, !browser.saveSelectedTab() { NSSound.beep() }
            }
            .keyboardShortcut("d")
            Menu("Move Tab to Section") {
                ForEach(1...TabSection.count, id: \.self) { number in
                    Button(TabSection.names[number - 1]) {
                        if let browser { browser.move(browser.selectedTab, to: browser.sections[number - 1]) }
                    }
                }
            }
        }

        CommandMenu("Section") {
            ForEach(1...TabSection.count, id: \.self) { number in
                Button(TabSection.names[number - 1]) { browser?.selectSection(number: number) }
                    .keyboardShortcut(KeyEquivalent(Character(String(number))))
            }
            Divider()
            Button("Show Tabs in Section") { browser?.toggleTabList() }
                .keyboardShortcut("|") // ⇧⌘\, which Shift turns into a bar
        }
    }

    /// Without a browser window, opens one; it starts with the address field ready.
    private func withBrowser(_ action: (BrowserModel) -> Void) {
        if let browser { action(browser) } else { openWindow(id: FrameApp.browserWindowID) }
    }
}
