import AppKit
import SwiftUI

@main
struct FrameApp: App {
    static let browserWindowID = "browser"
    static let privateWindowID = "private"

    init() {
        // Frame has its own tabs; this removes AppKit's tab bar and its menu items.
        NSWindow.allowsAutomaticWindowTabbing = false
        let profile = BrowsingProfile.shared // first: it may have files to erase before WebKit starts
        ContentBlocker.shared.startUpdating()
        profile.startDeletingLeftovers()
        TabCycling.start()
    }

    var body: some Scene {
        WindowGroup(id: Self.browserWindowID) {
            BrowserView()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1200, height: 800)
        .restorationBehavior(.disabled) // macOS would keep page titles and a picture of the window
        .commands { BrowserCommands() }

        WindowGroup(id: Self.privateWindowID) {
            BrowserView(isPrivate: true)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1200, height: 800)
        .restorationBehavior(.disabled)
        .commandsRemoved() // a second kind of window would bring back macOS's own Close, and with it ⌘W

        Settings { SettingsView() }
    }
}
