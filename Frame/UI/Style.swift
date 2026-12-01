import AppKit
import SwiftUI

/// Sizes from the designs in `Design`.
nonisolated enum Metrics {
    /// Around and between the rail and the page.
    static let gap: CGFloat = 8
    static let railWidth: CGFloat = 56
    static let railRadius: CGFloat = 14
    static let pageRadius: CGFloat = 12
    /// Left edge of the page in the window.
    static let pageX = gap + railWidth + gap

    /// The toolbar floats this far inside the page.
    static let toolbarInset: CGFloat = 10
    /// At the sides it stays clear of a permanent scroll bar, which is 17 wide.
    static let toolbarSideInset: CGFloat = 24
    static let toolbarHeight: CGFloat = 50
    static let toolbarRadius: CGFloat = 18
    static let controlHeight: CGFloat = 34
}

/// Colours from the designs in `Design`, which are dark. The light ones are its counterparts.
extension Color {
    static let frameWindow = dynamic(dark: 0x1F1F21, light: 0xE4E4E7)
    /// The only difference in a private window that shows on every page.
    static let framePrivateWindow = dynamic(dark: 0x3A2A5E, light: 0xC9B8EE)
    static let framePrivate = dynamic(dark: 0xBFA5FF, light: 0x5B3FA0)
    static let frameRail = dynamic(dark: 0x2B2B2D, light: 0xF4F4F6)
    static let framePage = dynamic(dark: 0x19191B, light: 0xFFFFFF)
    static let frameToolbar = dynamic(dark: 0x2A2A2D, light: 0xF7F7F9, opacity: 0.88)
    static let framePanel = dynamic(dark: 0x2C2C2F, light: 0xFAFAFC, opacity: 0.94)
    static let framePopover = dynamic(dark: 0x2E2E32, light: 0xFAFAFC, opacity: 0.9)
    // The start page: paper in the section's colour, lit from the middle.
    static let startTitle = dynamic(dark: 0xF2ECE1, light: 0x2A2423)
    static let startField = dynamic(dark: 0x1E1C1A, light: 0xFDFBF7, opacity: 0.72)
    static let startBorder = dynamic(dark: 0xF2ECE1, light: 0x2A2423, opacity: 0.12)
    static let paperTerracotta = dynamic(dark: 0x1A1715, light: 0xF3ECE4)
    static let paperGreen = dynamic(dark: 0x151816, light: 0xEAEFE7)
    static let paperBlue = dynamic(dark: 0x15171B, light: 0xE8ECF3)
    static let paperYellow = dynamic(dark: 0x1A1814, light: 0xF3EDDF)
    static let lightTerracotta = dynamic(dark: 0x2B231E, light: 0xFCF8F2)
    static let lightGreen = dynamic(dark: 0x212721, light: 0xF6F9F4)
    static let lightBlue = dynamic(dark: 0x1F232B, light: 0xF5F7FB)
    static let lightYellow = dynamic(dark: 0x2A251C, light: 0xFCF9F0)
    static let startShadow = Color(nsColor: NSColor(name: nil) { NSColor(white: 0, alpha: $0.isDark ? 0.3 : 0.12) })
    // The sections, in the colours of the logo's stroke and its neighbours.
    static let sectionTerracotta = dynamic(dark: 0xC2603F, light: 0xB5512F)
    static let sectionGreen = dynamic(dark: 0x6E8B6A, light: 0x56764F)
    static let sectionBlue = dynamic(dark: 0x4D6A9A, light: 0x48639A)
    static let sectionYellow = dynamic(dark: 0xC99A45, light: 0x96701F)
    /// Behind a letter standing in for a site's icon.
    static let frameTile = dynamic(dark: 0x3A3F47, light: 0x6E737C)

    static let frameConfirm = dynamic(dark: 0x30D158, light: 0x248A3D)
    /// Over the page while the address is being edited.
    static let frameDim = Color(nsColor: NSColor(name: nil) { NSColor(white: 0, alpha: $0.isDark ? 0.4 : 0.2) })

    static let frameText = overlay(0.92, light: 0.88)
    static let frameSecondary = dynamic(dark: 0xEBEBF5, light: 0x3C3C43, opacity: 0.6)
    static let frameControl = dynamic(dark: 0xEBEBF5, light: 0x3C3C43, opacity: 0.78)
    static let frameDisabled = dynamic(dark: 0xEBEBF5, light: 0x3C3C43, opacity: 0.35)

    /// White over dark, black over light.
    static func overlay(_ dark: Double, light: Double? = nil) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.isDark ? NSColor(white: 1, alpha: dark) : NSColor(white: 0, alpha: light ?? dark)
        })
    }

    private static func dynamic(dark: Int, light: Int, opacity: Double = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: opacity)
        })
    }
}

nonisolated extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

extension View {
    /// A translucent surface with a hairline border that floats over the page.
    func floating(_ fill: Color, radius: CGFloat, border: Double = 0.12) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
        return background {
            shape.fill(.ultraThinMaterial)
            shape.fill(fill)
        }
        .overlay { shape.strokeBorder(Color.overlay(border, light: 0.1)).allowsHitTesting(false) }
    }

    /// The capsule around groups of buttons.
    func controlCapsule() -> some View {
        padding(.horizontal, 2)
            .frame(height: Metrics.controlHeight)
            .background(Color.overlay(0.06, light: 0.05), in: .capsule(style: .circular))
            .overlay { Capsule(style: .circular).strokeBorder(Color.overlay(0.09, light: 0.07)).allowsHitTesting(false) }
    }
}
