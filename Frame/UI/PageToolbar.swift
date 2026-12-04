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
    /// From history, for what is typed.
    @State private var pages: [HistoryEntry] = []
    /// The row of the panel that Return opens.
    @State private var highlighted = 0

    private var provider: SearchProvider { SearchProvider(engine: engine, customTemplate: customTemplate) }

    var body: some View {
        let tab = browser.selectedTab
        let action = browser.isEditingAddress ? AddressResolver(search: provider).resolve(text) : nil
        let rows = action.map { Suggestion.list(for: $0, pages: pages) } ?? []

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
                    AddressField(text: $text, isAtRest: isAtRest) { move($0, in: rows) } submit: {
                        if !rows.isEmpty { browser.open(rows[min(highlighted, rows.count - 1)].action) }
                    }
                        .overlay(alignment: .top) {
                            if action != nil, hasArrived { // the panel comes out of the field
                                SuggestionPanel(rows: rows, engine: provider.displayName, highlighted: $highlighted) { browser.open($0.action) }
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
        .task(id: "\(browser.isEditingAddress) \(text)") { await suggest() }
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

    /// Pages from history for what is typed. Not for the address the field starts with, which
    /// hasn't been typed.
    private func suggest() async {
        highlighted = 0
        let tab = browser.selectedTab
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard browser.isEditingAddress, !typed.isEmpty, text != (tab.loadError?.url ?? tab.url)?.absoluteString else {
            pages = []
            return
        }
        let found = await BrowsingProfile.shared.history.suggestions(for: typed)
        if !Task.isCancelled { pages = found }
    }

    /// Up and down the panel's rows, stopping at either end.
    /// - Returns: whether there was a list to move in.
    private func move(_ direction: Int, in rows: [Suggestion]) -> Bool {
        guard rows.count > 1 else { return false }
        highlighted = min(max(highlighted + direction, 0), rows.count - 1)
        return true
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

/// What pressing Return will do, and pages from history that it could open instead.
private struct SuggestionPanel: View {
    let rows: [Suggestion]
    let engine: String
    @Binding var highlighted: Int
    let open: (Suggestion) -> Void

    var body: some View {
        VStack(spacing: 2) {
            // By position, so a row that stays as the text changes doesn't come in again.
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                SuggestionRow(suggestion: row, engine: engine, index: index, isHighlighted: index == highlighted) { open(row) }
                    .onHover { if $0 { highlighted = index } }
            }
        }
        .padding(6)
        .floating(.framePanel, radius: 16, border: 0.1)
        .compositingGroup()
        .shadow(color: .black.opacity(0.4), radius: 30, y: 24)
    }
}

private struct SuggestionRow: View {
    let suggestion: Suggestion
    let engine: String
    let index: Int
    let isHighlighted: Bool
    let open: () -> Void
    @State private var isShown = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                switch suggestion {
                case .typed(let action):
                    Image(systemName: Self.isSearch(action) ? "magnifyingglass" : "globe")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 14)
                    Text(Self.title(of: action)).fontWeight(.semibold)
                    Spacer(minLength: 12)
                    HStack(spacing: 6) {
                        Text(Self.isSearch(action) ? "Search \(engine)" : "Open")
                        if isHighlighted { Image(systemName: "return") }
                    }
                    .font(.system(size: 12))
                    .opacity(0.88)
                case .page(let entry):
                    let address = Suggestion.shown(entry.url)
                    Color.clear.frame(width: 14) // lines up with the text above
                    Text(entry.title.isEmpty ? address : entry.title)
                    if !entry.title.isEmpty {
                        // Before the title gets the room: any page can choose a title that looks like
                        // another site's address, so the real one always shows, its host first.
                        Text(address)
                            .font(.system(size: 12))
                            .foregroundStyle(isHighlighted ? Color.white.opacity(0.75) : Color.frameSecondary)
                            .truncationMode(.tail)
                            .frame(minWidth: 0, maxWidth: 260, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .layoutPriority(1)
                    }
                    Spacer(minLength: 12)
                    if isHighlighted { Image(systemName: "return").font(.system(size: 12)).opacity(0.88) }
                }
            }
            .lineLimit(1)
            .foregroundStyle(isHighlighted ? Color.white : Color.frameText)
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(isHighlighted ? Color.accentColor : .clear, in: .rect(cornerRadius: 8, style: .circular))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
        .offset(y: isShown || Motion.isReduced ? 0 : 5)
        .opacity(isShown || Motion.isReduced ? 1 : 0)
        .onAppear { withAnimation(Motion.suggestionRow(index)) { isShown = true } }
    }

    private static func isSearch(_ action: AddressAction) -> Bool { if case .search = action { true } else { false } }

    private static func title(of action: AddressAction) -> String {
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
    /// Up (-1) or down (1) the suggestions. Returns whether there were any to move through.
    let move: (Int) -> Bool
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
                .onKeyPress(.downArrow) { move(1) ? .handled : .ignored }
                .onKeyPress(.upArrow) { move(-1) ? .handled : .ignored }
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
