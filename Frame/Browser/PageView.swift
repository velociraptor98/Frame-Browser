import AppKit
import WebKit

/// What goes on screen for a tab: its web view, and Web Inspector when it is attached beside it.
/// WebKit puts the inspector in the web view's superview, so the two move between windows and
/// splits together only if that superview belongs to the tab.
final class PageView: NSView {
    init(webView: WKWebView) {
        super.init(frame: .zero)
        addSubview(webView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }
}
