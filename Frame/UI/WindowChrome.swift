import AppKit
import SwiftUI

/// Gives the window an empty system toolbar, and moves the window buttons into Frame's own.
///
/// The system toolbar draws nothing and lets clicks through to the page, but makes macOS shape the
/// window as it does for any app with a toolbar, and makes the title bar tall enough to hold its
/// buttons where Frame's toolbar has them. They stay the system's own.
struct WindowChrome: NSViewRepresentable {
    /// How much room the three buttons take.
    static let buttonsWidth: CGFloat = 60
    /// Height of the system's title bar with a toolbar, at most: it depends on the macOS version.
    static let titlebarHeight: CGFloat = 66

    var showsButtons: Bool
    /// Left edge of the first button and centre of all three, from the window's top left corner.
    var buttonsPosition: CGPoint
    /// macOS moves the window by anything at title-bar height, even tabs and the page. Off while
    /// the pointer is on one of those, and only then: macOS also leaves such a window where it is when a
    /// display goes away.
    var isMovable: Bool
    @Binding var isFullScreen: Bool

    func makeNSView(context: Context) -> ChromeView { ChromeView() }

    func updateNSView(_ view: ChromeView, context: Context) {
        view.fullScreenChanged = { isFullScreen = $0 }
        view.update(showsButtons: showsButtons, position: buttonsPosition)
        view.window?.isMovable = isMovable
    }

    final class ChromeView: NSView {
        var fullScreenChanged: (Bool) -> Void = { _ in }
        private var showsButtons = true
        /// While not shown, the buttons wait outside the window, so the page gets the clicks. Hiding
        /// them, or making them transparent, would turn off Close and Minimize in the menus as well.
        private var areParked = false
        private var arrival: Task<Void, Never>?
        private var position = CGPoint.zero
        /// In full screen macOS shows the buttons itself, along with the menu bar.
        private var isFullScreen = false
        /// Where macOS wants each button, and where Frame last put it.
        private var homes: [ObjectIdentifier: CGPoint] = [:]
        private var placed: [ObjectIdentifier: CGPoint] = [:]
        private var observed: Set<ObjectIdentifier> = []

        private var buttons: [NSButton] {
            [.closeButton, .miniaturizeButton, .zoomButton].compactMap { window?.standardWindowButton($0) }
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            NotificationCenter.default.removeObserver(self)
            observed = []
            homes = [:]
            placed = [:]
            arrival?.cancel()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            isFullScreen = window.styleMask.contains(.fullScreen)
            if !isFullScreen { addToolbar() }
            window.toolbarStyle = .unified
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
            areParked = !showsButtons
            placeButtons()
        }

        private func addToolbar() {
            guard window?.toolbar == nil else { return }
            let toolbar = NSToolbar(identifier: "Frame.empty")
            toolbar.allowsUserCustomization = false
            window?.toolbar = toolbar
        }

        func update(showsButtons: Bool, position: CGPoint) {
            if position != self.position {
                self.position = position
                placeButtons()
            }
            guard showsButtons != self.showsButtons else { return }
            self.showsButtons = showsButtons
            arrival?.cancel()
            guard showsButtons, Motion.buttonsDelay > 0 else {
                areParked = !showsButtons
                placeButtons()
                return
            }
            // The buttons don't slide, so they wait for the toolbar that does.
            arrival = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Motion.buttonsDelay))
                guard let self, !Task.isCancelled else { return }
                areParked = false
                placeButtons()
            }
        }

        /// Cheap when there is nothing to do: this runs after every event.
        @objc private func placeButtons() {
            guard !isFullScreen else { return }
            let buttons = buttons
            for button in buttons where observed.insert(ObjectIdentifier(button)).inserted {
                button.postsFrameChangedNotifications = true
                NotificationCenter.default.addObserver(
                    self, selector: #selector(buttonMoved), name: NSView.frameDidChangeNotification, object: button)
            }
            for button in buttons {
                // Anywhere but where Frame put it is where macOS wants it.
                let id = ObjectIdentifier(button)
                if button.frame.origin != placed[id] { homes[id] = button.frame.origin }
            }
            guard let first = buttons.first.flatMap({ homes[ObjectIdentifier($0)] }) else { return }
            for button in buttons {
                let id = ObjectIdentifier(button)
                guard let home = homes[id], let titlebar = button.superview else { continue }
                // Keeps the system's spacing between the buttons.
                let target = areParked
                    ? CGPoint(x: home.x - 200, y: home.y)
                    : CGPoint(x: position.x + home.x - first.x,
                              y: titlebar.bounds.height - position.y - button.frame.height / 2)
                placed[id] = target // first, as moving it calls this again
                guard button.frame.origin != target else { continue }
                // At once, even while SwiftUI animates the toolbar.
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0
                    context.allowsImplicitAnimation = false
                    button.setFrameOrigin(target)
                }
            }
        }

        /// Again afterwards, because macOS may still be in the middle of laying them out.
        @objc private func buttonMoved() {
            placeButtons()
            Task { [weak self] in self?.placeButtons() }
        }

        @objc private func willEnterFullScreen() {
            isFullScreen = true
            for button in buttons {
                if let home = homes[ObjectIdentifier(button)] { button.setFrameOrigin(home) }
            }
            homes = [:]
            placed = [:]
            // macOS would show it in a window of its own, over the top of this one and in the way of the pointer.
            window?.toolbar = nil
            fullScreenChanged(true)
        }

        @objc private func didExitFullScreen() {
            isFullScreen = false
            addToolbar() // any sooner, and macOS hides it
            areParked = !showsButtons
            placeButtons()
            fullScreenChanged(false)
        }
    }
}
