import AppKit
import Observation
import SwiftUI

/// Decides which card is showing: a tab's or a section's. The card waits briefly before opening,
/// switches at once between buttons, and lingers long enough to move the pointer onto it.
@Observable
final class TabHover {
    enum Target: Hashable {
        case tab(BrowserTab.ID)
        case section(Int)
        case downloads
    }

    /// Whose card is showing.
    private(set) var shown: Target?
    /// What in the rail is under the pointer, close button included.
    private(set) var row: Target?
    var frames: [Target: CGRect] = [:]
    /// The row of a section's card that the keyboard is on; `nil` while the pointer is in charge.
    var highlight: Int?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var rowExit: Task<Void, Never>?

    func enteredRow(_ target: Target) {
        rowExit?.cancel()
        if row != target { row = target }
        entered(target)
    }

    /// Deferred, because the pointer may have moved between the row and its close button.
    func leftRow(_ target: Target) {
        guard row == target else { return }
        rowExit?.cancel()
        rowExit = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(30))
            guard let self, !Task.isCancelled else { return }
            row = nil
        }
        left()
    }

    private func entered(_ target: Target) {
        if shown != nil {
            pending?.cancel()
            highlight = nil
            shown = target
        } else {
            schedule(after: .milliseconds(500)) { $0.shown = target }
        }
    }

    func enteredCard() { pending?.cancel() }

    func left() {
        guard highlight == nil else { return } // the keyboard's card stays
        schedule(after: .milliseconds(220)) { $0.shown = nil }
    }

    func dismiss() {
        pending?.cancel()
        shown = nil
        highlight = nil
    }

    /// Opens a tab's card for a moment, or until the pointer has been on it.
    func show(_ tab: BrowserTab, for duration: Duration) { show(.tab(tab.id), for: duration) }

    /// Opens a card for a moment, or until the pointer has been on it.
    func show(_ target: Target, for duration: Duration) {
        dismiss()
        shown = target
        schedule(after: duration) { $0.shown = nil }
    }

    /// Opens a card at once, or closes it: for a click rather than the pointer passing by.
    func toggle(_ target: Target) {
        if shown == target { dismiss() } else { pending?.cancel(); highlight = nil; shown = target }
    }

    /// Opens a section's card for the keyboard.
    func show(_ section: TabSection, highlight: Int) {
        pending?.cancel()
        shown = .section(section.number)
        self.highlight = highlight
    }

    /// Called when tabs change rather than when rows disappear, as a row may come and go.
    func keepOnly(_ open: [BrowserTab.ID]) {
        let open = Set(open)
        func isGone(_ target: Target?) -> Bool {
            if case .tab(let id) = target { !open.contains(id) } else { false }
        }
        frames = frames.filter { !isGone($0.key) }
        if isGone(row) { row = nil }
        if isGone(shown) { dismiss() }
    }

    private func schedule(after delay: Duration, _ change: @escaping (TabHover) -> Void) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled else { return }
            change(self)
        }
    }
}

/// Puts a card beside its button in the rail, with the arrow level with the button even where the
/// card has to move to stay inside the window.
struct HoverPopover<Card: View>: View {
    let hover: TabHover
    /// The button and the window, in the same coordinates.
    let button: CGRect
    let available: CGFloat
    /// Arrow below the card's top edge, unless the card has to move.
    var arrowOffset: CGFloat = 29
    /// Gets where the arrow goes, and how tall the card may be.
    @ViewBuilder let card: (_ arrowY: CGFloat, _ maxHeight: CGFloat) -> Card
    @State private var height: CGFloat = 0
    @State private var isShown = false

    var body: some View {
        let margin: CGFloat = 8
        /// Between the rail and the card.
        let railGap: CGFloat = 10
        let top = max(margin, min(button.midY - arrowOffset, available - height - margin))
        card(button.midY - top, available - 2 * margin)
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .scaleEffect(
                isShown || Motion.isReduced ? 1 : 0.88,
                anchor: UnitPoint(x: 0, y: height > 0 ? (button.midY - top) / height : 0.4))
            .opacity(isShown || Motion.isReduced ? 1 : 0)
            .onAppear { withAnimation(Motion.previewIn) { isShown = true } }
            // A transparent strip, so the pointer can cross from the button without closing the card.
            .padding(.leading, Metrics.gap + Metrics.railWidth + railGap - PopoverShape.arrow - button.maxX)
            .contentShape(.rect)
            .onHover { inside in
                if inside { hover.enteredCard() } else { hover.left() }
            }
            .offset(x: button.maxX, y: top)
    }
}

