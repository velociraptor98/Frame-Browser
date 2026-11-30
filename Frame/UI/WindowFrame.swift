import AppKit
import SwiftUI

/// Measurements of the frame around the page.
nonisolated enum FrameMetrics {
    /// Width of the frame on the top, right and bottom. The rail is the left side.
    static let border: CGFloat = 8
    static let cornerRadius: CGFloat = 10
}

/// The surface that fills the whole window and frames the page: the system sidebar material, and
/// a place to drag the window by.
struct WindowFrame: View {
    var body: some View {
        SidebarMaterial()
            .overlay {
                Color.clear
                    .contentShape(.rect)
                    .gesture(WindowDragGesture())
                    .allowsWindowActivationEvents(true)
            }
    }
}

private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// A rounded rectangle whose top edge can move down without resizing what it clips, so the frame
/// can grow over the page while the page stays put.
nonisolated struct FrameOpening: Shape {
    var topInset: CGFloat

    var animatableData: CGFloat {
        get { topInset }
        set { topInset = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var opening = rect
        opening.origin.y += topInset
        opening.size.height = max(0, opening.height - topInset)
        return RoundedRectangle(cornerRadius: FrameMetrics.cornerRadius, style: .continuous).path(in: opening)
    }
}
