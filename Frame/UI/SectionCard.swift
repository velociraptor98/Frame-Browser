import AppKit
import SwiftUI

/// A section's tabs, in the card beside its button. Opened by the pointer, or with ⇧⌘\ for the keyboard.
struct SectionCard: View {
    @Environment(BrowserModel.self) private var browser
    let section: TabSection
    let hover: TabHover
    let arrowY: CGFloat
    /// How tall the card may get.
    let available: CGFloat

    private static let header: CGFloat = 38
    private static let padding: CGFloat = 6
    private static let listInset: CGFloat = 4

    private var tabs: [BrowserTab] { Self.tabs(in: section) }

    /// A start page on its own isn't worth listing: the row for a new tab leads there.
    private static func tabs(in section: TabSection) -> [BrowserTab] { section.hasPages ? section.tabs : [] }

    static func firstHighlight(in section: TabSection) -> Int {
        tabs(in: section).firstIndex { $0 === section.selectedTab } ?? 0
    }

    var body: some View {
        let tabs = tabs
        VStack(spacing: 0) {
            HStack {
                Text(section.name).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("⌘\(section.number)").font(.system(size: 11)).foregroundStyle(Color.frameSecondary).accessibilityHidden(true)
            }
            .padding(.horizontal, 9)
            .frame(height: Self.header)
            if !tabs.isEmpty { list(tabs) }
            SectionRow(isHighlighted: hover.highlight == tabs.count) { open(tabs.count) } label: {
                Image(systemName: "plus").font(.system(size: 13, weight: .medium)).frame(width: RowMetrics.iconSize)
                Text("New Tab")
            }
        }
        .padding([.horizontal, .bottom], Self.padding)
        .frame(width: 300)
        .background(CardEvents { handle($0, isInside: $1) })
        .popoverCard(arrowY: arrowY)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(section.name)
    }

    private func list(_ tabs: [BrowserTab]) -> some View {
        let room = available - Self.header - RowMetrics.height - Self.padding
        let selected = tabs.firstIndex { $0 === section.selectedTab } ?? 0
        return ScrollViewReader { scroll in
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                        SectionRow(
                            isSelected: tab === section.selectedTab, isHighlighted: hover.highlight == index,
                            close: { browser.close(tab) }
                        ) { open(index) } label: {
                            FaviconView(tab: tab, size: RowMetrics.iconSize)
                            Text(tab.displayTitle)
                        }
                        .accessibilityAddTraits(tab === section.selectedTab ? .isSelected : [])
                    }
                }
                .padding(.bottom, Self.listInset)
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: max(RowMetrics.height, min(CGFloat(tabs.count) * RowMetrics.height + Self.listInset, room)))
            .clipped() // macOS lets it scroll on under the title bar, and so over the header
            .contentShape(.rect)
            // Not `scrollTo`, which misses while the card is still growing.
            .defaultScrollAnchor(UnitPoint(x: 0.5, y: tabs.count > 1 ? CGFloat(selected) / CGFloat(tabs.count - 1) : 0), for: .initialOffset)
            .onChange(of: hover.highlight) { _, index in
                if let index, tabs.indices.contains(index) { scroll.scrollTo(tabs[index].id, anchor: .center) }
            }
        }
    }

    /// - Parameter index: a tab's, or the one after for a new tab.
    private func open(_ index: Int) {
        let tabs = tabs
        hover.dismiss()
        if tabs.indices.contains(index) { browser.select(tabs[index]) } else { browser.newTab(in: section) }
    }

    /// While the keyboard is in charge. The focus stays where it is.
    private func handle(_ event: NSEvent, isInside: Bool) -> Bool {
        guard let highlight = hover.highlight else { return false }
        guard event.type == .keyDown else {
            if !isInside { hover.dismiss() }
            return false
        }
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return false }
        let rows = tabs.count + 1
        switch event.specialKey {
        case .downArrow: hover.highlight = (highlight + 1) % rows
        case .upArrow: hover.highlight = (highlight + rows - 1) % rows
        case .rightArrow: show(offset: 1)
        case .leftArrow: show(offset: -1)
        case .carriageReturn, .enter: open(min(highlight, rows - 1))
        default:
            hover.dismiss()
            return event.keyCode == 53 // Escape; anything else is meant for the page
        }
        return true
    }

    private func show(offset: Int) {
        let sections = browser.sections
        let next = sections[(section.number - 1 + offset + sections.count) % sections.count]
        hover.show(next, highlight: Self.firstHighlight(in: next))
    }
}

private enum RowMetrics {
    static let height: CGFloat = 36
    static let iconSize: CGFloat = 18
}

private struct SectionRow<Label: View>: View {
    var isSelected = false
    let isHighlighted: Bool
    var close: (() -> Void)?
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .circular)
        let strength = isHighlighted ? 0.16 : isHovered ? 0.1 : isSelected ? 0.07 : 0
        Button(action: action) {
            HStack(spacing: 10) { label }
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 9)
                .padding(.trailing, showsClose ? 34 : 9)
                .frame(height: RowMetrics.height)
                .background(Color.overlay(strength, light: strength * 0.7), in: shape)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if showsClose, let close { CloseButton(crossSize: 8, action: close).padding(.trailing, 9) }
        }
        .onHover { isHovered = $0 }
    }

    private var showsClose: Bool { isHovered && close != nil }
}

/// Reports keys and clicks in the card's window before anything else gets them.
private struct CardEvents: NSViewRepresentable {
    /// Gets whether the pointer is on the card, and returns whether it took care of the event.
    let handle: (NSEvent, Bool) -> Bool

    func makeNSView(context: Context) -> EventView { EventView() }
    func updateNSView(_ view: EventView, context: Context) { view.handle = handle }

    final class EventView: NSView {
        var handle: (NSEvent, Bool) -> Bool = { _, _ in false }
        private var monitor: Any?

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self, let window, event.window === window else { return event }
                return handle(event, bounds.contains(convert(event.locationInWindow, from: nil))) ? nil : event
            }
        }
    }
}
