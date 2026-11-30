import SwiftUI

/// Controls shown in the top of the frame: navigation, address, reload.
struct PageToolbar: View {
    /// For the suggestion, which floats over the page.
    let pageScheme: ColorScheme
    /// Whether to leave room for the window buttons at the start.
    let hasWindowButtons: Bool
    @Environment(BrowserModel.self) private var browser
    @AppStorage(SettingsKey.searchEngine) private var engine = SearchEngine.default
    @AppStorage(SettingsKey.customSearchTemplate) private var customTemplate = ""
    @State private var text = ""

    /// Both sides are equally wide, which centres the address.
    private var sideWidth: CGFloat { hasWindowButtons ? WindowChrome.buttonsWidth + 14 + controlsWidth : controlsWidth }
    private let controlsWidth: CGFloat = 72
    private let fieldWidth: CGFloat = 520
    private var provider: SearchProvider { SearchProvider(engine: engine, customTemplate: customTemplate) }

    var body: some View {
        let tab = browser.selectedTab
        let action = browser.isEditingAddress ? AddressResolver(search: provider).resolve(text) : nil

        VStack(spacing: 6) {
            bar(tab, action)
            if let action {
                suggestion(action)
                    .frame(maxWidth: fieldWidth)
                    .padding(.horizontal, sideWidth + 22) // as wide as the field
                    .environment(\.colorScheme, pageScheme)
            }
        }
    }

    private func bar(_ tab: BrowserTab, _ action: AddressAction?) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ToolButton("Back", "chevron.left", enabled: tab.canGoBack, action: tab.goBack)
                ToolButton("Forward", "chevron.right", enabled: tab.canGoForward, action: tab.goForward)
            }
            .controlCapsule()
            .frame(width: controlsWidth, alignment: .leading)
            .frame(width: sideWidth, alignment: .trailing)

            Spacer(minLength: 0)
            Group {
                if browser.isEditingAddress {
                    AddressField(text: $text) { if let action { browser.open(action) } }
                } else {
                    address(tab)
                }
            }
            .frame(maxWidth: fieldWidth, minHeight: 28, maxHeight: 28)
            .controlCapsule()
            Spacer(minLength: 0)

            HStack(spacing: 0) {
                shield(tab)
                if tab.isLoading {
                    ToolButton("Stop", "xmark", action: tab.stop)
                } else {
                    ToolButton("Reload", "arrow.clockwise", enabled: !tab.isEmpty, action: tab.reload)
                }
            }
            .controlCapsule()
            .frame(width: sideWidth, alignment: .trailing)
        }
        .padding(.horizontal, WindowChrome.buttonsMargin)
        .frame(height: WindowChrome.toolbarHeight)
        .frame(maxWidth: .infinity)
        .background {
            Color.clear // the frame shows through
                .contentShape(.rect)
                .gesture(WindowDragGesture())
                .allowsWindowActivationEvents(true)
        }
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
                "shield.lefthalf.filled", enabled: hasSite, action: tab.toggleBlocking)
        }
    }

    /// Centred, like Safari's, until it is edited.
    private func address(_ tab: BrowserTab) -> some View {
        Button { browser.editAddress() } label: {
            HStack(spacing: 5) {
                SecurityIcon(security: tab.security)
                Text(tab.displayAddress.isEmpty ? "Search or enter address" : tab.displayAddress)
                    .foregroundStyle(tab.displayAddress.isEmpty ? .secondary : .primary)
                    // Long hosts keep their end, which is the part that identifies the site.
                    .truncationMode(.head)
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Edit address")
    }

    private func suggestion(_ action: AddressAction) -> some View {
        Button { browser.open(action) } label: {
            HStack(spacing: 8) {
                switch action {
                case .visit(let url):
                    Image(systemName: "globe").frame(width: 18)
                    Text("Go to \(url.asciiHost ?? url.absoluteString)")
                case .search(_, let query):
                    Image(systemName: "magnifyingglass").frame(width: 18)
                    Text("Search \(provider.displayName) for “\(query)”")
                }
                Spacer()
                Image(systemName: "return").foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassPanel(cornerRadius: 12)
    }
}

private struct AddressField: View {
    @Environment(BrowserModel.self) private var browser
    @Binding var text: String
    let submit: () -> Void
    @State private var selection: TextSelection?
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Search or enter address", text: $text, selection: $selection)
            .textFieldStyle(.plain)
            .autocorrectionDisabled()
            .focused($isFocused)
            .padding(.horizontal, 12)
            .onSubmit(submit)
            .onExitCommand { browser.isEditingAddress = false }
            .onAppear(perform: begin)
            .onChange(of: browser.addressFocusRequest) { begin() }
            .onChange(of: browser.selectedTab.id) { begin() }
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
            isFocused = true
            selection = TextSelection(range: text.startIndex..<text.endIndex)
        }
    }
}
