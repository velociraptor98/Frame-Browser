import SwiftUI

/// The fixed-width vertical bar: the sections, one icon per tab of the current one, and a button
/// for a new tab.
struct TabRail: View {
    @Environment(BrowserModel.self) private var browser
    let hover: TabHover
    let dragging: TabDragging

    var body: some View {
        VStack(spacing: 6) {
            VStack(spacing: 7) {
                if browser.isPrivate {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.framePrivate)
                        .frame(width: TabRow.side, height: 28)
                        .help("Private window: nothing is kept once it closes")
                        .accessibilityLabel("Private window")
                }
                SectionSwitcher(hover: hover, dropTarget: dragging.carried?.section.map { browser.sections[$0 - 1] })
                Rectangle().fill(Color.overlay(0.11, light: 0.1)).frame(width: 24, height: 1)
            }
            .padding(.top, browser.isPrivate ? 8 : 11)
            TabList(section: browser.currentSection, hover: hover, dragging: dragging)
                .id(browser.currentSection.number)
            if !browser.downloads.items.isEmpty {
                DownloadsButton(hover: hover).transition(.scale(scale: 0.6).combined(with: .opacity))
            }
            ToolButton("New Tab", "plus", width: TabRow.side, height: TabRow.side, radius: 10, action: browser.newTab)
                .padding(.bottom, 10)
        }
        .animation(Motion.previewIn, value: browser.downloads.items.isEmpty)
        .frame(width: Metrics.railWidth)
        .background(Color.frameRail, in: shape)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.overlay(0.08, light: 0.06)).allowsHitTesting(false) }
        .onChange(of: browser.tabs.map(\.id)) {
            // Closed, or left behind in its section, in the middle of the drag: that doesn't end it.
            if let carried = dragging.carried, !browser.tabs.contains(where: { $0.id == carried.id }) { dragging.carried = nil }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Metrics.railRadius, style: .circular) }
}

/// A tab dragged out of the list: onto a section's dot, or onto the page to show it beside another.
@Observable
final class TabDragging {
    var carried: CarriedTab?
    /// Where the page is, in the window.
    @ObservationIgnored var page = CGRect.zero

    /// The side of the page the pointer is on, if it is on the page.
    func side(at location: CGPoint) -> SplitSide? {
        guard page.contains(location) else { return nil }
        return location.x < page.midX ? .leading : .trailing
    }
}

/// Not the tab itself: SwiftUI holds on to the last value of a state, and so to a closed tab.
struct CarriedTab: Equatable {
    let id: BrowserTab.ID
    let location: CGPoint
    /// Number of the section where it would go.
    let section: Int?
    /// The side of the page where it would go.
    let side: SplitSide?
}

/// Not a `List`: its highlight, spacing and margins can't be made to fit, it takes no clicks in the
/// outer part of a row, and it keeps closed tabs around.
private struct TabList: View {
    @Environment(BrowserModel.self) private var browser
    let section: TabSection
    let hover: TabHover
    let dragging: TabDragging
    @State private var drag: TabDrag?
    @GestureState private var isDragging = false
    /// Where the highlight is: the selected tab's place, or on its way there.
    @State private var highlightY: CGFloat = 0
    @State private var frame = CGRect.zero

    private static let step = TabRow.side + TabRow.spacing

