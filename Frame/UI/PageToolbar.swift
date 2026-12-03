import SwiftUI

/// The card with the window buttons, navigation and address that floats over the top of the page.
struct PageToolbar: View {
    static let padding: CGFloat = 16
    let isShown: Bool
    /// Whether to leave room for the window buttons at the start.
    let hasWindowButtons: Bool

    @Environment(BrowserModel.self) private var browser
    @AppStorage(SettingsKey.searchEngine) private var engine = SearchEngine.default
    @AppStorage(SettingsKey.customSearchTemplate) private var customTemplate = ""
    @State private var text = ""
    @State private var hasArrived = Motion.isReduced
    @State private var isAtRest = Motion.isReduced

    private var provider: SearchProvider { SearchProvider(engine: engine, customTemplate: customTemplate) }

    var body: some View {
        let tab = browser.selectedTab
        let action = browser.isEditingAddress ? AddressResolver(search: provider).resolve(text) : nil

        HStack(spacing: 14) {
            if hasWindowButtons { Color.clear.frame(width: WindowChrome.buttonsWidth) }
            HStack(spacing: 0) {
                ToolButton("Back", "chevron.left", enabled: tab.canGoBack, action: tab.goBack)
                ToolButton("Forward", "chevron.right", enabled: tab.canGoForward, action: tab.goForward)
            }
            .controlCapsule()

            Group {
                // On the start page too, shown or not, so that typing there needs no change of field.
                if browser.isEditingAddress || tab.isEmpty {
                    AddressField(text: $text, isAtRest: isAtRest) { if let action { browser.open(action) } }
                        .overlay(alignment: .top) {
                            if let action, hasArrived { // the panel comes out of the field
                                SuggestionPanel(action: action, text: text, engine: provider.displayName) { browser.open(action) }
                                    .padding(.horizontal, -10)
                                    .offset(y: Metrics.controlHeight + 8)
                                    .transition(.asymmetric(
                                        insertion: .modifier(active: PanelScale(x: 0.96, y: 0.9, opacity: 0), identity: PanelScale()),
                                        removal: .modifier(active: PanelScale(x: 0.98, y: 0.98, opacity: 0), identity: PanelScale())))
                            }
                        }
                        .animation(action != nil && hasArrived ? Motion.suggestionsIn : Motion.suggestionsOut, value: action != nil && hasArrived)
                } else {
                    address(tab)
                }
            }
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)

            shield(tab).controlCapsule()
        }
        .padding(.leading, Self.padding)
        .padding(.trailing, 8)
        .frame(height: Metrics.toolbarHeight)
        .background {
            Color.clear
                .contentShape(.rect)
                .gesture(WindowDragGesture())
                .allowsWindowActivationEvents(true)
        }
        .floating(.frameToolbar, radius: Metrics.toolbarRadius)
        .background {
            // On its own, so the shadow isn't cast by what is inside.
            RoundedRectangle(cornerRadius: Metrics.toolbarRadius, style: .circular)
                .fill(.black.opacity(0.35))
                .blur(radius: 22)
                .offset(y: 18)
                .allowsHitTesting(false)
        }
        .foregroundStyle(Color.frameText)
        .font(.system(size: 13))
        .task(id: isShown) {
            hasArrived = isShown && Motion.isReduced
            isAtRest = hasArrived
            guard isShown, !Motion.isReduced else { return }
            try? await Task.sleep(for: .seconds(Motion.toolbarArrival))
            guard !Task.isCancelled else { return }
            hasArrived = true
            try? await Task.sleep(for: .seconds(Motion.toolbarRest - Motion.toolbarArrival))
            guard !Task.isCancelled else { return }
            isAtRest = true
        }
    }

    /// Centred until it is edited, with Reload at its end.
    private func address(_ tab: BrowserTab) -> some View {
        HStack(spacing: 0) {
            Button { browser.editAddress() } label: {
                HStack(spacing: 6) {
                    SecurityIcon(security: tab.security)
                    Text(tab.displayAddress.isEmpty ? "Search or enter address" : tab.displayAddress)
                        .foregroundStyle(tab.displayAddress.isEmpty ? Color.frameSecondary : .frameText)
                        // Long hosts keep their end, which is the part that identifies the site.
                        .truncationMode(.head)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edit address")

            if tab.isLoading {
                ToolButton("Stop", "xmark", width: 28, height: 26, radius: 13, action: tab.stop)
            } else {
                ToolButton("Reload", "arrow.clockwise", enabled: !tab.isEmpty, width: 28, height: 26, radius: 13, action: tab.reload)
            }
        }
        .padding(.leading, 34) // balances Reload
        .padding(.trailing, 4)
        .frame(height: Metrics.controlHeight)
        .background(Color.overlay(0.07, light: 0.05), in: .capsule(style: .circular))
        .overlay { Capsule(style: .circular).strokeBorder(Color.overlay(0.09, light: 0.07)).allowsHitTesting(false) }
    }

    /// Turns blocking on and off for the site on screen.
    @ViewBuilder
    private func shield(_ tab: BrowserTab) -> some View {
        if ContentBlocker.shared.state == .failed {
            ToolButton("Blocking isn’t available", "exclamationmark.shield", enabled: false) {}
        } else if tab.isBlockingOff {
            ToolButton("Block Ads and Trackers on \(tab.displayAddress)", "shield.slash", action: tab.toggleBlocking)
        } else if (tab.loadError?.url ?? tab.url)?.asciiHost != nil {
            // An error page loaded nothing, whatever the page before it did.
            ShieldButton(blocked: tab.loadError == nil ? tab.blocked : BlockedCount(), site: tab.displayAddress, action: tab.toggleBlocking)
        } else {
            ToolButton("Ads and trackers are blocked", "shield", enabled: false) {}
        }
    }
}

/// The shield on a site with blocking on, with how many requests it stopped on the page.
/// Pressing it allows them on the site.
private struct ShieldButton: View {
    let blocked: BlockedCount
    let site: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .circular)
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "shield").font(.system(size: 14, weight: .medium))
                Text(count)
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(blocked.requests)))
                    .animation(Motion.ease(0.2), value: blocked.requests)
            }
            .padding(.horizontal, 9)
            // Room for three digits, so the address beside it doesn't move as the count grows.
            .frame(minWidth: 58)
            .frame(height: 30)
            .background(Color.overlay(isHovered ? 0.08 : 0), in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.frameControl)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel("Allow Ads and Trackers on \(site)")
        .accessibilityValue(summary)
    }

    private var count: String { blocked.requests > 999 ? "999+" : "\(blocked.requests)" }

    private var summary: String {
        let requests = blocked.requests, domains = blocked.domains.count
        if requests == 0 { return "Nothing blocked on this page" }
        return "\(requests) \(requests == 1 ? "ad or tracker" : "ads and trackers") blocked on this page, from "
            + "\(domains) \(domains == 1 ? "domain" : "domains")"
    }

    private var help: String { "\(summary)\nAllow Ads and Trackers on \(site)" }
}

