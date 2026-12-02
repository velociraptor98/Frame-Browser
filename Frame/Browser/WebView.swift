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
        if let pageView = tab.pageView { container.show(pageView) }
    }
}

/// Tracks the pointer with a tracking area rather than an overlay view, so the strip along the
/// top of the page stays clickable.
final class WebContainerView: NSView {
    var onPointerMove: ((CGFloat?) -> Void)?
    private weak var current: NSView?

    /// - Parameter pageView: a tab's ``BrowserTab/pageView``.
    func show(_ pageView: NSView) {
        guard pageView !== current || pageView.superview !== self else { return }
        if current != nil, !Motion.isReduced {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = Motion.pageFade
            layer?.add(fade, forKey: "switch")
        }
        current?.removeFromSuperview()
        pageView.autoresizingMask = []
        addSubview(pageView)
        current = pageView
        fitPage()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fitPage()
    }

    /// Never down to nothing, as a new container starts: resizing back from zero would undo how
    /// WebKit shared the page with an attached inspector.
    private func fitPage() {
        guard !bounds.isEmpty else { return }
        current?.frame = bounds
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

    /// In full screen, macOS's menu and title bar come down over the top edge and take the pointer.
    /// It is still at the top then.
    override func mouseExited(with event: NSEvent) {
        let isFullScreen = window?.styleMask.contains(.fullScreen) == true
        let isAbove = distanceFromTop(event) < WindowChrome.titlebarHeight
            && (bounds.minX...bounds.maxX).contains(convert(event.locationInWindow, from: nil).x)
        onPointerMove?(isFullScreen && isAbove ? 0 : nil)
    }

    private func report(_ event: NSEvent) { onPointerMove?(distanceFromTop(event)) }

    private func distanceFromTop(_ event: NSEvent) -> CGFloat {
        let point = convert(event.locationInWindow, from: nil)
        return isFlipped ? point.y : bounds.height - point.y
    }
}
