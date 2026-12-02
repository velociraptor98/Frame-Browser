import AppKit
import WebKit

/// What goes on screen for a tab: its web view, Web Inspector when attached beside it, and the
/// find bar, which floats over the top of the page so the page never moves.
///
/// WebKit gives the inspector room by resizing the web view, so the bar follows the web view's
/// frame rather than this view's.
final class PageView: NSView, NSTextFinderBarContainer {
    static let findBarWidth: CGFloat = 440
    static let findBarRadius: CGFloat = 12

    private weak var webView: WKWebView?
    private let card = FindBarCard()

    init(webView: WKWebView) {
        self.webView = webView
        super.init(frame: .zero)
        addSubview(webView)
        webView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(webViewFrameDidChange), name: NSView.frameDidChangeNotification, object: webView)

        card.material = .popover
        card.blendingMode = .withinWindow
        card.state = .active
        card.wantsLayer = true
        card.layer?.cornerRadius = Self.findBarRadius
        card.layer?.cornerCurve = .circular
        card.layer?.masksToBounds = true
        card.layer?.borderWidth = 1
        card.isHidden = true
        addSubview(card)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: NSTextFinderBarContainer

    /// Kept out of the view hierarchy until it is to be shown: AppKit counts a find bar that has a
    /// superview as already on screen, and would never ask for it to be.
    var findBarView: NSView? {
        didSet {
            guard findBarView !== oldValue else { return }
            oldValue?.removeFromSuperview()
            layoutFindBar()
        }
    }

    var isFindBarVisible = false {
        didSet { layoutFindBar() }
    }

    func findBarViewDidChangeHeight() { layoutFindBar() }

    /// Dimmed around the matches.
    func contentView() -> NSView? { webView }

    // MARK: Layout

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        layoutFindBar()
    }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        // The inspector, attached after the card, mustn't cover it.
        if subview !== card, card.superview === self { addSubview(card, positioned: .above, relativeTo: nil) }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBorder()
    }

    @objc private func webViewFrameDidChange() { layoutFindBar() }

    /// In the page's top right corner, under where the toolbar comes down, and clear of a permanent
    /// scroll bar. Higher up it would be in the title bar, where macOS takes a click for a drag of
    /// the window before the find bar's buttons see it.
    private func layoutFindBar() {
        guard isFindBarVisible, let findBarView else {
            findBarView?.removeFromSuperview()
            card.isHidden = true
            return
        }
        if findBarView.superview !== card { card.addSubview(findBarView) }
        guard let page = webView?.frame, !page.isEmpty else { return }
        let height = findBarView.frame.height
        let width = min(Self.findBarWidth, page.width - 2 * Metrics.toolbarInset)
        let x = page.maxX - Metrics.toolbarSideInset - width
        let top = max(Metrics.toolbarInset + Metrics.toolbarHeight, WindowChrome.titlebarHeight - Metrics.gap) + Metrics.toolbarInset
        let y = isFlipped ? page.minY + top : page.maxY - top - height
        card.frame = NSRect(x: max(page.minX + Metrics.toolbarInset, x), y: y, width: width, height: height)
        findBarView.frame = card.bounds
        findBarView.autoresizingMask = [.width] // its height is AppKit's
        updateBorder()
        card.isHidden = false
    }

    private func updateBorder() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            card.layer?.borderColor = NSColor(white: effectiveAppearance.isDark ? 1 : 0, alpha: 0.12).cgColor
        }
    }
}

/// Behind the find bar. A click on it is for the find bar, never a drag of the window.
private final class FindBarCard: NSVisualEffectView {
    override var mouseDownCanMoveWindow: Bool { false }
}