struct TabHoverCard: View {
    @Environment(BrowserModel.self) private var browser
    let tab: BrowserTab
    let arrowY: CGFloat

    var body: some View {
        let section = browser.section(of: tab)
        let isSaved = browser.isSaved(tab)
        VStack(spacing: 10) {
            header
            if let section, isSaved { savedNote(section).transition(.opacity) }
        }
        .padding(EdgeInsets(top: 12, leading: 12.5, bottom: 12, trailing: 12.5))
        .frame(width: 300)
        .popoverCard(arrowY: arrowY)
        .animation(Motion.ease(0.15), value: isSaved)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tab details")
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(tab.displayTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .lineSpacing(1)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if !tab.displayAddress.isEmpty {
                    HStack(spacing: 5) {
                        SecurityIcon(security: tab.security)
                        Text(tab.displayAddress).truncationMode(.head).foregroundStyle(Color.frameSecondary)
                    }
                    .font(.system(size: 11))
                    .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 2, leading: 2.5, bottom: 0, trailing: 2))
            if tab.url != nil { ConfirmingButton("Copy Link", "link", action: tab.copyLink).id(tab.id) }
            if browser.canSave(tab) { SaveButton(tab: tab) }
        }
    }

    private func savedNote(_ section: TabSection) -> some View {
        VStack(spacing: 8) {
            Rectangle().fill(Color.overlay(0.12, light: 0.1)).frame(height: 1)
            HStack(spacing: 8) {
                SectionSymbol(section: section, side: .tiny).accessibilityHidden(true)
                Text("Saved to \(section.name)").foregroundStyle(Color.frameControl).layoutPriority(1)
                Spacer(minLength: 0)
                Text("Shown on its start page").foregroundStyle(Color.frameSecondary).minimumScaleFactor(0.85)
            }
            .font(.system(size: 12))
            .lineLimit(1)
            .padding(.horizontal, 4)
        }
    }
}

/// Keeps the tab's page in its section, or stops keeping it.
private struct SaveButton: View {
    @Environment(BrowserModel.self) private var browser
    let tab: BrowserTab
    @State private var isHovered = false

    var body: some View {
        let section = browser.section(of: tab) ?? browser.currentSection
        let isSaved = browser.isSaved(tab)
        Button { browser.toggleSaved(tab) } label: {
            DesignSymbol(symbol: .bookmark, size: 14, isFilled: isSaved)
                .foregroundStyle(isSaved ? section.tint : .frameText)
                .frame(width: 28, height: 28)
                .background {
                    Circle().fill(isSaved ? section.tint.opacity(isHovered ? 0.3 : 0.2) : .overlay(isHovered ? 0.18 : 0.1, light: isHovered ? 0.12 : 0.06))
                }
                .contentShape(.circle)
        }
        .buttonStyle(CardPressStyle())
        .onHover { inside in withAnimation(Motion.hover) { isHovered = inside } }
        .help(isSaved ? "Remove from \(section.name)" : "Save to \(section.name) (⌘D)")
        .accessibilityLabel(isSaved ? "Saved to \(section.name). Remove from saved" : "Save to \(section.name)")
    }
}

private struct CardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

extension View {
    /// The surface of a card, with its arrow.
    func popoverCard(arrowY: CGFloat) -> some View {
        padding(.leading, PopoverShape.arrow)
            .foregroundStyle(Color.frameText)
            .background {
                let shape = PopoverShape(arrowY: arrowY)
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(Color.framePopover)
                    shape.stroke(Color.overlay(0.16, light: 0.12), lineWidth: 1)
                }
                .compositingGroup()
                .shadow(color: .black.opacity(0.4), radius: 0.5)
                .shadow(color: .black.opacity(0.4), radius: 24, y: 16)
            }
    }
}

/// Round button that answers with a checkmark.
private struct ConfirmingButton: View {
    let name: LocalizedStringKey
    let symbol: String
    let action: () -> Void
    @State private var isHovered = false
    @State private var isConfirming = false
    @State private var confirmation: Task<Void, Never>?