/// Grows out of the bottom of the address field. The panel is drawn offset, so it is scaled about
/// where it shows rather than where it is laid out.
private struct PanelScale: ViewModifier {
    var x: CGFloat = 1
    var y: CGFloat = 1
    var opacity: Double = 1

    func body(content: Content) -> some View {
        content
            .visualEffect { [x, y] effect, geometry in
                effect.scaleEffect(
                    x: x, y: y,
                    anchor: UnitPoint(x: 0.5, y: geometry.size.height > 0 ? (Metrics.controlHeight + 8) / geometry.size.height : 0))
            }
            .opacity(opacity)
    }
}

/// What pressing Return will do.
private struct SuggestionPanel: View {
    let action: AddressAction
    let text: String
    let engine: String
    let open: () -> Void
    @State private var isShown = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Image(systemName: isSearch ? "magnifyingglass" : "globe").font(.system(size: 13, weight: .medium)).frame(width: 14)
                Text(title).fontWeight(.semibold)
                Spacer(minLength: 12)
                HStack(spacing: 6) {
                    Text(isSearch ? "Search \(engine)" : "Open")
                    Image(systemName: "return")
                }
                .font(.system(size: 12))
                .opacity(0.88)
            }
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(Color.accentColor, in: .rect(cornerRadius: 8, style: .circular))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .offset(y: isShown || Motion.isReduced ? 0 : 5)
        .opacity(isShown || Motion.isReduced ? 1 : 0)
        .onAppear { withAnimation(Motion.suggestionRow(0)) { isShown = true } }
        .padding(6)
        .floating(.framePanel, radius: 16, border: 0.1)
        .compositingGroup()
        .shadow(color: .black.opacity(0.4), radius: 30, y: 24)
    }

    private var isSearch: Bool { if case .search = action { true } else { false } }

    private var title: String {
        switch action {
        case .visit(let url): url.asciiHost ?? url.absoluteString
        case .search(_, let query): query
        }
    }
}

