import SwiftUI

/// What an empty tab shows.
struct StartView: View {
    @Environment(BrowserModel.self) private var browser
    @State private var hasArrived = Motion.isReduced

    var body: some View {
        GeometryReader { geometry in
            let layout = StartLayout(page: geometry.size)
            StartBackground(hasArrived: hasArrived, layout: layout)
                .onTapGesture { browser.isEditingAddress = false }
            content(layout)
                .frame(width: layout.contentWidth)
                .position(x: layout.page.width / 2, y: layout.contentCenter)
        }
        .foregroundStyle(Color.frameText)
        .onAppear { hasArrived = true }
    }

    private func content(_ layout: StartLayout) -> some View {
        VStack(spacing: layout.contentSpacing) {
            HStack(spacing: 16) {
                Image(.logo)
                Text("Frame").font(.system(size: 32, weight: .semibold)).tracking(-0.8).foregroundStyle(Color.startTitle)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Frame")
            .modifier(Rise(hasArrived: hasArrived))
            searchField
                .modifier(Rise(hasArrived: hasArrived, delay: 0.06))
            if browser.isPrivate {
                Label {
                    Text("Frame forgets this window’s sites, cookies and sign-ins when you close it. Sites and your network can still see your visits.")
                } icon: {
                    Image(systemName: "hand.raised.fill").foregroundStyle(Color.framePrivate)
                }
                .font(.system(size: 13))
                .foregroundStyle(Color.frameSecondary)
                .frame(maxWidth: layout.noteWidth)
                .modifier(Rise(hasArrived: hasArrived, delay: 0.12))
            }
        }
    }

    /// Looks like the place to type, and any typing does go to the address, but through the
    /// toolbar's own field: moving the keyboard from one field to another loses keys.
    private var searchField: some View {
        Button { browser.editAddress() } label: {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium))
                Text("Search or enter address").frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 4) {
                    KeyCap("⌘")
                    KeyCap("L")
                }
                .accessibilityHidden(true)
            }
            .foregroundStyle(Color.frameSecondary)
            .font(.system(size: 16))
            .padding(.leading, 20)
            .padding(.trailing, 12)
            .frame(height: 54)
            .background {
                Capsule(style: .circular).fill(Color.startField)
                    .shadow(color: .startShadow, radius: 15, y: 10)
            }
            .overlay { Capsule(style: .circular).strokeBorder(Color.overlay(0.14, light: 0.1)) }
            .contentShape(.capsule(style: .circular))
        }
        .buttonStyle(.plain)
    }
}

private struct KeyCap: View {
    let key: String
    init(_ key: String) { self.key = key }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .circular)
        Text(key)
            .font(.system(size: 12))
            .foregroundStyle(Color.frameControl)
            .frame(width: 22, height: 22)
            .background(Color.overlay(0.08, light: 0.05), in: shape)
            .overlay { shape.strokeBorder(Color.overlay(0.1, light: 0.08)) }
    }
}

/// Fades in while moving up into place.
private struct Rise: ViewModifier {
    let hasArrived: Bool
    var delay = 0.0

    func body(content: Content) -> some View {
        content
            .scaleEffect(hasArrived ? 1 : 0.98)
            .offset(y: hasArrived ? 0 : 12)
            .opacity(hasArrived ? 1 : 0)
            .animation(Motion.rise(delay: delay), value: hasArrived)
    }
}

/// The logo's brush stroke on paper, around the search field.
private struct StartBackground: View {
    let hasArrived: Bool
    let layout: StartLayout
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let isDark = scheme == .dark
        ZStack {
            Color.startPaper
            glow
            Image(.startGrain).resizable(resizingMode: .tile)
            Image(.startStroke)
                .resizable()
                .interpolation(.high)
                .frame(width: layout.stroke.width, height: layout.stroke.height)
                .scaleEffect(hasArrived ? 1 : 1.06)
                .opacity(hasArrived ? (isDark ? 0.47 : 0.85) : 0)
                .animation(Motion.stroke, value: hasArrived)
                .position(x: layout.stroke.midX, y: layout.stroke.midY)
        }
        .frame(width: layout.page.width, height: layout.page.height)
        .clipped()
        .allowsHitTesting(false) // clipping doesn't stop the larger stroke from catching clicks
        .background(Color.startPaper)
        .contentShape(.rect)
        .accessibilityHidden(true)
    }

    private var glow: some View {
        Canvas { context, size in
            context.translateBy(x: size.width * 0.5, y: size.height * 0.424)
            context.scaleBy(x: size.width * 0.357 * 2.5, y: size.height * 0.309 * 2.5)
            // A bell curve, which is what the design's comes out as.
            let stops = stride(from: 0, through: 1, by: 0.1).map { distance in
                Gradient.Stop(color: .startGlow.opacity(exp(-pow(distance * 2.5, 2))), location: distance)
            }
            context.fill(
                Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                with: .radialGradient(Gradient(stops: stops), center: .zero, startRadius: 0, endRadius: 1))
        }
    }
}

/// Where things go on the start page. In the design's proportions, the stroke fills the height and
/// its top runs out of sight; in narrower windows all of it shows.
nonisolated struct StartLayout: Equatable {
    /// The page in the design, and the stroke's picture in it.
    private static let design = CGSize(width: 1360, height: 884)
    private static let designStroke = CGRect(x: 260, y: -42.5, width: 895, height: 911)
    /// The middle of the stroke's opening, where the design centres the content.
    private static let designCenter: CGFloat = 410
    private static let searchWidth: CGFloat = 640

    let page: CGSize
    let stroke: CGRect
    let contentCenter: CGFloat
    let contentWidth: CGFloat
    /// Text has to stay clear of the stroke; the search field may cover it.
    let noteWidth: CGFloat
    let contentSpacing: CGFloat

    init(page: CGSize) {
        self.page = page
        let farthest = Self.designStroke.maxX - Self.design.width / 2
        let scale = min(page.height / Self.design.height, page.width / 2 / (farthest + 8))
        let top = (page.height - Self.design.height * scale) / 2
        stroke = CGRect(
            x: page.width / 2 + (Self.designStroke.minX - Self.design.width / 2) * scale,
            y: top + Self.designStroke.minY * scale,
            width: Self.designStroke.width * scale, height: Self.designStroke.height * scale)
        contentCenter = top + Self.designCenter * scale
        // Within the opening, as long as there is room to type.
        contentWidth = min(Self.searchWidth * min(1, max(scale, 0.65)), max(0, page.width - 80))
        noteWidth = min(440, 600 * scale)
        contentSpacing = scale < 0.65 ? 20 : 40
    }
}
