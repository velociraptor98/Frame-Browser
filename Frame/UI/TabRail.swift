import SwiftUI

/// The fixed-width vertical bar: a system sidebar list with one icon per tab.
struct TabRail: View {
    static let width: CGFloat = 64
    static let iconSize: CGFloat = 20
    /// Between a sidebar row's content and the edge of its highlight.
    private static let rowMargin: CGFloat = 6
    /// How much of the system's margin beside the highlights to take off, so that it is about as
    /// wide as the frame's border.
    private static let trim: CGFloat = 4

    @Environment(BrowserModel.self) private var browser
    let hover: TabHover

    var body: some View {
        VStack(spacing: 0) {
            List(selection: selection) {
                ForEach(browser.tabs) { tab in
                    TabRow(tab: tab, hover: hover)
                }
                .onMove { browser.moveTabs(from: $0, to: $1) }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden) // the window's frame is the background
            .scrollIndicators(.never)
            .padding(.horizontal, -Self.trim)
            .frame(width: Self.width)
            .clipped()

            ToolButton("New Tab", "plus", action: browser.newTab)
                .padding(.vertical, 10)
        }
        .frame(width: Self.width)
        .overlay { closeButton }
        .accessibilityLabel("Tabs")
    }

    /// Beside the icon under the pointer, midway between it and the edge of the row so the gaps
    /// match. Above the list because a row only takes clicks up to its content's edge.
    private var closeButton: some View {
        GeometryReader { geometry in
            if let tab = browser.tabs.first(where: { $0.id == hover.rowID }), let row = hover.frames[tab.id] {
                let origin = geometry.frame(in: .global).origin
                let iconEdge = row.midX + Self.iconSize / 2
                CloseButton { browser.close(tab) }
                    .onHover { $0 ? hover.enteredRow(tab.id) : hover.leftRow(tab.id) }
                    .position(x: (iconEdge + row.maxX + Self.rowMargin) / 2 - origin.x, y: row.midY - origin.y)
                    .id(tab.id)
            }
        }
    }

    private var selection: Binding<BrowserTab.ID?> {
        Binding {
            browser.selectedTab.id
        } set: { id in
            if let tab = browser.tabs.first(where: { $0.id == id }) { browser.select(tab) }
        }
    }
}

private struct TabRow: View {
    @Environment(BrowserModel.self) private var browser
    let tab: BrowserTab
    let hover: TabHover

    var body: some View {
        Group {
            if tab.isLoading {
                ProgressView().controlSize(.small)
            } else {
                FaviconView(tab: tab, size: TabRail.iconSize)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 34)
        .contentShape(.rect)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { hover.frames[tab.id] = $0 }
        .onHover { inside in
            if inside { hover.enteredRow(tab.id) } else { hover.leftRow(tab.id) }
        }
        .contextMenu { TabActions(tab: tab) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tab.displayTitle)
        .accessibilityAction(named: "Close Tab") { browser.close(tab) }
    }
}

private struct CloseButton: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .frame(width: 16, height: 16)
                .background(.primary.opacity(isHovered ? 0.15 : 0), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .onHover { isHovered = $0 }
        .help("Close Tab")
    }
}

struct FaviconView: View {
    let tab: BrowserTab
    let size: CGFloat

    var body: some View {
        Group {
            if let error = tab.loadError, error.url != nil {
                Image(systemName: "exclamationmark.triangle").font(.system(size: size * 0.8))
            } else if let icon = tab.favicon {
                Image(decorative: icon, scale: 1).resizable().interpolation(.high).scaledToFit()
                    .clipShape(.rect(cornerRadius: size * 0.2))
            } else if let letter = tab.displayAddress.first, letter.isLetter || letter.isNumber {
                Text(String(letter).uppercased())
                    .font(.system(size: size * 0.8, weight: .semibold, design: .rounded))
            } else {
                Image(systemName: "globe").font(.system(size: size * 0.85))
            }
        }
        .frame(width: size, height: size)
    }
}
