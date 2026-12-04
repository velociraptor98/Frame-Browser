import SwiftUI

/// One browser window: the tab rail and the page, side by side in a frame. The toolbar floats over
/// the top of the page when the pointer reaches the top edge or the address is being edited.
struct BrowserView: View {
    @State private var window: WindowModel
    @State private var hover = TabHover()
    @State private var dragging = TabDragging()
    @State private var isPointerAtTop = false
    @State private var isPointerOnTopBorder = false
    @State private var isPointerOverToolbar = false
    /// On the page, but at title-bar height.
    @State private var isPointerOnPageTop = false
    @State private var isFullScreen = false
    @Environment(\.openWindow) private var openWindow

    init(isPrivate: Bool = false) {
        _window = State(initialValue: WindowModel(isPrivate: isPrivate))
    }

    private var browser: BrowserModel { window.browser }

    private var tab: BrowserTab { browser.selectedTab }
    private var showsToolbar: Bool {
        isPointerAtTop || isPointerOnTopBorder || isPointerOverToolbar || browser.isEditingAddress
    }
    private var isPointerOnContentInTitlebar: Bool {
        if isPointerOnPageTop, !isPointerOverToolbar { return true }
        guard let row = hover.row.flatMap({ hover.frames[$0] }) else { return false }
        return row.minY < WindowChrome.titlebarHeight
    }
    /// The first window button's left edge, and the middle of the toolbar.
    private var buttonsPosition: CGPoint {
        CGPoint(
            x: Metrics.pageX + Metrics.toolbarSideInset + PageToolbar.padding,
            y: Metrics.gap + Metrics.toolbarInset + Metrics.toolbarHeight / 2)
    }

    var body: some View {
        HStack(spacing: Metrics.gap) {
            TabRail(hover: hover, dragging: dragging)
                // From macOS's title bar in full screen, without crossing the page.
                .onHover { if $0 { isPointerAtTop = false } }
            page.overlay(alignment: .top) { toolbar }
        }
        .padding(Metrics.gap)
        .background { WindowFrame(isPrivate: browser.isPrivate) }
        .overlay(alignment: .top) { topBorder }
        .ignoresSafeArea()
        .overlay { hoverCard.ignoresSafeArea() }
        .overlay { carriedTab.ignoresSafeArea() }
        .frame(minWidth: 640, minHeight: 400)
        .background(WindowChrome(
            showsButtons: showsToolbar, buttonsPosition: buttonsPosition,
            isMovable: !isPointerOnContentInTitlebar, isFullScreen: $isFullScreen))
        .background(KeyWindowReporter(browser: browser))
        // Shown in the Window menu and Mission Control.
        .navigationTitle(browser.isPrivate ? "Private Browsing" : tab.displayTitle)
        .environment(browser)
        .onChange(of: browser.isEditingAddress) { _, isEditing in
            if isEditing { hover.dismiss() } else { focusPage() }
        }
        .onChange(of: browser.tabs.map(\.id)) { _, open in hover.keepOnly(open) }
        .sheet(isPresented: Bindable(browser).isShowingHistory) { HistoryView().environment(browser) }
        .onAppear {
            // At launch, the first window opens the rest of last time's.
            guard !browser.isPrivate else { return }
            for _ in 0..<SessionStore.shared.windowsToOpen() { openWindow(id: FrameApp.browserWindowID) }
        }
        .onChange(of: isFullScreen) { isPointerAtTop = false }
        .onChange(of: browser.tabListRequest) {
            let section = browser.currentSection
            if hover.highlight != nil { hover.dismiss() } else { hover.show(section, highlight: SectionCard.firstHighlight(in: section)) }
        }
        .onChange(of: browser.tabStepRequest) { hover.dismiss() }
        .onChange(of: browser.savedRequest) { hover.show(tab, for: Motion.savedTime) }
        .onChange(of: browser.downloadsRequest) { hover.show(.downloads, for: Motion.downloadsTime) }
        .onChange(of: tab.isEmpty) { _, isEmpty in
            // The start page's tab has begun to load something.
            if !isEmpty, !browser.isEditingAddress { focusPage() }
        }
        .onChange(of: tab.id) {
            // The keyboard's card stays only while it is the section on display that changes.
            if hover.highlight != nil, hover.shown != .section(browser.currentSection.number) { hover.dismiss() }
            if !browser.isEditingAddress { focusPage() }
        }
    }

