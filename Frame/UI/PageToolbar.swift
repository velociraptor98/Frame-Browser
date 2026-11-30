import SwiftUI

/// The card with the window buttons, navigation and address that floats over the top of the page.
struct PageToolbar: View {
    static let padding: CGFloat = 16
    /// Whether to leave room for the window buttons at the start.
    let hasWindowButtons: Bool

    @Environment(BrowserModel.self) private var browser
    @AppStorage(SettingsKey.searchEngine) private var engine = SearchEngine.default
    @AppStorage(SettingsKey.customSearchTemplate) private var customTemplate = ""
    @State private var text = ""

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
                if browser.isEditingAddress {
                    AddressField(text: $text) { if let action { browser.open(action) } }
                        .overlay(alignment: .top) {
                            if let action {
                                SuggestionPanel(action: action, text: text, engine: provider.displayName) { browser.open(action) }
                                    .padding(.horizontal, -10)
                                    .offset(y: Metrics.controlHeight + 8)
                            }
                        }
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
        } else {
            let hasSite = (tab.loadError?.url ?? tab.url)?.asciiHost != nil
            ToolButton(
                hasSite ? "Allow Ads and Trackers on \(tab.displayAddress)" : "Ads and trackers are blocked",
                "shield", enabled: hasSite, action: tab.toggleBlocking)
        }
    }
}

/// What pressing Return will do.
private struct SuggestionPanel: View {
    let action: AddressAction
    let text: String
    let engine: String
    let open: () -> Void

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
    let submit: () -> Void
    @State private var selection: TextSelection?
    @FocusState private var isFocused: Bool
    /// Whether the text so far was typed on the start page.
    @State private var continuesTyping = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.frameSecondary)
            TextField("Search or enter address", text: $text, selection: $selection)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused($isFocused)
                .onSubmit(submit)
                .onExitCommand { browser.isEditingAddress = false }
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
        .overlay { Capsule(style: .circular).strokeBorder(Color.accentColor).allowsHitTesting(false) }
        .overlay { Capsule(style: .circular).inset(by: -1.5).stroke(Color.accentColor.opacity(0.3), lineWidth: 3).allowsHitTesting(false) }
        .onAppear(perform: begin)
        .onChange(of: browser.addressFocusRequest) { begin() }
        .onChange(of: browser.selectedTab.id) { begin() }
        .onChange(of: isFocused) { wasFocused, isFocused in
            // Clicking into the page ends editing.
            if wasFocused, !isFocused { browser.isEditingAddress = false }
            // Taking focus selects everything, which the next key would replace.
            if isFocused, continuesTyping { moveToEnd() }
        }
    }

    private func begin() {
        let tab = browser.selectedTab
        if let typed = browser.takeTypedAddress() {
            // More keys may arrive at the start page before this field has the focus.
            text = continuesTyping ? text + typed : typed
            continuesTyping = true
        } else {
            text = (tab.loadError?.url ?? tab.url)?.absoluteString ?? ""
            continuesTyping = false
        }
        // Deferred: right after the toolbar or tab appears, the field isn't ready to take focus.
        Task {
            isFocused = true
            if continuesTyping { moveToEnd() } else { selection = TextSelection(range: text.startIndex..<text.endIndex) }
        }
    }

    private func moveToEnd() {
        Task { selection = TextSelection(insertionPoint: text.endIndex) }
    }
}
