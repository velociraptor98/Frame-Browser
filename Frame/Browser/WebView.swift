import SwiftUI
import WebKit

/// Shows a tab's `WKWebView` and reports how far the pointer is from the top edge.
struct WebView: NSViewRepresentable {
    let tab: BrowserTab
    /// Distance from the top in points; `nil` when the pointer leaves.
    var onPointerMove: (CGFloat?) -> Void

    func makeNSView(context: Context) -> WebContainerView { WebContainerView() }

    func updateNSView(_ container: WebContainerView, context: Context) {
        container.onPointerMove = onPointerMove
        if let webView = tab.webView { container.show(webView) }
    }
}

/// Tracks the pointer with a tracking area rather than an overlay view, so the strip along the
/// top of the page stays clickable.
final class WebContainerView: NSView {
    var onPointerMove: ((CGFloat?) -> Void)?
    private weak var current: WKWebView?

    func show(_ webView: WKWebView) {
        guard webView !== current || webView.superview !== self else { return }
        if current != nil, !Motion.isReduced {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = Motion.pageFade
            layer?.add(fade, forKey: "switch")
        }
        current?.removeFromSuperview()
        webView.frame = bounds
        webView.autoresizingMask = [.width, .height]
        addSubview(webView)
        current = webView
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // Added once: `.inVisibleRect` keeps it in step with the view, and re-creating it on layout
        // would send a burst of exit and enter events.
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func mouseMoved(with event: NSEvent) { report(event) }
    override func mouseEntered(with event: NSEvent) { report(event) }
    override func mouseExited(with event: NSEvent) { onPointerMove?(nil) }

    private func report(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        onPointerMove?(isFlipped ? point.y : bounds.height - point.y)
    }
}
