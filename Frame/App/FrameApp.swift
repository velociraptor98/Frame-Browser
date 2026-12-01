import AppKit
import SwiftUI

@main
struct FrameApp: App {
    static let browserWindowID = "browser"

    init() {
        // Frame has its own tabs; this removes AppKit's tab bar and its menu items.
        NSWindow.allowsAutomaticWindowTabbing = false
        ContentBlocker.shared.startUpdating()
    }

    var body: some Scene {
        WindowGroup(id: Self.browserWindowID) {
            BrowserView()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1200, height: 800)
        .restorationBehavior(.disabled) // macOS would keep page titles and a picture of the window
        .commands { BrowserCommands() }

        Settings { SettingsView() }
    }
}
