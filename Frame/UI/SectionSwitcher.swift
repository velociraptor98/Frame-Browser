import SwiftUI

/// The current section's symbol, and a dot for each section, at the top of the rail.
struct SectionSwitcher: View {
    @Environment(BrowserModel.self) private var browser
    let hover: TabHover
    /// The section a dragged tab would go to.
    let dropTarget: TabSection?

    private var current: TabHover.Target { .section(browser.currentSection.number) }

    var body: some View {
        VStack(spacing: 3) {
            SectionSymbol(section: browser.currentSection, side: 40)
                .onHover { inside in
                    if inside { hover.enteredRow(current) } else { hover.leftRow(current) }
                }
                .accessibilityHidden(true)
            HStack(spacing: 0) {
                ForEach(browser.sections) { section in
                    SectionDot(section: section, hover: hover, isDropTarget: section === dropTarget)
                }
            }
        }
        .animation(Motion.highlight(distance: 11), value: browser.currentSection.number)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sections")
    }
}

/// A section's symbol on a tile in its colour.
struct SectionSymbol: View {
    let section: TabSection
    let side: CGFloat

    var body: some View {
        let isSmall = side < 30
        let box: CGFloat = isSmall ? 50 / 3 : SymbolShape.box
        SymbolShape(symbol: section.symbol)
            .stroke(section.tint, style: StrokeStyle(lineWidth: 1.8 * box / SymbolShape.box, lineCap: .round, lineJoin: .round))
            .frame(width: box, height: box)
            .frame(width: side, height: side)
            .background(section.tint.opacity(0.2), in: RoundedRectangle(cornerRadius: isSmall ? 7 : 10, style: .circular))
    }
}

/// The design's own symbols.
private nonisolated struct SymbolShape: Shape {
    static let box: CGFloat = 20
    let symbol: TabSection.Symbol

    func path(in rect: CGRect) -> Path {
        var path = Path()
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        switch symbol {
        case .house:
            path.addLines([
                point(10, 4.8), point(15.6, 9.2), point(15.6, 15.6), point(11.85, 15.6), point(11.85, 12.05),
                point(8.15, 12.05), point(8.15, 15.6), point(4.4, 15.6), point(4.4, 9.2),
            ])
            path.closeSubpath()
        case .briefcase:
            path.addRoundedRect(in: CGRect(x: 3.85, y: 6.6, width: 12.3, height: 9), cornerSize: CGSize(width: 1.9, height: 1.9), style: .circular)
            path.move(to: point(3.85, 10.5))
            path.addLine(to: point(16.15, 10.5))
            path.addLines([point(7.85, 6.6), point(7.85, 5.8), point(8.5, 5.15), point(11.5, 5.15), point(12.15, 5.8), point(12.15, 6.6)])
        case .book:
            path.move(to: point(10, 5.2))
            path.addCurve(to: point(4.25, 4.4), control1: point(8.6, 4.5), control2: point(6.6, 4.4))
            path.addLine(to: point(4.25, 14.7))
            path.addCurve(to: point(10, 15.6), control1: point(6.6, 14.7), control2: point(8.6, 14.9))
            path.addCurve(to: point(15.75, 14.7), control1: point(11.4, 14.9), control2: point(13.4, 14.7))
            path.addLine(to: point(15.75, 4.4))
            path.addCurve(to: point(10, 5.2), control1: point(13.4, 4.4), control2: point(11.4, 4.5))
            path.addLine(to: point(10, 15.6))
        case .leaf:
            path.move(to: point(4.2, 15.9))
            path.addCurve(to: point(16, 4.1), control1: point(4, 8.6), control2: point(8, 4))
            path.addCurve(to: point(4.2, 15.9), control1: point(16, 12), control2: point(11.4, 16))
            path.closeSubpath()
            path.move(to: point(5, 15))
            path.addLine(to: point(11.3, 8.7))
        }
        let scale = min(rect.width, rect.height) / Self.box
        return path.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: scale, y: scale))
    }
}

private struct SectionDot: View {
    private static let size: CGFloat = 6
    private static let currentWidth: CGFloat = 14
    private static let haloSize: CGFloat = 12
    /// Between dots. Each takes half of it on either side, so that there are no gaps for the pointer.
    private static let spacing: CGFloat = 5
    private static let height: CGFloat = 22

    @Environment(BrowserModel.self) private var browser
    let section: TabSection
    let hover: TabHover
    let isDropTarget: Bool

    private var target: TabHover.Target { .section(section.number) }
    private var isCurrent: Bool { browser.currentSection === section }
    private var isLit: Bool { !isCurrent && (isDropTarget || hover.row == target || hover.shown == target) }

    var body: some View {
        Button { browser.select(section) } label: {
            Capsule(style: .circular)
                .fill(isCurrent ? section.tint : isLit ? Color.overlay(0.64, light: 0.6) : .overlay(0.3, light: 0.26))
                .frame(width: isCurrent ? Self.currentWidth : Self.size, height: Self.size)
                .background {
                    Circle().fill(Color.overlay(0.11, light: 0.09))
                        .frame(width: Self.haloSize, height: Self.haloSize)
                        .opacity(isLit ? 1 : 0)
                }
                .animation(Motion.hover, value: isLit)
                .padding(.horizontal, Self.spacing / 2)
                .frame(height: Self.height)
                .contentShape(.rect)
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

extension TabSection {
    nonisolated enum Symbol: CaseIterable { case house, briefcase, book, leaf }

    var symbol: Symbol { Symbol.allCases[number - 1] }
    var tint: Color { Self.tints[number - 1] }

    private static let tints: [Color] = [.sectionTerracotta, .sectionGreen, .sectionBlue, .sectionYellow]
}
