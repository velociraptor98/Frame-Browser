import AppKit
import SwiftUI

@main
struct FrameApp: App {
    static let browserWindowID = "browser"
    static let privateWindowID = "private"
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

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

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Quitting ends downloads that haven't finished, so it asks first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let reply = askToQuit()
        // The tabs are kept before the windows close.
        if reply == .terminateNow { SessionStore.shared.quit() }
        return reply
    }

    private func askToQuit() -> NSApplication.TerminateReply {
        let count = DownloadList.activeCount
        guard count > 0 else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = count == 1 ? "A download is still in progress" : "\(count) downloads are still in progress"
        alert.informativeText = "If you quit now, Frame stops \(count == 1 ? "it" : "them"), and the unfinished files are lost."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Takes the half-written files with them.
        DownloadList.stopEverything()
    }
}
