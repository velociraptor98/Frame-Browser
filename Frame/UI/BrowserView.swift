import SwiftUI

/// One browser window: a frame whose left side is the tab rail, with the page set into it. The
/// top of the frame grows over the page to show the toolbar, which spans the window above the
/// rail, when the pointer reaches the top edge or the address is being edited.
struct BrowserView: View {
    @State private var browser = BrowserModel()
    @State private var hover = TabHover()
    @State private var isPointerAtTop = false
    @State private var isPointerOnTopEdge = false
    @State private var isPointerOverToolbar = false
    /// On the page, but at title-bar height.
    @State private var isPointerOnPageTop = false
    @State private var isFullScreen = false
    @Environment(\.colorScheme) private var systemScheme

    private var tab: BrowserTab { browser.selectedTab }
    private var showsToolbar: Bool {
        isPointerAtTop || isPointerOnTopEdge || isPointerOverToolbar || browser.isEditingAddress
    }
    /// Panels that float over the page match the page rather than the system appearance.
    private var pageScheme: ColorScheme { tab.isPageDark.map { $0 ? .dark : .light } ?? systemScheme }

    var body: some View {
        HStack(spacing: 0) {
            TabRail(hover: hover)
                .padding(.top, WindowChrome.toolbarHeight) // always, so nothing moves when the toolbar appears
                .ignoresSafeArea()
            page
                .padding([.top, .trailing, .bottom], FrameMetrics.border)
                .ignoresSafeArea()
        }
        .overlay(alignment: .top) { topEdge.ignoresSafeArea() }
        .overlay(alignment: .top) { toolbar.ignoresSafeArea() }
        .animation(.smooth(duration: 0.22), value: showsToolbar)
        .background { WindowFrame().ignoresSafeArea() }
        .overlay { hoverCard.ignoresSafeArea() }
        .frame(minWidth: 640, minHeight: 400)
        .background(WindowChrome(
            showsButtons: showsToolbar, isMovable: !isPointerOnPageTop || showsToolbar, isFullScreen: $isFullScreen))
        .background(KeyWindowReporter(browser: browser))
        .navigationTitle(tab.displayTitle)
        .environment(browser)
        .onChange(of: browser.isEditingAddress) { _, isEditing in
            if isEditing { hover.dismiss() } else { focusPage() }
        }
        .onChange(of: browser.tabs.map(\.id)) { _, open in hover.keepOnly(open) }
        .onChange(of: tab.id) {
            if !browser.isEditingAddress { focusPage() }
        }
    }

    private var toolbar: some View {
        ZStack(alignment: .top) {
            if showsToolbar {
                PageToolbar(pageScheme: pageScheme, hasWindowButtons: !isFullScreen)
                    .onHover { isPointerOverToolbar = $0 }
                    .onDisappear { isPointerOverToolbar = false }
                    .transition(.opacity)
            }
        }
    }

    /// The frame's top border and the space above the rail: reaching either shows the toolbar.
    private var topEdge: some View {
        Color.clear
            .frame(height: WindowChrome.toolbarHeight)
            .contentShape(TopEdge(railWidth: TabRail.width))
            .onHover { isPointerOnTopEdge = $0 }
            .gesture(WindowDragGesture())
            .allowsWindowActivationEvents(true)
    }

    private var page: some View {
        let opening = FrameOpening(topInset: showsToolbar ? WindowChrome.toolbarHeight - FrameMetrics.border : 0)
        return ZStack {
            WebView(tab: tab, onPointerMove: pointerMoved)
            if tab.isEmpty { StartView(showsHint: !browser.isEditingAddress) }
            if let error = tab.loadError { ErrorView(error: error) { tab.reload() } }
        }
        .clipShape(opening)
        .background { opening.fill(.background).shadow(color: .black.opacity(0.18), radius: 3, y: 1) }
        .overlay { opening.stroke(.separator, lineWidth: 1).allowsHitTesting(false) }
    }

    private var hoverCard: some View {
        GeometryReader { geometry in
            let origin = geometry.frame(in: .global).origin
            if let tab = browser.tabs.first(where: { $0.id == hover.tabID }), let frame = hover.frames[tab.id] {
                TabHoverCard(tab: tab, hover: hover, gap: TabRail.width + 8 - frame.maxX)
                    .fixedSize()
                    .modifier(KeepInside(top: frame.minY - origin.y, available: geometry.size.height))
                    .offset(x: frame.maxX - origin.x)
                    .environment(\.colorScheme, pageScheme)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.12), value: hover.tabID)
    }

    /// Returns the keyboard to the page.
    private func focusPage() {
        // After SwiftUI has put the selected tab's web view in the window.
        Task { tab.webView?.window?.makeFirstResponder(tab.webView) }
    }

    private func pointerMoved(_ distance: CGFloat?) {
        isPointerOnPageTop = distance.map { $0 <= WindowChrome.toolbarHeight - FrameMetrics.border } ?? false
        switch distance {
        case .some(let y) where y <= 4: isPointerAtTop = true
        // Stay until the pointer is clear of the toolbar. Distances start below the border.
        case .some(let y) where y <= WindowChrome.toolbarHeight - FrameMetrics.border + 12: break
        default: isPointerAtTop = false
        }
    }
}

private nonisolated struct TopEdge: Shape {
    let railWidth: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: FrameMetrics.border))
        path.addRect(CGRect(x: rect.minX, y: rect.minY, width: railWidth, height: rect.height))
        return path
    }
}

/// Moves a view down to `top`, but never past the bottom of the window.
private struct KeepInside: ViewModifier {
    let top: CGFloat
    let available: CGFloat
    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .offset(y: max(8, min(top, available - height - 8)))
    }
}

private struct StartView: View {
    let showsHint: Bool

    var body: some View {
        ZStack {
            Rectangle().fill(.background)
            Text("⌘L to search or enter an address")
                .foregroundStyle(.tertiary)
                .opacity(showsHint ? 1 : 0)
        }
    }
}

private struct ErrorView: View {
    let error: BrowserTab.LoadError
    let retry: () -> Void

    var body: some View {
        ZStack {
            Rectangle().fill(.background)
            ContentUnavailableView {
                Label(error.title, systemImage: "exclamationmark.triangle")
            } description: {
                Text(error.message)
                if let url = error.url { Text(url.absoluteString).lineLimit(2) }
            } actions: {
                if error.url != nil { Button("Try Again", action: retry) }
            }
        }
    }
}
