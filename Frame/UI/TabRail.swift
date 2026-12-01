import SwiftUI

/// The fixed-width vertical bar: one icon per tab, and a button for a new one.
///
/// Not a `List`: its highlight, spacing and margins can't be made to fit, it takes no clicks in the
/// outer part of a row, and it keeps closed tabs around.
struct TabRail: View {
    @Environment(BrowserModel.self) private var browser
    let hover: TabHover
    @State private var drag: TabDrag?
    /// Where the highlight is: the selected tab's place, or on its way there.
    @State private var highlightY: CGFloat = 0

    private static let step = TabRow.side + TabRow.spacing
    private var selectedIndex: Int { browser.tabs.firstIndex { $0 === browser.selectedTab } ?? 0 }

    var body: some View {
        VStack(spacing: 6) {
            if browser.isPrivate {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.framePrivate)
                    .frame(width: TabRow.side, height: 28)
                    .padding(.top, 8)
                    .help("Private window: nothing is kept once it closes")
                    .accessibilityLabel("Private window")
            }
            ScrollViewReader { scroll in
                ScrollView(.vertical) {
                    VStack(spacing: TabRow.spacing) {
                        ForEach(browser.tabs) { tab in
                            TabRow(tab: tab, hover: hover)
                                .offset(y: drag?.id == tab.id ? drag?.offset ?? 0 : 0)
                                .zIndex(drag?.id == tab.id ? 1 : 0)
                                .simultaneousGesture(reorder(tab))
                        }
                    }
                    .background(alignment: .top) {
                        RoundedRectangle(cornerRadius: 10, style: .circular)
                            .fill(Color.overlay(0.12, light: 0.09))
                            .frame(width: TabRow.side, height: TabRow.side)
                            .offset(y: highlightY + (drag?.id == browser.selectedTab.id ? drag?.offset ?? 0 : 0))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                }
                .scrollIndicators(.never)
                .onAppear { highlightY = CGFloat(selectedIndex) * Self.step }
                .onChange(of: Selection(id: browser.selectedTab.id, index: selectedIndex)) { old, new in
                    let y = CGFloat(new.index) * Self.step
                    // Only another tab's highlight travels; one whose tab moved stays with it.
                    if old.id == new.id { highlightY = y } else { withAnimation(Motion.highlight(distance: y - highlightY)) { highlightY = y } }
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: browser.selectedTab.id) { _, id in scroll.scrollTo(id) }
            }
            ToolButton("New Tab", "plus", width: TabRow.side, height: TabRow.side, radius: 10, action: browser.newTab)
                .padding(.bottom, 10)
        }
        .frame(width: Metrics.railWidth)
        .background(Color.frameRail, in: shape)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.overlay(0.08, light: 0.06)).allowsHitTesting(false) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Metrics.railRadius, style: .circular) }

    /// Tabs trade places as the dragged one passes the middle of its neighbour.
    private func reorder(_ tab: BrowserTab) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                if drag?.id != tab.id {
                    drag = TabDrag(id: tab.id)
                    hover.dismiss()
                }
                guard var current = drag, let index = browser.tabs.firstIndex(where: { $0 === tab }) else { return }
                let step = Self.step
                current.offset = value.translation.height - CGFloat(current.moved) * step
                let direction = current.offset > step / 2 ? 1 : current.offset < -step / 2 ? -1 : 0
                if direction != 0, browser.tabs.indices.contains(index + direction) {
                    current.moved += direction
                    current.offset -= CGFloat(direction) * step
                    browser.moveTabs(from: IndexSet(integer: index), to: direction > 0 ? index + 2 : index - 1)
                }
                drag = current
            }
            .onEnded { _ in drag = nil }
    }

    private struct Selection: Equatable {
        let id: BrowserTab.ID
        let index: Int
    }

    private struct TabDrag {
        let id: BrowserTab.ID
        var moved = 0
        var offset: CGFloat = 0
    }
}

private struct TabRow: View {
    static let side: CGFloat = 40
    static let spacing: CGFloat = 6
    private static let iconSize: CGFloat = 20
    private static let crossSize: CGFloat = 8
    /// Between the edge, the icon, the cross and the other edge while the cross shows.
    private static let gap = (side - iconSize - crossSize) / 3

    @Environment(BrowserModel.self) private var browser
    let tab: BrowserTab
    let hover: TabHover

    private var isSelected: Bool { browser.selectedTab === tab }
    private var showsClose: Bool { hover.rowID == tab.id }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .circular)
        Button { browser.select(tab) } label: {
            icon
                .frame(width: Self.iconSize, height: Self.iconSize)
                // Makes room for the cross, so all three gaps are the same.
                .offset(x: showsClose ? Self.gap - (Self.side - Self.iconSize) / 2 : 0)
                .frame(width: Self.side, height: Self.side)
                // The selected tab's highlight is the rail's, as it moves between tabs.
                .background(Color.overlay(showsClose && !isSelected ? 0.05 : 0, light: showsClose && !isSelected ? 0.04 : 0), in: shape)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if showsClose {
                CloseButton(crossSize: Self.crossSize) { browser.close(tab) }
                    .padding(.trailing, Self.gap - (CloseButton.side - Self.crossSize) / 2)
                    .transition(.opacity)
            }
        }
        .animation(Motion.ease(0.12), value: showsClose)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { hover.frames[tab.id] = $0 }
        .onHover { inside in
            if inside { hover.enteredRow(tab.id) } else { hover.leftRow(tab.id) }
        }
        .contextMenu { TabActions(tab: tab) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tab.displayTitle)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { browser.select(tab) }
        .accessibilityAction(named: "Close Tab") { browser.close(tab) }
    }

    @ViewBuilder
    private var icon: some View {
        if tab.isLoading {
            ProgressView().controlSize(.small)
        } else {
            FaviconView(tab: tab, size: Self.iconSize)
        }
    }
}

private struct CloseButton: View {
    static let side: CGFloat = 16
    let crossSize: CGFloat
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .resizable()
                .fontWeight(.bold)
                .frame(width: crossSize, height: crossSize)
                .frame(width: Self.side, height: Self.side)
                .background(Color.overlay(isHovered ? 0.16 : 0, light: 0.1 * (isHovered ? 1 : 0)), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.frameControl)
        .onHover { isHovered = $0 }
        .help("Close Tab")
    }
}

struct FaviconView: View {
    let tab: BrowserTab
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size / 4, style: .circular)
        Group {
            if let error = tab.loadError, error.url != nil {
                Image(systemName: "exclamationmark.triangle").font(.system(size: size * 0.8))
            } else if let icon = tab.favicon {
                Image(decorative: icon, scale: 1).resizable().interpolation(.high).scaledToFit().clipShape(shape)
            } else if let letter = tab.displayAddress.first, letter.isLetter || letter.isNumber {
                Text(String(letter).uppercased())
                    .font(.system(size: size * 0.6, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(Color.frameTile, in: shape)
            } else {
                Image(systemName: "globe").font(.system(size: size * 0.85))
            }
        }
        .foregroundStyle(Color.frameText)
        .frame(width: size, height: size)
    }
}
