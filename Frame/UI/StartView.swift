import SwiftUI

/// What an empty tab shows: its section's saved tabs.
struct StartView: View {
    @Environment(BrowserModel.self) private var browser
    let section: TabSection
    /// One side of a split, maybe: what happens here happens to this tab.
    let tab: BrowserTab
    @State private var hasArrived = Motion.isReduced

    var body: some View {
        GeometryReader { geometry in
            ScrollView(.vertical) {
                content
                    .frame(maxWidth: StartLayout.contentWidth)
                    .padding(StartLayout.contentInsets)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                    .background {
                        // Not a tap gesture, which misses clicks in a scroll view.
                        Button { browser.isEditingAddress = false; browser.select(tab) } label: { Color.clear.contentShape(.rect) }
                            .buttonStyle(.plain)
                            .focusable(false)
                            .accessibilityHidden(true)
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            .background { StartBackground(section: section, hasArrived: hasArrived, layout: StartLayout(page: geometry.size)) }
        }
        .foregroundStyle(Color.frameText)
        .environment(\.startTab, tab)
        .onAppear { hasArrived = true }
    }

    private var content: some View {
        let saved = browser.saved[section]
        return VStack(alignment: .leading, spacing: 32) {
            header(count: saved.count)
                .modifier(Rise(hasArrived: hasArrived))
            SearchField()
                .modifier(Rise(hasArrived: hasArrived, delay: 0.06))
            VStack(alignment: .leading, spacing: 14) {
                if !saved.isEmpty {
                    SavedTabsView(section: section, saved: saved)
                } else if !browser.isPrivate {
                    EmptySection(section: section)
                }
                if browser.isPrivate { privateNote.padding(.top, saved.isEmpty ? 0 : 10) }
            }
            .modifier(Rise(hasArrived: hasArrived, delay: 0.12))
        }
        .animation(Motion.ease(0.2), value: saved.map(\.id))
    }

    private func header(count: Int) -> some View {
        HStack(spacing: 14) {
            SectionSymbol(section: section, side: .large).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(section.name)
                    .font(.system(size: 30, weight: .semibold))
                    .tracking(-0.7)
                    .foregroundStyle(Color.startTitle)
                    .accessibilityAddTraits(.isHeader)
                Text(count == 0 ? "Nothing saved yet" : "\(count) saved")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.frameSecondary)
            }
        }
    }

    private var privateNote: some View {
        Label {
            Text("Frame forgets this window’s sites, cookies and sign-ins when you close it. Sites and your network can still see your visits. Tabs can’t be saved from here.")
        } icon: {
            Image(systemName: "hand.raised.fill").foregroundStyle(Color.framePrivate)
        }
        .font(.system(size: 13))
        .foregroundStyle(Color.frameSecondary)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .startSurface(radius: 14)
    }
}

/// Looks like the place to type, and any typing does go to the address, but through the toolbar's
/// own field: moving the keyboard from one field to another loses keys.
private struct SearchField: View {
    @Environment(BrowserModel.self) private var browser
    @Environment(\.startTab) private var tab

    var body: some View {
        Button {
            if let tab { browser.select(tab) }
            browser.editAddress()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium)).frame(width: 18)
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
            .frame(height: 52)
            .startSurface(radius: 26)
            .shadow(color: .startShadow, radius: 15, y: 10)
            .contentShape(.capsule(style: .circular))
        }
        .buttonStyle(.plain)
    }
}

// MARK: Saved tabs

/// How a section's start page shows its saved tabs.
private enum SavedStyle {
    case tiles, rows, cards

    /// The narrowest column, such that the design's width fits 8 or 3 of them.
    var minimumColumn: CGFloat { self == .tiles ? 82 : 200 }

    var spacing: CGFloat {
        switch self {
        case .tiles: 12
        case .rows: 10
        case .cards: 14
        }
    }

    var title: LocalizedStringKey { self == .cards ? "Saved to read" : "Saved" }
}

