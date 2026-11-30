import Foundation

nonisolated enum SearchEngine: String, CaseIterable, Identifiable, Sendable {
    case duckDuckGo, google, kagi, custom

    static let `default` = SearchEngine.duckDuckGo

    var id: Self { self }

    var name: String {
        switch self {
        case .duckDuckGo: "DuckDuckGo"
        case .google: "Google"
        case .kagi: "Kagi"
        case .custom: "Custom"
        }
    }

    /// URL template in which `%s` stands for the query. `nil` for `.custom`.
    var template: String? {
        switch self {
        case .duckDuckGo: "https://duckduckgo.com/?q=%s"
        case .google: "https://www.google.com/search?q=%s"
        case .kagi: "https://kagi.com/search?q=%s"
        case .custom: nil
        }
    }
}

/// The search engine in use, including the template of a custom one.
nonisolated struct SearchProvider: Equatable, Sendable {
    var engine: SearchEngine = .default
    var customTemplate = ""

    /// A custom engine without a usable template falls back to the default engine,
    /// so a half-typed setting never breaks searching.
    private var effective: (name: String, template: String) {
        if let template = engine.template { return (engine.name, template) }
        if Self.isValid(template: customTemplate) {
            let host = URL(string: customTemplate.replacingOccurrences(of: "%s", with: "q"))?.asciiHost
            return (host ?? engine.name, customTemplate)
        }
        return (SearchEngine.default.name, SearchEngine.default.template!)
    }

    var displayName: String { effective.name }

    func url(for query: String) -> URL? {
        // Strict set: URLComponents leaves "+" and "&" alone, which breaks searches like "c++".
        let unreserved = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }
        return URL(string: effective.template.replacingOccurrences(of: "%s", with: encoded))
    }

    static func isValid(template: String) -> Bool {
        guard template.contains("%s"),
              let url = URL(string: template.replacingOccurrences(of: "%s", with: "q")),
              url.scheme?.lowercased() == "https",
              let host = url.asciiHost, !host.isEmpty
        else { return false }
        return true
    }
}
