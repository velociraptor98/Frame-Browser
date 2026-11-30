import AppKit
import Observation
import SwiftUI

/// The browser of the key window, which is what menu commands act on.
///
/// Used instead of `@FocusedValue`, which left every menu item (and so every shortcut) disabled.
@Observable
final class ActiveBrowser {
    static let shared = ActiveBrowser()
    private(set) var current: BrowserModel?

    func becameKey(_ browser: BrowserModel) { current = browser }

    func resignedKey(_ browser: BrowserModel) {
        if current === browser { current = nil }
    }
}

/// Placed in a browser window's background to report when that window becomes key, stops
/// being key, or closes.
struct KeyWindowReporter: NSViewRepresentable {
    let browser: BrowserModel

    func makeNSView(context: Context) -> ReporterView { ReporterView(browser: browser) }
    func updateNSView(_ view: ReporterView, context: Context) {}

    final class ReporterView: NSView {
        private let browser: BrowserModel

        init(browser: BrowserModel) {
            self.browser = browser
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            NotificationCenter.default.removeObserver(self)
            if newWindow == nil { ActiveBrowser.shared.resignedKey(browser) }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(didBecomeKey), name: NSWindow.didBecomeKeyNotification, object: window)
            center.addObserver(self, selector: #selector(didResignKey), name: NSWindow.didResignKeyNotification, object: window)
            center.addObserver(self, selector: #selector(willClose), name: NSWindow.willCloseNotification, object: window)
            update()
        }

        @objc private func didBecomeKey() { update() }
        @objc private func didResignKey() { update() }
        @objc private func willClose() {
            ActiveBrowser.shared.resignedKey(browser)
            browser.windowWillClose()
        }

        /// Deferred because these calls can arrive during a SwiftUI update, where changing observed
        /// state doesn't refresh the menus. Reads the window's state when it runs, so order is moot.
        private func update() {
            Task { [weak self] in
                guard let self else { return }
                if window?.isKeyWindow == true {
                    ActiveBrowser.shared.becameKey(browser)
                } else {
                    ActiveBrowser.shared.resignedKey(browser)
                }
            }
        }
    }
}