private extension TabSection {
    var savedStyle: SavedStyle { Self.savedStyles[number - 1] }
    private static let savedStyles: [SavedStyle] = [.tiles, .rows, .cards, .rows]
}

private struct SavedTabsView: View {
    @Environment(BrowserModel.self) private var browser
    let section: TabSection
    let saved: [SavedTab]

    var body: some View {
        let style = section.savedStyle
        HStack(alignment: .firstTextBaseline) {
            Text(style.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.startTitle)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if !browser.isPrivate {
                Text("Save a tab with ⌘D").font(.system(size: 12)).foregroundStyle(Color.frameSecondary)
            }
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: style.minimumColumn), spacing: style.spacing, alignment: .top)], spacing: style == .tiles ? 20 : style.spacing) {
            // What is new to read comes first; elsewhere things stay where they are.
            ForEach(style == .cards ? saved.reversed() : saved) { tab in
                SavedTabView(section: section, tab: tab, style: style)
            }
        }
    }
}

private struct SavedTabView: View {
    @Environment(BrowserModel.self) private var browser
    @Environment(\.startTab) private var startTab
    let section: TabSection
    let tab: SavedTab
    let style: SavedStyle
    @State private var isHovered = false

    private var host: String { tab.url.displayHost ?? "" }
    private var icon: SavedIcon? { browser.saved.icon(of: tab) }

    var body: some View {
        Button(action: open) {
            switch style {
            case .tiles: tile
            case .rows: row
            case .cards: card
            }
        }
        .buttonStyle(SavedPressStyle())
        .onHover { inside in withAnimation(Motion.hover) { isHovered = inside } }
        .help("\(tab.title)\n\(tab.url.absoluteString)")
        .contextMenu { actions }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tab.title)
        .accessibilityValue(host)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
    }

    private var tile: some View {
        VStack(spacing: 8) {
            SiteIcon(image: icon?.image, address: host, size: 34)
                .frame(width: 74, height: 74)
                .startSurface(radius: 18, isHovered: isHovered)
            Text(tab.title)
                .font(.system(size: 12))
                .foregroundStyle(Color.startTitle.opacity(0.78))
                .lineLimit(1)
                .frame(maxWidth: 92)
                .padding(.horizontal, -5) // may reach into the gaps
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }

    private var row: some View {
        HStack(spacing: 12) {
            SiteIcon(image: icon?.image, address: host, size: 24)
            VStack(alignment: .leading, spacing: 2) {
                title.lineLimit(1)
                Text(host).font(.system(size: 11)).foregroundStyle(Color.frameSecondary).lineLimit(1).truncationMode(.head)
            }
        }
        .padding(.horizontal, 15)
        .frame(maxWidth: .infinity, minHeight: 58, maxHeight: 58, alignment: .leading)
        .startSurface(radius: 12, isHovered: isHovered)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 10) {
            SiteIcon(image: icon?.image, address: host, size: 22)
                .padding(10)
                .frame(maxWidth: .infinity, minHeight: 78, maxHeight: 78, alignment: .bottomLeading)
                .background(Color.startBanner(icon), in: RoundedRectangle(cornerRadius: 9, style: .circular))
            VStack(alignment: .leading, spacing: 4) {
                title.lineSpacing(1).lineLimit(2).frame(height: 34, alignment: .topLeading)
                Text("\(host) · Saved \(tab.age())")
                    .minimumScaleFactor(0.85)
                    .truncationMode(.middle)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.frameSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 4)
        }
        .padding(EdgeInsets(top: 9, leading: 9, bottom: 13, trailing: 9))
        .startSurface(radius: 14, isHovered: isHovered)
    }

    private var title: some View {
        Text(tab.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.startTitle)
    }

    @ViewBuilder
    private var actions: some View {
        Button("Open", systemImage: "arrow.right") { openHere() }
        Button("Open in New Tab", systemImage: "plus.square.on.square") { browser.openInNewTab(tab) }
        Button("Copy Link", systemImage: "link") { tab.url.copyToPasteboard() }
        if !browser.isPrivate {
            Menu("Move to Section", systemImage: "square.grid.2x2") {
                ForEach(browser.sections.filter { $0 !== section }) { other in
                    Button(other.name) { browser.saved.move(tab, from: section, to: other) }
                }
            }
            Divider()
            Button("Remove from Saved", systemImage: "bookmark.slash") { browser.saved.remove(tab, from: section) }
        }
    }

    private func open() {
        if NSApp.currentEvent?.modifierFlags.contains(.command) == true { browser.openInNewTab(tab) } else { openHere() }
    }

    /// In this start page's tab, which may be the side of a split without the keyboard.
    private func openHere() {
        if let startTab { browser.select(startTab) }
        browser.open(.visit(tab.url))
    }
}