    init(_ name: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void) {
        self.name = name
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: confirm) {
            ZStack {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .scaleEffect(isConfirming ? 0.5 : 1)
                    .opacity(isConfirming ? 0 : 1)
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.frameConfirm)
                    .scaleEffect(isConfirming ? 1 : 0.4)
                    .opacity(isConfirming ? 1 : 0)
            }
            .frame(width: 28, height: 28)
            .background {
                Circle().fill(Color.overlay(isHovered ? 0.18 : 0.1, light: isHovered ? 0.12 : 0.06)).opacity(isConfirming ? 0 : 1)
                Circle().fill(Color.frameConfirm.opacity(0.22)).opacity(isConfirming ? 1 : 0)
            }
            .contentShape(.circle)
        }
        .buttonStyle(CardPressStyle())
        .onHover { inside in withAnimation(Motion.hover) { isHovered = inside } }
        .help(name)
        .accessibilityLabel(name)
        .onDisappear { confirmation?.cancel() }
    }

    private func confirm() {
        action()
        withAnimation(Motion.confirm) { isConfirming = true }
        confirmation?.cancel()
        confirmation = Task {
            try? await Task.sleep(for: Motion.confirmationTime)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.revert) { isConfirming = false }
        }
    }
}

/// A rounded rectangle with an arrow on its left, pointing at a button in the rail.
nonisolated struct PopoverShape: Shape {
    /// How far the arrow sticks out.
    static let arrow: CGFloat = 8
    private static let radius: CGFloat = 16
    private static let side: CGFloat = 12

    /// Middle of the arrow, from the top.
    var arrowY: CGFloat

    func path(in rect: CGRect) -> Path {
        let body = CGRect(
            x: rect.minX + Self.arrow, y: rect.minY, width: max(0, rect.width - Self.arrow), height: rect.height)
        let halfHeight = Self.side * 0.5.squareRoot()
        // Clear of the rounded corners.
        let lowest = max(rect.height / 2, rect.height - Self.radius - halfHeight)
        let y = rect.minY + min(max(arrowY, min(Self.radius + halfHeight, rect.height / 2)), lowest)
        let square = CGRect(x: -Self.side / 2, y: -Self.side / 2, width: Self.side, height: Self.side)
        let arrow = Path(roundedRect: square, cornerRadius: 2, style: .circular)
            .applying(CGAffineTransform(translationX: body.minX, y: y).rotated(by: .pi / 4))
        return Path(roundedRect: body, cornerRadius: Self.radius, style: .circular).union(arrow)
    }
}

/// Context menu of a tab icon.
struct TabActions: View {
    @Environment(BrowserModel.self) private var browser
    let tab: BrowserTab

    var body: some View {
        Button("Reload", systemImage: "arrow.clockwise", action: tab.reload).disabled(tab.isEmpty)
        Button("Copy Link", systemImage: "link", action: tab.copyLink).disabled(tab.url == nil)
        Button("Duplicate Tab", systemImage: "plus.square.on.square") { browser.duplicate(tab) }.disabled(tab.url == nil)
        if browser.canSave(tab), let section = browser.section(of: tab) {
            Button(
                browser.isSaved(tab) ? "Remove from Saved" : "Save to \(section.name)",
                systemImage: browser.isSaved(tab) ? "bookmark.slash" : "bookmark"
            ) { browser.toggleSaved(tab) }
        }
        if browser.isSplit(tab) {
            Button("Exit Split View", systemImage: "rectangle") { browser.separate(tab) }
        }
        Menu("Move to Section", systemImage: "square.grid.2x2") {
            ForEach(browser.sections.filter { !$0.contains(tab) }) { section in
                Button(section.name) { browser.move(tab, to: section) }
            }
        }
        Divider()
        Button("Close Tab", systemImage: "xmark") { browser.close(tab) }
        Button("Close Other Tabs", systemImage: "rectangle.stack.badge.minus") { browser.closeOthers(than: tab) }
            .disabled(browser.tabs.count < 2)
    }
}

extension BrowserTab {
    func copyLink() {
        url?.copyToPasteboard()
    }
}

extension URL {
    func copyToPasteboard() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(absoluteString, forType: .string)
    }
}
