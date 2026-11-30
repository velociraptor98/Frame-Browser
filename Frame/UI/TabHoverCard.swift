import AppKit
import Observation
import SwiftUI

/// Decides which tab's card is showing. The card waits briefly before opening, switches at once
/// between icons, and lingers long enough to move the pointer onto it.
@Observable
final class TabHover {
    private(set) var tabID: BrowserTab.ID?
    /// The row under the pointer, close button included.
    private(set) var rowID: BrowserTab.ID?
    var frames: [BrowserTab.ID: CGRect] = [:]
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var rowExit: Task<Void, Never>?

    func enteredRow(_ id: BrowserTab.ID) {
        rowExit?.cancel()
        if rowID != id { rowID = id }
        entered(id)
    }

    /// Deferred, because the pointer may have moved between the row and its close button.
    func leftRow(_ id: BrowserTab.ID) {
        guard rowID == id else { return }
        rowExit?.cancel()
        rowExit = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(30))
            guard let self, !Task.isCancelled else { return }
            rowID = nil
        }
        left()
    }

    private func entered(_ id: BrowserTab.ID) {
        if tabID != nil {
            pending?.cancel()
            tabID = id
        } else {
            schedule(after: .milliseconds(500)) { $0.tabID = id }
        }
    }

    func enteredCard() { pending?.cancel() }

    func left() { schedule(after: .milliseconds(220)) { $0.tabID = nil } }

    func dismiss() {
        pending?.cancel()
        tabID = nil
    }

    /// Called when tabs change rather than when rows disappear: the list also drops and re-creates
    /// the rows of open tabs, and wouldn't report their positions again.
    func keepOnly(_ open: [BrowserTab.ID]) {
        let open = Set(open)
        frames = frames.filter { open.contains($0.key) }
        if let rowID, !open.contains(rowID) { self.rowID = nil }
        if let tabID, !open.contains(tabID) { dismiss() }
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

/// Puts a tab's card beside its icon, with the arrow level with the icon even where the card has to
/// move to stay inside the window.
struct TabHoverPopover: View {
    /// Arrow below the card's top edge, unless the card had to move.
    private static let arrowY: CGFloat = 29
    private static let margin: CGFloat = 8
    /// Between the rail and the card.
    private static let railGap: CGFloat = 10

    let tab: BrowserTab
    let hover: TabHover
    /// The tab's icon and the window, in the same coordinates.
    let icon: CGRect
    let available: CGFloat
    @State private var height: CGFloat = 0
    @State private var isShown = false

    var body: some View {
        let top = max(Self.margin, min(icon.midY - Self.arrowY, available - height - Self.margin))
        TabHoverCard(tab: tab, arrowY: icon.midY - top)
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .scaleEffect(
                isShown || Motion.isReduced ? 1 : 0.88,
                anchor: UnitPoint(x: 0, y: height > 0 ? (icon.midY - top) / height : 0.4))
            .opacity(isShown || Motion.isReduced ? 1 : 0)
            .onAppear { withAnimation(Motion.previewIn) { isShown = true } }
            // A transparent strip, so the pointer can cross from the icon without closing the card.
            .padding(.leading, Metrics.gap + Metrics.railWidth + Self.railGap - PopoverShape.arrow - icon.maxX)
            .contentShape(.rect)
            .onHover { inside in
                if inside { hover.enteredCard() } else { hover.left() }
            }
            .offset(x: icon.maxX, y: top)
    }
}

private struct TabHoverCard: View {
    let tab: BrowserTab
    let arrowY: CGFloat

    var body: some View {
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
            if tab.url != nil { ConfirmingButton("Copy Link", "link", action: tab.copyLink).id(tab.id) }
        }
        .padding(EdgeInsets(top: 14, leading: 15, bottom: 12, trailing: 12.5))
        .frame(width: 300)
        .padding(.leading, PopoverShape.arrow)
        .foregroundStyle(Color.frameText)
        .background {
            let shape = PopoverShape(arrowY: arrowY)
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(Color.framePopover)
                shape.stroke(Color.overlay(0.16, light: 0.12), lineWidth: 0.5)
            }
            .compositingGroup()
            .shadow(color: .black.opacity(0.4), radius: 0.5)
            .shadow(color: .black.opacity(0.4), radius: 24, y: 16)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tab details")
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
        .buttonStyle(PressStyle())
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

    private struct PressStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.88 : 1)
                .animation(Motion.press, value: configuration.isPressed)
        }
    }
}

/// A rounded rectangle with an arrow on its left, pointing at a tab.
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
        Divider()
        Button("Close Tab", systemImage: "xmark") { browser.close(tab) }
        Button("Close Other Tabs", systemImage: "rectangle.stack.badge.minus") { browser.closeOthers(than: tab) }
            .disabled(browser.tabs.count < 2)
    }
}

extension BrowserTab {
    func copyLink() {
        guard let url else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }
}
