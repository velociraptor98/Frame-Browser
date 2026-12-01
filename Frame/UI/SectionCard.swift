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

    /// The header and its line, and the row for a new tab with its line.
    private static let header: CGFloat = 50
    private static let newTab: CGFloat = 36
    private static let bottom: CGFloat = 9
    private static let footer: CGFloat = 37
    private static let listPadding: CGFloat = 6

    private var tabs: [BrowserTab] { Self.tabs(in: section) }
    private var isKeyboard: Bool { hover.highlight != nil }

    /// A start page on its own isn't worth listing: the row for a new tab leads there.
    private static func tabs(in section: TabSection) -> [BrowserTab] { section.hasPages ? section.tabs : [] }

    static func firstHighlight(in section: TabSection) -> Int {
        tabs(in: section).firstIndex { $0 === section.selectedTab } ?? 0
    }

    var body: some View {
        let tabs = tabs
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                SectionSymbol(section: section, side: .small).accessibilityHidden(true)
                Text(section.name).font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity, alignment: .leading)
                KeyCaps("⌘", String(section.number))
            }
            .padding(EdgeInsets(top: 13, leading: 11, bottom: 10, trailing: 11))
            line
            if tabs.isEmpty {
                emptyNote
                line
                emptyNewTabButton.padding(.horizontal, 7).padding(.top, 6)
            } else {
                list(tabs)
                line
                newTabRow(tabs.count).padding(.horizontal, 7).padding(.top, 5)
            }
            if isKeyboard { keys } else { Color.clear.frame(height: Self.bottom) }
        }
        .frame(width: 300)
        .background(CardEvents { handle($0, isInside: $1) })
        .popoverCard(arrowY: arrowY)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(section.name)
    }

    private var line: some View {
        Rectangle().fill(Color.overlay(0.12, light: 0.1)).frame(height: 1).padding(.horizontal, 11)
    }

    private func list(_ tabs: [BrowserTab]) -> some View {
        let room = available - Self.header - Self.newTab - (isKeyboard ? Self.footer : Self.bottom)
        let height = CGFloat(tabs.count) * (SectionRowSize.height + SectionRowSize.spacing) - SectionRowSize.spacing + 2 * Self.listPadding
        let selected = tabs.firstIndex { $0 === section.selectedTab } ?? 0
        return ScrollViewReader { scroll in
            ScrollView(.vertical) {
                VStack(spacing: SectionRowSize.spacing) {
                    ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                        let isCurrent = tab === section.selectedTab
                        SectionRow(
                            isHighlighted: hover.highlight == index, marker: isCurrent ? section.tint : nil,
                            close: { browser.close(tab) }
                        ) { open(index) } label: {
                            FaviconView(tab: tab, size: 16)
                            Text(tab.displayTitle).fontWeight(isCurrent ? .semibold : .regular)
                        }
                        .accessibilityAddTraits(isCurrent ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, Self.listPadding)
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: max(SectionRowSize.height, min(height, room)))
            .clipped() // macOS lets it scroll on under the title bar, and so over the header
            .contentShape(.rect)
            // Not `scrollTo`, which misses while the card is still growing.
            .defaultScrollAnchor(UnitPoint(x: 0.5, y: tabs.count > 1 ? CGFloat(selected) / CGFloat(tabs.count - 1) : 0), for: .initialOffset)
            .onChange(of: hover.highlight) { _, index in
                if let index, tabs.indices.contains(index) { scroll.scrollTo(tabs[index].id, anchor: .center) }
            }
        }
    }

    private func newTabRow(_ index: Int) -> some View {
        SectionRow(isHighlighted: hover.highlight == index, isQuiet: true, action: { open(index) }) {
            Image(systemName: "plus").font(.system(size: 12, weight: .medium)).frame(width: 14)
            Text("New Tab in \(section.name)").frame(maxWidth: .infinity, alignment: .leading)
            KeyCaps("⌘", "T")
        }
    }

    private var emptyNote: some View {
        VStack(spacing: 0) {
            SectionSymbol(section: section, side: .medium).padding(.bottom, 12).accessibilityHidden(true)
            Text("No tabs in \(section.name)").font(.system(size: 13, weight: .semibold)).padding(.bottom, 7)
            Text("Open a new tab here, or drag a tab\nonto this section’s dot.")
                .font(.system(size: 12))
                .lineSpacing(1.5)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.frameSecondary)
        }
        .padding(.top, 24)
        .frame(height: 153, alignment: .top)
    }

    private var emptyNewTabButton: some View {
        SectionRow(isHighlighted: hover.highlight == 0, isButton: true, action: { open(0) }) {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 12, weight: .medium))
                Text("New Tab").fontWeight(.medium)
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// What the keyboard does while it is in charge.
    private var keys: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.overlay(0.1, light: 0.08)).frame(height: 1).padding(.horizontal, 7)
            HStack(spacing: 15) {
                Text("↑↓ Select")
                HStack(spacing: 3) {
                    Image(systemName: "return").font(.system(size: 9))
                    Text("Open")
                }
                Text("⌘W Close")
                Text("⌘1–\(TabSection.count) Section")
            }
            .font(.system(size: 11))
            .foregroundStyle(Color.frameSecondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 13)
            .frame(height: 30)
        }
        .padding(.top, 6)
        .accessibilityHidden(true)
    }

    /// - Parameter index: a tab's, or the one after for a new tab.
    private func open(_ index: Int) {
        let tabs = tabs
        hover.dismiss()
        if tabs.indices.contains(index) { browser.select(tabs[index]) } else { browser.newTab(in: section) }
    }

    /// The focus stays where it is. While the pointer is in charge, only ⌘T concerns the card.
    private func handle(_ event: NSEvent, isInside: Bool) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.type == .keyDown ? event.charactersIgnoringModifiers?.lowercased() : nil
        if modifiers == .command, key == "t" {
            open(tabs.count)
            return true
        }
        guard let highlight = hover.highlight else { return false }
        guard event.type == .keyDown else {
            if !isInside { hover.dismiss() }
            return false
        }
        if modifiers.contains(.command) { return handleCommand(key, modifiers, highlight) }
        guard modifiers.isDisjoint(with: [.option, .control]) else { return false }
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

    private func handleCommand(_ key: String?, _ modifiers: NSEvent.ModifierFlags, _ highlight: Int) -> Bool {
        if modifiers == .command, key == "w" {
            let tabs = tabs
            guard tabs.indices.contains(highlight) else { return true }
            browser.close(tabs[highlight])
            hover.highlight = min(highlight, max(0, self.tabs.count - 1))
            return true
        }
        if modifiers == .command, let number = key.flatMap({ Int($0) }), (1...TabSection.count).contains(number) {
            let next = browser.sections[number - 1]
            hover.show(next, highlight: Self.firstHighlight(in: next)) // first, so that the card stays
            browser.select(next)
            return true
        }
        // Closes the card, as does the shortcut that opened it.
        let isOwn = modifiers == [.command, .shift] && (key == "|" || key == "\\")
        hover.dismiss()
        return isOwn
    }

    private func show(offset: Int) {
        let sections = browser.sections
        let next = sections[(section.number - 1 + offset + sections.count) % sections.count]
        hover.show(next, highlight: Self.firstHighlight(in: next))
    }
}

