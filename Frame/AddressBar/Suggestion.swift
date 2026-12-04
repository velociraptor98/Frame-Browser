import Foundation

/// A row of the panel under the address field.
nonisolated enum Suggestion: Equatable, Sendable {
    /// What pressing Return does with the text as typed.
    case typed(AddressAction)
    case page(HistoryEntry)

    var action: AddressAction {
        switch self {
        case .typed(let action): action
        case .page(let entry): .visit(entry.url)
        }
    }

    /// The typed action first, then pages from history that aren't the address typed.
    static func list(for action: AddressAction, pages: [HistoryEntry]) -> [Suggestion] {
        let typed: String? = if case .visit(let url) = action { key(url) } else { nil }
        return [.typed(action)] + pages.filter { key($0.url) != typed }.map(Suggestion.page)
    }

    /// The address as it is shown: without `https://`, `www.` or a trailing slash.
    static func shown(_ url: URL) -> String {
        let host = url.displayHost ?? ""
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.scheme = nil
        parts?.host = nil
        parts?.port = nil
        parts?.user = nil
        parts?.password = nil
        var rest = parts?.string ?? ""
        if rest == "/" { rest = "" }
        return host + (url.port.map { ":\($0)" } ?? "") + rest
    }

    /// The same page, however it was written.
    private static func key(_ url: URL) -> String {
        var shown = shown(url).lowercased()
        if shown.hasSuffix("/") { shown.removeLast() }
        return shown
    }
}
