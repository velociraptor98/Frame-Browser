import SwiftUI

/// The surface that fills the whole window, around the rail and the page, and a place to drag the
/// window by.
struct WindowFrame: View {
    let isPrivate: Bool

    var body: some View {
        (isPrivate ? Color.framePrivateWindow : .frameWindow)
            .contentShape(.rect)
            .gesture(WindowDragGesture())
            .allowsWindowActivationEvents(true)
    }
}