private struct AddressField: View {
    @Environment(BrowserModel.self) private var browser
    @Binding var text: String
    let isAtRest: Bool
    let submit: () -> Void
    @State private var selection: TextSelection?
    @State private var hasRing = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.frameSecondary)
            TextField("Search or enter address", text: $text, selection: $selection)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused($isFocused)
                .onSubmit(submit)
                .onExitCommand { browser.isEditingAddress = false }
                // AppKit's field lags behind a moving toolbar, so its text is drawn here until then.
                .opacity(isAtRest ? 1 : 0)
                .overlay(alignment: .leading) {
                    if !isAtRest {
                        Text(text.isEmpty ? "Search or enter address" : text)
                            .foregroundStyle(text.isEmpty ? Color.frameSecondary : .frameText)
                            .lineLimit(1)
                            .accessibilityHidden(true)
                    }
                }
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.frameControl)
                        .frame(width: 22, height: 22)
                        .background(Color.overlay(0.14, light: 0.08), in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .help("Clear")
                .accessibilityLabel("Clear")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: Metrics.controlHeight)
        .background(Color.overlay(0.1, light: 0.05), in: .capsule(style: .circular))
        .overlay { Capsule(style: .circular).strokeBorder(Color.overlay(0.09, light: 0.07)).allowsHitTesting(false) }
        .overlay { Capsule(style: .circular).strokeBorder(Color.accentColor).opacity(hasRing ? 1 : 0).allowsHitTesting(false) }
        .overlay {
            // Widens from the field's edge.
            Capsule(style: .circular).inset(by: hasRing ? -1.5 : 0)
                .stroke(Color.accentColor.opacity(0.3), lineWidth: hasRing ? 3 : 0)
                .opacity(hasRing ? 1 : 0)
                .allowsHitTesting(false)
        }
        .onAppear {
            begin()
            withAnimation(Motion.ring) { hasRing = browser.isEditingAddress }
        }
        .onChange(of: browser.addressFocusRequest) { begin() }
        .onChange(of: browser.selectedTab.id) { begin() }
        .onChange(of: browser.isEditingAddress) { _, isEditing in
            withAnimation(Motion.ring) { hasRing = isEditing }
            // Back to the start page, ready for typing again.
            if !isEditing { begin() }
        }
        .onChange(of: text) { _, text in
            // The start page: typing is all it takes.
            if !text.isEmpty, !browser.isEditingAddress { browser.isEditingAddress = true }
        }
        .onChange(of: isFocused) { wasFocused, isFocused in
            // Clicking into the page ends editing.
            if wasFocused, !isFocused { browser.isEditingAddress = false }
        }
    }

    private func begin() {
        let tab = browser.selectedTab
        text = (tab.loadError?.url ?? tab.url)?.absoluteString ?? ""
        // Deferred: right after the toolbar or tab appears, the field isn't ready to take focus.
        Task {
            guard browser.isEditingAddress || browser.selectedTab.isEmpty else { return }
            isFocused = true
            if !text.isEmpty { selection = TextSelection(range: text.startIndex..<text.endIndex) }
        }
    }
}
