import AppKit
import WebKit

/// A web view that lets Frame's own shortcuts reach the menu before the page sees them.
///
/// WebKit offers key equivalents to the page first and passes them on only once the page declines.
/// An empty or hung page never does, and any page could block ⌘L or ⌘W. Everything not listed
/// here (⌘S, ⌘B, ⌘[ …) still goes to the page first, so web apps keep their shortcuts.
final class FrameWebView: WKWebView {
    weak var owner: BrowserTab?
    private var isMediaSuspended = false

    /// A click in one side of a split gives that side the keyboard, and the toolbar.
    override func becomeFirstResponder() -> Bool {
        let isAccepted = super.becomeFirstResponder()
        if isAccepted, let owner { owner.browser?.select(owner) }
        return isAccepted
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateMediaSuspension()
        // Not during the SwiftUI update that put it on screen.
        if window != nil { Task { [weak owner] in owner?.loadIfRestored() } }
    }

    /// A page out of sight stops its video, which would otherwise go on decoding into WebKit's GPU
    /// process, and resumes it once back on screen. Not a page that is playing sound or picture in
    /// picture: people listen to music in a tab they've left.
    private func updateMediaSuspension() {
        let shouldSuspend = window == nil && !privateFlag("_isPlayingAudio") && !privateFlag("_isPictureInPictureActive")
        guard shouldSuspend != isMediaSuspended else { return }
        isMediaSuspended = shouldSuspend
        setAllMediaPlaybackSuspended(shouldSuspend, completionHandler: nil)
    }

    /// WebKit's private state, with no public equivalent. `true` when a later macOS lacks it, so
    /// that the page is left alone.
    private func privateFlag(_ name: String) -> Bool {
        guard responds(to: NSSelectorFromString(name)) else { return true }
        return value(forKey: name) as? Bool ?? true
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if Self.isReserved(event), NSApp.mainMenu?.performKeyEquivalent(with: event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    private static func isReserved(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        switch event.modifierFlags.intersection([.command, .shift, .option, .control]) {
        case .command: return ["l", "t", "w", "r", "n", "q", ",", "1", "2", "3", "4"].contains(key)
        case [.command, .shift]: return ["n", "w", "[", "]", "{", "}", "\\", "|"].contains(key)
        default: return false
        }
    }
}
