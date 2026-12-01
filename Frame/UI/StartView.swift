import SwiftUI

/// What an empty tab shows.
struct StartView: View {
    @Environment(BrowserModel.self) private var browser
    @State private var hasArrived = Motion.isReduced

    var body: some View {
        ZStack {
            StartBackground(hasArrived: hasArrived)
                .onTapGesture { browser.isEditingAddress = false }
            VStack(spacing: 40) {
                HStack(spacing: 12) {
                    FrameLogo()
                    Text("Frame").font(.system(size: 30, weight: .semibold)).tracking(-0.6)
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
                    .frame(maxWidth: 440)
                    .modifier(Rise(hasArrived: hasArrived, delay: 0.12))
                }
            }
            .frame(maxWidth: 640)
            .padding(.horizontal, 40)
            .padding(.bottom, 60)
        }
        .foregroundStyle(Color.frameText)
        .onAppear { hasArrived = true }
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
            .floating(.framePill, radius: 27)
            .shadow(color: .black.opacity(0.3), radius: 15, y: 10)
            .contentShape(.capsule(style: .circular))
        }
        .buttonStyle(.plain)
    }
}

private struct FrameLogo: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 9, style: .circular)
            .stroke(Color.frameText, lineWidth: 2.5)
            .frame(width: 32, height: 32)
            .overlay(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 5, style: .circular)
                    .fill(Color.accentColor)
                    .frame(width: 16, height: 16)
                    .offset(x: 10, y: 10)
            }
            .frame(width: 38, height: 38)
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

/// Frames within frames, which settle one after the other, over a glow in the accent colour.
private struct StartBackground: View {
    let hasArrived: Bool
    @Environment(\.colorScheme) private var scheme

    private struct Ring: Identifiable {
        let id: Int
        let size: CGSize
        let radius: Double
        let opacity: Double
    }

    var body: some View {
        let isDark = scheme == .dark
        GeometryReader { geometry in
            let rings = Self.rings(for: geometry.size)
            ZStack {
                glow(isDark: isDark)
                ForEach(rings) { ring in
                    RoundedRectangle(cornerRadius: ring.radius, style: .circular)
                        .strokeBorder((isDark ? Color.white : .black).opacity(ring.opacity))
                        .frame(width: ring.size.width, height: ring.size.height)
                        .scaleEffect(hasArrived ? 1 : 1.06)
                        .opacity(hasArrived ? 1 : 0)
                        .animation(Motion.frame(rings.count - 1 - ring.id), value: hasArrived) // the outermost first
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
            .allowsHitTesting(false) // clipping doesn't stop the larger rings from catching clicks
        }
        .background(Color.framePage)
        .contentShape(.rect)
        .accessibilityHidden(true)
    }

    /// From the inside out, each 1.19 times the one before and a little clearer. The design has nine;
    /// larger windows get more, until they would be out of sight.
    private static func rings(for size: CGSize) -> [Ring] {
        var rings: [Ring] = []
        var frame = CGSize(width: 384, height: 246)
        var radius = 17.0, opacity = 0.042
        while (frame.width < size.width * 1.2 || frame.height < size.height * 1.2) && rings.count < 30 {
            rings.append(Ring(id: rings.count, size: frame, radius: radius, opacity: opacity))
            frame = CGSize(width: frame.width * 1.1915, height: frame.height * 1.1915)
            radius *= 1.18
            opacity = min(opacity + 0.011, 0.13)
        }
        return rings
    }

    private func glow(isDark: Bool) -> some View {
        Canvas { context, size in
            func glow(x: Double, y: Double, width: Double, height: Double, opacity: Double) {
                var context = context
                context.translateBy(x: size.width * x, y: size.height * y)
                context.scaleBy(x: size.width * width, y: size.height * height)
                context.fill(
                    Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                    with: .radialGradient(
                        Gradient(colors: [.accentColor.opacity(opacity), .accentColor.opacity(0)]),
                        center: .zero, startRadius: 0, endRadius: 0.7))
            }
            glow(x: 0.5, y: 0.38, width: 0.6, height: 0.55, opacity: isDark ? 0.28 : 0.16)
            glow(x: 0.78, y: 0.85, width: 0.4, height: 0.4, opacity: isDark ? 0.12 : 0.07)
        }
    }
}
