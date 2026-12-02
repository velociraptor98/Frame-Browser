import AppKit
import SwiftUI

/// How things move, from `Design/animations.html`. With Reduce Motion on, nothing does.
enum Motion {
    static var isReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // Tab preview
    static var previewIn: Animation? { spring(0.35, overshoot: 0.03 / 0.12) } // 0.88 to 1.03
    static var previewOut: Animation? { ease(0.15) }
    // Toolbar
    static let toolbarSlide: CGFloat = 70
    static var toolbarIn: Animation? { spring(0.4, overshoot: 4 / toolbarSlide) }
    static var toolbarOut: Animation? { ease(0.25) }
    /// When the sliding toolbar has reached the window buttons, which don't slide.
    static var buttonsDelay: Double { isReduced ? 0 : 0.18 }
    /// When the toolbar is about where it will stay, and when it has stopped moving.
    static var toolbarArrival: Double { isReduced ? 0 : 0.25 }
    static var toolbarRest: Double { isReduced ? 0 : 0.45 }
    // Address
    static var ring: Animation? { ease(0.15) }
    static var suggestionsIn: Animation? { spring(0.3, overshoot: 0.02 / 0.1) } // 0.9 to 1.02
    static var suggestionsOut: Animation? { ease(0.2) }
    static func suggestionRow(_ index: Int) -> Animation? { ease(0.3)?.delay(Double(index) * 0.04) }
    // Tabs
    /// The highlight passes its target by the same 3 points however far it goes.
    static func highlight(distance: CGFloat) -> Animation? { spring(0.3, overshoot: min(0.3, 3 / max(1, Double(abs(distance))))) }
    static let pageFade = 0.12
    static var hover: Animation? { ease(0.08) }
    // Confirmation
    static var press: Animation? { ease(0.1) }
    static var confirm: Animation? { spring(0.35, overshoot: 0.18 / 0.6) } // 0.4 to 1.18
    static var revert: Animation? { ease(0.24) }
    static let confirmationTime = Duration.seconds(1.5)
    static let savedTime = Duration.seconds(2)
    /// How long the list of downloads shows when one starts.
    static let downloadsTime = Duration.seconds(4)
    // Start page
    static var stroke: Animation? { ease(0.5) }
    static func rise(delay: Double = 0) -> Animation? { spring(0.35, overshoot: 2.0 / 12)?.delay(delay) }

    static func ease(_ duration: Double) -> Animation? {
        isReduced ? nil : .timingCurve(0.25, 0.8, 0.25, 1, duration: duration)
    }

    /// - Parameter overshoot: how far past the target, as a part of the whole way.
    static func spring(_ response: Double, overshoot: Double) -> Animation? {
        isReduced ? nil : .spring(response: response, dampingFraction: damping(overshoot: overshoot))
    }

    /// Solves overshoot = exp(-πζ / √(1 - ζ²)) for ζ.
    nonisolated static func damping(overshoot: Double) -> Double {
        guard overshoot > 0 else { return 1 }
        let logarithm = log(min(overshoot, 0.99))
        return -logarithm / (Double.pi * Double.pi + logarithm * logarithm).squareRoot()
    }
}