    private var toolbar: some View {
        // Always there, because its address field has the keyboard while the start page shows.
        PageToolbar(isShown: showsToolbar, hasWindowButtons: !isFullScreen)
            .onHover { isPointerOverToolbar = $0 }
            .padding(.vertical, Metrics.toolbarInset)
            .padding(.horizontal, Metrics.toolbarSideInset)
            .offset(y: showsToolbar ? 0 : -Motion.toolbarSlide)
            .opacity(showsToolbar ? 1 : 0)
            .allowsHitTesting(showsToolbar)
            .accessibilityHidden(!showsToolbar && !tab.isEmpty)
            .animation(showsToolbar ? Motion.toolbarIn : Motion.toolbarOut, value: showsToolbar)
    }

    /// The whole top edge of the window: reaching it counts as reaching the top.
    private var topBorder: some View {
        Color.clear
            .frame(height: Metrics.gap)
            .contentShape(.rect)
            .onHover { isPointerOnTopBorder = $0 }
            .gesture(WindowDragGesture())
            .allowsWindowActivationEvents(true)
    }

    /// The tab on display, or the two of a split side by side.
    private var page: some View {
        let shown = browser.shownTabs
        return HStack(spacing: Metrics.gap) {
            // By tab, so that a page keeps its place in the window as a split begins or ends. By
            // side, a side on its way out would take back the web view the other had just shown.
            ForEach(shown) { paneTab in
                pane(paneTab, isFocused: shown.count > 1 && paneTab === tab)
                    .transition(.opacity)
            }
        }
        .animation(Motion.ease(Motion.pageFade), value: shown.map(\.id))
        .overlay { dropTarget }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { dragging.page = $0 }
    }

    private func pane(_ paneTab: BrowserTab, isFocused: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.pageRadius, style: .circular)
        let isEditing = browser.isEditingAddress && paneTab === tab
        return ZStack {
            WebView(tab: paneTab, onPointerMove: pointerMoved)
            Group {
                if paneTab.isEmpty {
                    StartView(section: browser.currentSection, tab: paneTab).id(browser.currentSection.number).transition(.opacity)
                }
                if let error = paneTab.loadError { ErrorView(error: error, tab: paneTab).transition(.opacity) }
            }
            .animation(Motion.ease(Motion.pageFade), value: paneTab.id)
            if paneTab.finding.isShown, paneTab.canFind {
                FindBar(find: paneTab.finding) { closeFind(in: paneTab) }
                    .padding(.top, FindBar.top)
                    .padding(.leading, Metrics.toolbarInset)
                    .padding(.trailing, Metrics.toolbarSideInset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .transition(.opacity.combined(with: .offset(y: -6)))
            }
            // Draws attention to the toolbar; clicks go through, which ends editing.
            Color.frameDim.opacity(isEditing ? 1 : 0).allowsHitTesting(false)
        }
        .animation(Motion.ring, value: isEditing)
        .animation(Motion.ease(0.15), value: paneTab.finding.isShown)
        .background(Color.framePage)
        .clipShape(shape)
        .overlay {
            // The side the toolbar acts on.
            // In the accent colour, which shows on white pages and dark ones.
            shape.strokeBorder(isFocused ? Color.accentColor.opacity(0.7) : Color.overlay(0.07), lineWidth: isFocused ? 2 : 1)
                .allowsHitTesting(false)
        }
        .animation(Motion.hover, value: isFocused)
    }

