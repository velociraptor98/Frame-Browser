import SwiftUI

/// The surface that fills the whole window, around the rail and the page, and a place to drag the
/// window by.
struct WindowFrame: View {
    var body: some View {
        Color.frameWindow
            .contentShape(.rect)
            .gesture(WindowDragGesture())
            .allowsWindowActivationEvents(true)
    }
}
