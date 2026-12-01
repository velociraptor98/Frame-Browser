import SwiftUI

/// The four sections, at the top of the rail.
struct SectionSwitcher: View {
    @Environment(BrowserModel.self) private var browser
    let hover: TabHover
    /// The section a dragged tab would go to.
    let dropTarget: TabSection?

    private static let columns = 2
    private static let step = SectionButton.side + SectionButton.spacing

    var body: some View {
        let sections = browser.sections
        let current = Self.origin(of: browser.currentSection)
        VStack(spacing: SectionButton.spacing) {
            ForEach(Array(stride(from: 0, to: sections.count, by: Self.columns)), id: \.self) { start in
                HStack(spacing: SectionButton.spacing) {
                    ForEach(sections[start..<min(start + Self.columns, sections.count)]) { section in
                        SectionButton(section: section, hover: hover, isDropTarget: section === dropTarget)
                    }
                }
            }
        }
        .background(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: SectionButton.radius, style: .circular)
                .fill(Color.overlay(0.12, light: 0.09))
                .frame(width: SectionButton.side, height: SectionButton.side)
                .offset(x: current.x, y: current.y)
                .animation(Motion.highlight(distance: Self.step), value: current)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sections")
    }

    private static func origin(of section: TabSection) -> CGPoint {
        let index = section.number - 1
        return CGPoint(x: CGFloat(index % columns) * step, y: CGFloat(index / columns) * step)
    }
}

private struct SectionButton: View {
    static let side: CGFloat = 20
    static let spacing: CGFloat = 4
    static let radius: CGFloat = 6

    @Environment(BrowserModel.self) private var browser
    let section: TabSection
    let hover: TabHover
    let isDropTarget: Bool

    private var target: TabHover.Target { .section(section.number) }
    private var isCurrent: Bool { browser.currentSection === section }
    private var isHovered: Bool { hover.row == target }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .circular)
        Button { browser.select(section) } label: {
            Text(String(section.number))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(isCurrent ? Color.frameText : section.hasPages ? Color.frameControl : Color.frameDisabled)
                .frame(width: Self.side, height: Self.side)
                // The current section's highlight is the switcher's, as it moves.
                .background(Color.overlay(isHovered && !isCurrent ? 0.06 : 0, light: isHovered && !isCurrent ? 0.05 : 0), in: shape)
                .overlay { shape.inset(by: -2).strokeBorder(Color.frameControl, lineWidth: 1.5).opacity(isDropTarget ? 1 : 0) }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { hover.frames[target] = $0 }
        .onHover { inside in
            if inside { hover.enteredRow(target) } else { hover.leftRow(target) }
        }
        .accessibilityLabel(section.name)
        .accessibilityValue(section.hasPages ? "Tabs: \(section.tabs.count)" : "Empty")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