    var body: some View {
        let shown = section.shownTabs
        let selection = Selection(
            id: section.selectedTab?.id, index: shown.first.flatMap { first in section.tabs.firstIndex { $0 === first } } ?? 0,
            rows: shown.count)
        ScrollViewReader { scroll in
            ScrollView(.vertical) {
                VStack(spacing: TabRow.spacing) {
                    ForEach(section.tabs) { tab in
                        TabRow(tab: tab, hover: hover)
                            .opacity(dragging.carried?.id == tab.id ? 0 : 1)
                            .offset(y: drag?.id == tab.id && section.pair(of: tab) == nil ? drag?.offset ?? 0 : 0)
                            .zIndex(drag?.id == tab.id ? 1 : 0)
                            .simultaneousGesture(reorder(tab))
                    }
                }
                .background(alignment: .top) {
                    // Pairs not on display, as a block.
                    ForEach(section.pairs.filter { !$0.contains(section.selectedTab!) }, id: \.leading.id) { pair in
                        if let index = section.tabs.firstIndex(where: { $0 === pair.leading }) {
                            RoundedRectangle(cornerRadius: 10, style: .circular)
                                .fill(Color.overlay(0.05, light: 0.04))
                                .frame(width: TabRow.side, height: Self.height(rows: 2))
                                .offset(y: CGFloat(index) * Self.step)
                        }
                    }
                    RoundedRectangle(cornerRadius: 10, style: .circular)
                        .fill(Color.overlay(0.12, light: 0.09))
                        .frame(width: TabRow.side, height: Self.height(rows: selection.rows))
                        .offset(y: highlightY + (drag?.id == selection.id && selection.rows == 1 ? drag?.offset ?? 0 : 0))
                        .animation(Motion.highlight(distance: TabRow.side), value: selection.rows)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
                .padding(.bottom, 10)
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .onAppear {
                highlightY = CGFloat(selection.index) * Self.step
                if let id = selection.id { scroll.scrollTo(id) }
            }
            .onChange(of: selection) { old, new in
                let y = CGFloat(new.index) * Self.step
                // Only another tab's highlight travels; one whose tab moved stays with it.
                if old.id == new.id { highlightY = y } else { withAnimation(Motion.highlight(distance: y - highlightY)) { highlightY = y } }
            }
            .onChange(of: isDragging) { _, isDragging in
                // Also when the drag is cancelled, which has no end of its own.
                if !isDragging { dragging.carried = nil; drag = nil }
            }
            .onChange(of: selection.id) { _, id in if let id { scroll.scrollTo(id) } }
        }
    }

    private static func height(rows: Int) -> CGFloat { CGFloat(rows) * step - TabRow.spacing }

    /// Tabs trade places as the dragged one passes the middle of its neighbour, or of a pair. Above
    /// the list it can be dropped on a section, and on the page beside the tab on display.
    private func reorder(_ tab: BrowserTab) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                if drag?.id != tab.id {
                    drag = TabDrag(id: tab.id)
                    hover.dismiss()
                }
                let target = browser.sections.first {
                    $0 !== section && hover.frames[.section($0.number)]?.contains(value.location) == true
                }
                let side = dragging.side(at: value.location).flatMap { browser.canSplit(tab, on: $0) ? $0 : nil }
                let isOut = value.location.y < frame.minY || value.location.x > frame.maxX
                let carried = isOut ? CarriedTab(id: tab.id, location: value.location, section: target?.number, side: side) : nil
                if dragging.carried != carried { dragging.carried = carried }
                guard var current = drag, !isOut, let index = section.tabs.firstIndex(where: { $0 === tab }) else { return }
                let step = Self.step
                current.offset = value.translation.height - CGFloat(current.moved) * step
                let direction = current.offset > 0 ? 1 : -1
                if section.tabs.indices.contains(index + direction) {
                    // A pair is passed as a whole, once the tab is past its middle.
                    let span = section.pair(of: section.tabs[index + direction]) == nil ? 1 : 2
                    if abs(current.offset) > CGFloat(span) * step / 2 {
                        let moved = browser.step(tab, by: direction)
                        current.moved += direction * moved
                        current.offset -= CGFloat(direction * moved) * step
                    }
                }
                drag = current
            }
            .onEnded { _ in
                let target = dragging.carried
                dragging.carried = nil
                drag = nil
                if let side = target?.side {
                    browser.split(tab, on: side)
                } else if let section = target?.section {
                    browser.move(tab, to: browser.sections[section - 1])
                }
            }
    }

    private struct Selection: Equatable {
        let id: BrowserTab.ID?
        /// Of the first tab on display.
        let index: Int
        /// Two in a split.
        let rows: Int
    }

    private struct TabDrag {
        let id: BrowserTab.ID
        var moved = 0
        var offset: CGFloat = 0
    }
}

struct TabRow: View {
    static let side: CGFloat = 40
    static let spacing: CGFloat = 6
    static let iconSize: CGFloat = 20
    private static let crossSize: CGFloat = 8
    /// Between the edge, the icon, the cross and the other edge while the cross shows.
    private static let gap = (side - iconSize - crossSize) / 3

    @Environment(BrowserModel.self) private var browser
    let tab: BrowserTab
    let hover: TabHover

    /// On display, alone or in a split.
    private var isSelected: Bool { browser.shownTabs.contains { $0 === tab } }
    private var showsClose: Bool { hover.row == .tab(tab.id) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .circular)
        Button(action: select) {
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
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { hover.frames[.tab(tab.id)] = $0 }
        .onHover { inside in
            if inside { hover.enteredRow(.tab(tab.id)) } else { hover.leftRow(.tab(tab.id)) }
        }
        .contextMenu { TabActions(tab: tab) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tab.displayTitle)
        .accessibilityValue(browser.isSplit(tab) ? "In split view" : "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, select)
        .accessibilityAction(named: "Close Tab") { browser.close(tab) }
    }

    /// Dropping a tab on a section counts as a click too, which shouldn't lead there.
    private func select() {
        if browser.currentSection.contains(tab) { browser.select(tab) }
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

struct CloseButton: View {
    static let side: CGFloat = 16
    let crossSize: CGFloat
    /// Whether the circle shows before the pointer is on it.
    var isProminent = false
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .resizable()
                .fontWeight(.bold)
                .frame(width: crossSize, height: crossSize)
                .frame(width: isProminent ? 18 : Self.side, height: isProminent ? 18 : Self.side)
                .background(Color.overlay(strength, light: strength * 0.65), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isProminent ? Color.frameText : .frameControl)
        .onHover { isHovered = $0 }
        .help("Close Tab")
    }

    private var strength: Double { (isHovered ? 0.16 : 0) + (isProminent ? (isHovered ? 0.06 : 0.12) : 0) }
}

struct FaviconView: View {
    let tab: BrowserTab
    let size: CGFloat

    var body: some View {
        if let error = tab.loadError, error.url != nil {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: size * 0.8))
                .foregroundStyle(Color.frameText)
                .frame(width: size, height: size)
        } else {
            SiteIcon(image: tab.favicon, address: tab.displayAddress, size: size)
        }
    }
}

struct SiteIcon: View {
    let image: CGImage?
    /// Its first letter stands in for a missing icon.
    let address: String
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size / 4, style: .circular)
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit().clipShape(shape)
            } else if let letter = address.first, letter.isLetter || letter.isNumber {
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
