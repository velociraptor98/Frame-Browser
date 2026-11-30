import AppKit
import SwiftUI

/// Gives the window an empty system toolbar, and shows the window buttons along with Frame's own.
///
/// The system toolbar draws nothing and lets clicks through to the page, but makes macOS shape the
/// window, and place its buttons, as it does for any app with a compact toolbar. Frame's toolbar
/// lines up with them.
struct WindowChrome: NSViewRepresentable {
    /// Height of the system's compact toolbar.
    static let toolbarHeight: CGFloat = 40
    /// Where macOS puts the first button, and how much room the three take.
    static let buttonsMargin: CGFloat = 12
    static let buttonsWidth: CGFloat = 60

    var showsButtons: Bool
    /// macOS moves the window by anything at title-bar height, even the page. Off while the
    /// pointer is on that, and only then: macOS also leaves such a window where it is when a
    /// display goes away.
    var isMovable: Bool
    @Binding var isFullScreen: Bool

    func makeNSView(context: Context) -> ChromeView { ChromeView() }

    func updateNSView(_ view: ChromeView, context: Context) {
        view.fullScreenChanged = { isFullScreen = $0 }
        view.update(showsButtons: showsButtons)
        view.window?.isMovable = isMovable
    }

    final class ChromeView: NSView {
        var fullScreenChanged: (Bool) -> Void = { _ in }
        private var showsButtons = true
        /// Faded-out buttons wait outside the window, so the page gets the clicks. Hiding them, or
        /// making them fully transparent, would turn off Close and Minimize in the menus as well.
        private var areParked = false
        private let fadedOut: CGFloat = 0.01
        /// In full screen macOS shows the buttons itself, along with the menu bar.
        private var isFullScreen = false
        /// Where macOS wants each button, and where Frame last put it.
        private var homes: [ObjectIdentifier: CGFloat] = [:]
        private var placed: [ObjectIdentifier: CGFloat] = [:]

        private var buttons: [NSButton] {
            [.closeButton, .miniaturizeButton, .zoomButton].compactMap { window?.standardWindowButton($0) }
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            NotificationCenter.default.removeObserver(self)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            let toolbar = NSToolbar(identifier: "Frame.empty")
            toolbar.allowsUserCustomization = false
            window.toolbar = toolbar
            window.toolbarStyle = .unifiedCompact
            window.titleVisibility = .hidden
            // Also stops WebKit from pushing the page below the toolbar.
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none

            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(willEnterFullScreen), name: NSWindow.willEnterFullScreenNotification, object: window)
            center.addObserver(self, selector: #selector(didExitFullScreen), name: NSWindow.didExitFullScreenNotification, object: window)
            // macOS puts the buttons back, or replaces them, when it lays out the title bar.
            center.addObserver(self, selector: #selector(placeButtons), name: NSWindow.didResizeNotification, object: window)
            center.addObserver(self, selector: #selector(placeButtons), name: NSWindow.didUpdateNotification, object: window)
            isFullScreen = window.styleMask.contains(.fullScreen)
            areParked = !showsButtons
            placeButtons()
        }

        func update(showsButtons: Bool) {
            guard showsButtons != self.showsButtons else { return }
            self.showsButtons = showsButtons
            if showsButtons {
                areParked = false
                placeButtons()
            }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                for button in buttons { button.animator().alphaValue = showsButtons || isFullScreen ? 1 : fadedOut }
            } completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.showsButtons else { return }
                    self.areParked = true
                    self.placeButtons()
                }
            }
        }

        /// Cheap when there is nothing to do: this runs after every event.
        @objc private func placeButtons() {
            guard !isFullScreen else { return }
            for button in buttons {
                let id = ObjectIdentifier(button)
                // Anywhere but where Frame put it is where macOS wants it.
                if button.frame.minX != placed[id] { homes[id] = button.frame.minX }
                guard let home = homes[id] else { continue }
                let target = areParked ? home - 200 : home
                placed[id] = target
                if button.frame.minX != target { button.setFrameOrigin(NSPoint(x: target, y: button.frame.minY)) }
                if areParked, button.alphaValue != fadedOut { button.alphaValue = fadedOut }
            }
        }

        @objc private func willEnterFullScreen() {
            isFullScreen = true
            for button in buttons {
                if let home = homes[ObjectIdentifier(button)] { button.setFrameOrigin(NSPoint(x: home, y: button.frame.minY)) }
                button.alphaValue = 1
            }
            homes = [:]
            placed = [:]
            fullScreenChanged(true)
        }

        @objc private func didExitFullScreen() {
            isFullScreen = false
            areParked = !showsButtons
            for button in buttons { button.alphaValue = showsButtons ? 1 : fadedOut }
            placeButtons()
            fullScreenChanged(false)
        }
    }
}