private struct SavedPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

extension SavedTab {
    /// How long ago it was saved, in days, weeks, months or years.
    func age(now: Date = .now, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        var ago = DateComponents()
        switch max(0, days) {
        case let days where days < 7: ago.day = -days
        case let days where days < 35: ago.weekOfMonth = -(days / 7)
        case let days where days < 365: ago.month = -min(11, max(1, days / 30))
        case let days: ago.year = -(days / 365)
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        formatter.formattingContext = .middleOfSentence
        formatter.calendar = calendar
        formatter.locale = locale
        return formatter.localizedString(from: ago)
    }
}

private struct EmptySection: View {
    let section: TabSection

    var body: some View {
        VStack(spacing: 10) {
            Text("Save tabs to keep them here").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.startTitle)
            VStack(spacing: 3) {
                Text("Hover a tab in \(section.name) and press the bookmark,")
                HStack(spacing: 4) {
                    Text("or press")
                    KeyCap("⌘", height: 20).accessibilityLabel("Command")
                    KeyCap("D", height: 20)
                    Text("on any page. Saved tabs open from this page,")
                }
                Text("so the section is ready whenever you come back.")
            }
            .font(.system(size: 13))
            .foregroundStyle(Color.frameControl)
            .accessibilityElement(children: .combine)
            HStack(spacing: 8) {
                DesignSymbol(symbol: .bookmark, size: 14)
                Text("Saved tabs appear here").font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(section.tint)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(section.tint.opacity(0.2), in: .capsule(style: .circular))
            .padding(.top, 6)
            .accessibilityHidden(true)
        }
        .padding(.vertical, 41)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
        .startSurface(radius: 18)
    }
}

extension View {
    /// What things on the start page lie on, so that they stay readable over the stroke.
    fileprivate func startSurface(radius: CGFloat, isHovered: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
        return background {
            shape.fill(.ultraThinMaterial)
            shape.fill(Color.startField)
            shape.fill(Color.overlay(isHovered ? 0.06 : 0, light: isHovered ? 0.04 : 0))
        }
        .overlay { shape.strokeBorder(Color.startBorder).allowsHitTesting(false) }
        .contentShape(shape)
    }
}

extension Color {
    /// Behind a saved tab's icon, in its colour.
    fileprivate static func startBanner(_ icon: SavedIcon?) -> Color {
        let hue = icon?.hue ?? 0, saturation = icon?.saturation ?? 0
        return Color(nsColor: NSColor(name: nil) { appearance in
            guard saturation > 0.05 else { return appearance.isDark ? NSColor(srgbRed: 0.165, green: 0.165, blue: 0.18, alpha: 1) : NSColor(white: 0.9, alpha: 1) }
            return appearance.isDark
                ? NSColor(colorSpace: .sRGB, hue: hue, saturation: 0.5 * saturation + 0.05, brightness: 0.225, alpha: 1)
                : NSColor(colorSpace: .sRGB, hue: hue, saturation: 0.16 * saturation + 0.04, brightness: 0.95, alpha: 1)
        })
    }
}

extension EnvironmentValues {
    /// The tab whose start page this is.
    @Entry fileprivate var startTab: BrowserTab?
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

// MARK: Background

/// SwiftUI holds on to the last state of a view that is gone, so the stroke is taken out of it.
@Observable
private final class StrokeHolder {
    var stroke: Stroke?

