import AppKit
import WebKit

/// A web view that lets Frame's own shortcuts reach the menu before the page sees them.
///
/// WebKit offers key equivalents to the page first and passes them on only once the page declines.
/// An empty or hung page never does, and any page could block ⌘L or ⌘W. Everything not listed
/// here (⌘S, ⌘B, ⌘[ …) still goes to the page first, so web apps keep their shortcuts.
final class FrameWebView: WKWebView {
    weak var owner: BrowserTab?

    /// A click in one side of a split gives that side the keyboard, and the toolbar.
    override func becomeFirstResponder() -> Bool {
        let isAccepted = super.becomeFirstResponder()
        if isAccepted, let owner { owner.browser?.select(owner) }
        return isAccepted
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
