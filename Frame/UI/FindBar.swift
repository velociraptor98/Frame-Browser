import SwiftUI

/// Find in page, in the page's top right corner: the field, how many matches there are, and the
/// way between them. Return goes to the next, Shift-Return to the previous, Escape closes it.
struct FindBar: View {
    /// From the top of the page: under where the toolbar comes down, and out of the title bar, where
    /// macOS takes a click for a drag of the window before a button sees it.
    static let top = max(Metrics.toolbarInset + Metrics.toolbarHeight, WindowChrome.titlebarHeight - Metrics.gap) + Metrics.toolbarInset
    static let width: CGFloat = 340

    @Bindable var find: PageFind
    let close: () -> Void
    @FocusState private var isFocused: Bool
    @State private var selection: TextSelection?

    var body: some View {
        let hasMatches = (find.result?.count ?? 0) > 0
        HStack(spacing: 2) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.frameSecondary)
                .padding(.leading, 11)
                .padding(.trailing, 5)
            TextField("Find on Page", text: $find.query, selection: $selection)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused($isFocused)
                .onKeyPress(.return, phases: .down) { press in
                    if press.modifiers.contains(.shift) { find.previous() } else { find.next() }
                    return .handled
                }
                .onExitCommand(perform: close)
            Text(status)
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(find.result?.count == 0 ? Color.red.opacity(0.85) : Color.frameSecondary)
                .fixedSize()
                .padding(.horizontal, 6)
                .accessibilityAddTraits(.updatesFrequently)
            Rectangle().fill(Color.overlay(0.12, light: 0.1)).frame(width: 1, height: 18).padding(.horizontal, 2)
            ToolButton("Previous Match", "chevron.up", enabled: hasMatches, width: 28, height: 26, radius: 13, action: find.previous)
            ToolButton("Next Match", "chevron.down", enabled: hasMatches, width: 28, height: 26, radius: 13, action: find.next)
            ToolButton("Done", "xmark", width: 28, height: 26, radius: 13, action: close)
        }
        .padding(.trailing, 5)
        .frame(maxWidth: Self.width)
        .frame(height: 38)
        .floating(.framePanel, radius: 12)
        .compositingGroup()
        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
        .foregroundStyle(Color.frameText)
        .font(.system(size: 13))
        .onAppear(perform: focus)
        .onChange(of: find.focusRequest) { focus() }
        .onChange(of: find.query) { find.search() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Find on Page")
    }

    private var status: String {
        guard !find.query.isEmpty, let result = find.result else { return "" }
        if result.count == 0 { return "No matches" }
        return "\(result.index) of \(result.count)\(result.isCapped ? "+" : "")"
    }

    /// Deferred: a field that has only just appeared can't take the keyboard yet.
    private func focus() {
        Task {
            isFocused = true
            let query = find.query
            if !query.isEmpty { selection = TextSelection(range: query.startIndex..<query.endIndex) }
        }
    }
}