    func load(_ name: String) async {
        let loaded = await Stroke.load(name)
        if !Task.isCancelled { stroke = loaded }
    }
}

/// The section's brush stroke on paper.
private struct StartBackground: View {
    let section: TabSection
    let hasArrived: Bool
    let layout: StartLayout
    @Environment(\.colorScheme) private var scheme
    @State private var holder = StrokeHolder()

    var body: some View {
        let paper = section.paper
        ZStack {
            paper.edge
            glow(paper)
            Image(.startGrain).resizable(resizingMode: .tile)
            picture
                .frame(width: layout.stroke.width, height: layout.stroke.height)
                .scaleEffect(showsStroke ? 1 : 1.06)
                .opacity(showsStroke ? (scheme == .dark ? 0.42 : 0.5) : 0)
                .animation(Motion.stroke, value: showsStroke)
                .position(x: layout.stroke.midX, y: layout.stroke.midY)
        }
        .frame(width: layout.page.width, height: layout.page.height)
        .clipped()
        .accessibilityHidden(true)
        .task { await holder.load(paper.stroke) }
        .onDisappear { holder.stroke = nil }
    }

    private var showsStroke: Bool { hasArrived && holder.stroke != nil }

    @ViewBuilder
    private var picture: some View {
        if let stroke = holder.stroke {
            Image(decorative: stroke.image, scale: 2).resizable().interpolation(.high).transition(.identity)
        } else {
            Color.clear
        }
    }

    private func glow(_ paper: TabSection.Paper) -> some View {
        Canvas { context, size in
            context.translateBy(x: size.width * 0.5, y: size.height * 0.42)
            context.scaleBy(x: size.width * 0.75, y: size.height * 0.65)
            let stops = [Gradient.Stop(color: paper.middle, location: 0), Gradient.Stop(color: paper.edge, location: 0.72)]
            context.fill(
                Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                with: .radialGradient(Gradient(stops: stops), center: .zero, startRadius: 0, endRadius: 1))
        }
    }
}

private extension TabSection {
    struct Paper {
        /// Of its picture.
        let stroke: String
        let middle: Color
        let edge: Color
    }

    var paper: Paper { Self.papers[number - 1] }

    private static let papers = [
        Paper(stroke: "StrokePersonal", middle: .lightTerracotta, edge: .paperTerracotta),
        Paper(stroke: "StrokeWork", middle: .lightGreen, edge: .paperGreen),
        Paper(stroke: "StrokeReading", middle: .lightBlue, edge: .paperBlue),
        Paper(stroke: "StrokeSideProject", middle: .lightYellow, edge: .paperYellow),
    ]
}

/// Where things go on the start page. In the design's proportions, the stroke fills the height and
/// its top runs out of sight; in narrower windows all of it shows.
nonisolated struct StartLayout: Equatable {
    static let contentWidth: CGFloat = 740
    /// The design centres the content 20 above the middle.
    static let contentInsets = EdgeInsets(top: 24, leading: 40, bottom: 64, trailing: 40)
    /// The page in the design, inside its border, and the strokes' pictures in it.
    private static let design = CGSize(width: 1358, height: 882)
    private static let designStroke = CGRect(x: 217, y: -80.28, width: 960, height: 976)

    let page: CGSize
    let stroke: CGRect

    init(page: CGSize) {
        self.page = page
        let farthest = Self.designStroke.maxX - Self.design.width / 2
        let scale = min(page.height / Self.design.height, page.width / 2 / (farthest + 8))
        let top = (page.height - Self.design.height * scale) / 2
        stroke = CGRect(
            x: page.width / 2 + (Self.designStroke.minX - Self.design.width / 2) * scale,
            y: top + Self.designStroke.minY * scale,
            width: Self.designStroke.width * scale, height: Self.designStroke.height * scale)
    }
}