private enum SectionRowSize {
    static let height: CGFloat = 30
    static let spacing: CGFloat = 1
}

private struct SectionRow<Label: View>: View {
    let isHighlighted: Bool
    /// Marks the section's current tab.
    var marker: Color?
    var isQuiet = false
    /// Always filled, and round at the ends.
    var isButton = false
    var close: (() -> Void)?
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isButton ? SectionRowSize.height / 2 : 8, style: .circular)
        let strength = isButton ? (isHovered ? 0.18 : 0.12) : isHovered ? 0.1 : 0
        Button(action: action) {
            HStack(spacing: 10) { label }
                .font(.system(size: 13))
                .foregroundStyle(isHighlighted ? .white : isQuiet ? Color.frameControl : .frameText)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 8)
                .padding(.trailing, showsClose || marker != nil ? 34 : 8)
                .frame(height: SectionRowSize.height)
                .background(isHighlighted ? Color.accentColor : .overlay(strength, light: strength * 0.7), in: shape)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if showsClose, let close {
                CloseButton(crossSize: 7, isProminent: true, action: close).padding(.trailing, 8)
            } else if let marker {
                Circle().fill(isHighlighted ? .white : marker).frame(width: 6, height: 6).padding(.trailing, 12)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onHover { isHovered = $0 }
    }

    private var showsClose: Bool { isHovered && close != nil }
}

private struct KeyCaps: View {
    let keys: [String]
    init(_ keys: String...) { self.keys = keys }

    var body: some View {
        HStack(spacing: 3) { ForEach(keys, id: \.self) { KeyCap($0, isSmall: true) } }.accessibilityHidden(true)
    }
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
