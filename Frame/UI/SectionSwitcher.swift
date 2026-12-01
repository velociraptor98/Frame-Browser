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
            SectionSymbol(section: browser.currentSection, side: .medium)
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
    let side: Side

    enum Side: CGFloat {
        case tiny = 20, small = 26, medium = 40, large = 48

        var symbol: CGFloat {
            switch self {
            case .tiny: 12
            case .small: 15
            case .medium: 18
            case .large: 24
            }
        }

        var radius: CGFloat {
            switch self {
            case .tiny: 6
            case .small: 7
            case .medium: 10
            case .large: 13
            }
        }
    }

    var body: some View {
        DesignSymbol(symbol: section.symbol, size: side.symbol)
            .foregroundStyle(section.tint)
            .frame(width: side.rawValue, height: side.rawValue)
            .background(section.tint.opacity(0.2), in: RoundedRectangle(cornerRadius: side.radius, style: .circular))
    }
}

/// One of the design's own symbols, in the foreground colour.
struct DesignSymbol: View {
    let symbol: SymbolShape.Symbol
    let size: CGFloat
    var isFilled = false

    var body: some View {
        let shape = SymbolShape(symbol: symbol)
        shape
            .stroke(style: StrokeStyle(lineWidth: 1.5 * size / SymbolShape.box, lineCap: .round, lineJoin: .round))
            .background { if isFilled { shape.fill() } }
            .frame(width: size, height: size)
    }
}

nonisolated struct SymbolShape: Shape {
    enum Symbol { case house, briefcase, book, leaf, bookmark }

    static let box: CGFloat = 16
    let symbol: Symbol

    func path(in rect: CGRect) -> Path {
        var path = Path()
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        switch symbol {
        case .house:
            path.addLines([
                point(3, 7.5), point(8, 3.2), point(13, 7.5), point(13, 13), point(9.6, 13),
                point(9.6, 9.8), point(6.4, 9.8), point(6.4, 13), point(3, 13),
            ])
            path.closeSubpath()
        case .briefcase:
            path.addRoundedRect(in: CGRect(x: 2.5, y: 5, width: 11, height: 8), cornerSize: CGSize(width: 1.8, height: 1.8), style: .circular)
            path.addLines([point(6, 5), point(6, 3.8), point(10, 3.8), point(10, 5)])
            path.move(to: point(2.5, 8.5))
            path.addLine(to: point(13.5, 8.5))
        case .book:
            path.move(to: point(8, 4.2))
            path.addCurve(to: point(2.8, 3.2), control1: point(6.6, 3.3), control2: point(4.6, 3))
            path.addLine(to: point(2.8, 12.4))
            path.addCurve(to: point(8, 13.4), control1: point(4.6, 12.2), control2: point(6.6, 12.5))
            path.addCurve(to: point(13.2, 12.4), control1: point(9.4, 12.5), control2: point(11.4, 12.2))
            path.addLine(to: point(13.2, 3.2))
            path.addCurve(to: point(8, 4.2), control1: point(11.4, 3), control2: point(9.4, 3.3))
            path.closeSubpath()
            path.move(to: point(8, 4.2))
            path.addLine(to: point(8, 13.4))
        case .leaf:
            path.move(to: point(3.5, 12.5))
            path.addCurve(to: point(13, 3.5), control1: point(3.5, 6.5), control2: point(7, 3.5))
            path.addCurve(to: point(4, 13), control1: point(13, 9.5), control2: point(10, 13))
            path.closeSubpath()
            path.move(to: point(3.5, 12.5))
            path.addLine(to: point(9, 7))
        case .bookmark:
            path.addLines([point(4, 2.2), point(12, 2.2), point(12, 13.8), point(8, 10.8), point(4, 13.8)])
            path.closeSubpath()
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
    var symbol: SymbolShape.Symbol { Self.symbols[number - 1] }
    var tint: Color { Self.tints[number - 1] }

    private static let symbols: [SymbolShape.Symbol] = [.house, .briefcase, .book, .leaf]
    private static let tints: [Color] = [.sectionTerracotta, .sectionGreen, .sectionBlue, .sectionYellow]
}