    /// The half of the page where a dragged tab would go.
    private var dropTarget: some View {
        GeometryReader { geometry in
            if let side = dragging.carried?.side {
                let width = (geometry.size.width - Metrics.gap) / 2
                RoundedRectangle(cornerRadius: Metrics.pageRadius, style: .circular)
                    .fill(Color.accentColor.opacity(0.14))
                    .strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 2)
                    .frame(width: width, height: geometry.size.height)
                    .offset(x: side == .leading ? 0 : width + Metrics.gap)
                    .transition(.opacity)
            }
        }
        .animation(Motion.ease(0.15), value: dragging.carried?.side)
        .allowsHitTesting(false)
    }

    /// Follows the pointer, a little below it so that the section dots stay in view.
    private var carriedTab: some View {
        GeometryReader { geometry in
            let origin = geometry.frame(in: .global).origin
            if let carried = dragging.carried, let tab = browser.tabs.first(where: { $0.id == carried.id }) {
                FaviconView(tab: tab, size: 16)
                    .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                    .position(x: carried.location.x - origin.x, y: carried.location.y - origin.y + 18)
            }
        }
        .allowsHitTesting(false)
    }

    private var hoverCard: some View {
        GeometryReader { geometry in
            let origin = geometry.frame(in: .global).origin
            if let shown = hover.shown, let button = hover.frames[shown]?.offsetBy(dx: -origin.x, dy: -origin.y) {
                Group {
                    switch shown {
                    case .tab(let id):
                        if let tab = browser.tabs.first(where: { $0.id == id }) {
                            HoverPopover(hover: hover, button: button, available: geometry.size.height) { arrowY, _ in
                                TabHoverCard(tab: tab, arrowY: arrowY)
                            }
                        }
                    case .section(let number):
                        HoverPopover(hover: hover, button: button, available: geometry.size.height, arrowOffset: 28) { arrowY, maxHeight in
                            SectionCard(section: browser.sections[number - 1], hover: hover, arrowY: arrowY, available: maxHeight)
                        }
                    case .downloads:
                        HoverPopover(hover: hover, button: button, available: geometry.size.height, arrowOffset: 28) { arrowY, maxHeight in
                            DownloadsCard(hover: hover, arrowY: arrowY, available: maxHeight)
                        }
                    }
                }
                .transition(.asymmetric(
                    insertion: .identity, // it makes its own entrance, out of its arrow
                    removal: .scale(scale: 0.97, anchor: .leading).combined(with: .opacity)))
            }
        }
        .animation(Motion.previewOut, value: hover.shown == nil)
    }

    /// Back to the page, with the keyboard, and the match selected.
    private func closeFind(in paneTab: BrowserTab) {
        paneTab.finding.hide()
        if let webView = paneTab.webView { webView.window?.makeFirstResponder(webView) }
    }

    /// Returns the keyboard to the page. On the start page the address field has it.
    private func focusPage() {
        guard !tab.isEmpty else { return }
        // Once SwiftUI has put the selected tab's web view in the window, which for a side of a
        // split that has just appeared takes a moment longer.
        let tab = tab
        Task {
            for _ in 0..<10 {
                if let webView = tab.webView, let window = webView.window {
                    if tab === browser.selectedTab, !browser.isEditingAddress { window.makeFirstResponder(webView) }
                    return
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
    }

    private func pointerMoved(_ distance: CGFloat?) {
        isPointerOnPageTop = distance.map { $0 <= WindowChrome.titlebarHeight - Metrics.gap } ?? false
        switch distance {
        case .some(let y) where y <= 4: isPointerAtTop = true
        // Stay until the pointer is clear of the toolbar.
        case .some(let y) where y <= Metrics.toolbarInset + Metrics.toolbarHeight + 12: break
        default: isPointerAtTop = false
        }
    }
}

/// SwiftUI makes the view more often than it shows it, and throws the rest away. A browser comes
/// with a web view, so it waits until it is needed.
private final class WindowModel {
    private let isPrivate: Bool
    private(set) lazy var browser: BrowserModel = {
        if isPrivate { return .makePrivate() }
        let browser = BrowserModel()
        SessionStore.shared.adopt(browser) // with its tabs from last time
        return browser
    }()

    init(isPrivate: Bool) { self.isPrivate = isPrivate }
}

private struct ErrorView: View {
    let error: BrowserTab.LoadError
    let tab: BrowserTab

    var body: some View {
        ZStack {
            Color.framePage
            ContentUnavailableView {
                Label(error.title, systemImage: "exclamationmark.triangle")
            } description: {
                Text(error.message)
                if let url = error.url { Text(url.absoluteString).lineLimit(2) }
            } actions: {
                if error.url != nil {
                    Button("Try Again") {
                        ContentBlocker.shared.retryIfFailed()
                        tab.reload()
                    }
                }
                if error.isForLackOfBlocking {
                    Button("Open Without Blocking") {
                        ContentBlocker.shared.allowsUnfiltered = true
                        tab.reload()
                    }
                }
            }
        }
    }
}
