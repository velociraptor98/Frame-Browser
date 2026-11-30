import Foundation

/// What Frame will do with text typed in the command bar.
nonisolated enum AddressAction: Equatable, Sendable {
    case visit(URL)
    case search(URL, query: String)

    var url: URL {
        switch self {
        case .visit(let url), .search(let url, _): url
        }
    }
}

/// Decides whether typed text is an address or a search.
nonisolated struct AddressResolver: Sendable {
    var search = SearchProvider()

    func resolve(_ input: String) -> AddressAction? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if let action = explicitURL(text) ?? bareAddress(text) { return action }
        return search.url(for: text).map { .search($0, query: text) }
    }

    /// `https://…`, `http://…` (opened as HTTPS) or `about:blank`. Any other scheme (`javascript:`, `data:`,
    /// `file:`…) is deliberately not honoured and becomes a search.
    private func explicitURL(_ text: String) -> AddressAction? {
        let lower = text.lowercased()
        if lower == "about:blank" { return .visit(URL(string: lower)!) }
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://"),
              let url = URL(string: text), let host = url.asciiHost, !host.isEmpty
        else { return nil }
        return .visit(HTTPSPolicy.secured(url))
    }

    /// An address without a scheme: `example.com/path`, `localhost:3000`, `192.168.1.1`.
    private func bareAddress(_ text: String) -> AddressAction? {
        guard !text.contains(where: \.isWhitespace) else { return nil }

        let authority = text.prefix { !"/?#".contains($0) }
        // Rejects e-mail addresses and "trusted.com@evil.com" look-alikes.
        guard !authority.isEmpty, !authority.contains("@") else { return nil }

        guard let (host, port) = Self.split(authority) else { return nil }

        let isLocal = HTTPSPolicy.isLocal(host: host)
        let looksLikeHost = isLocal
            // A single word is only a host when it says so: "localhost", "nas:8080".
            ? (host.contains(".") || host.contains(":") || host.lowercased() == "localhost" || port != nil)
            : Self.isDomain(host)
        guard looksLikeHost else { return nil }

        guard let url = URL(string: "https://" + text), url.asciiHost != nil else { return nil }
        return .visit(url)
    }

    /// Splits `host[:port]`; `nil` when the port isn't a valid number.
    private static func split(_ authority: Substring) -> (host: String, port: Int?)? {
        if authority.hasPrefix("[") {
            guard let close = authority.firstIndex(of: "]") else { return nil }
            let host = String(authority[authority.index(after: authority.startIndex)..<close])
            guard host.contains(":") else { return nil }
            let rest = authority[authority.index(after: close)...]
            if rest.isEmpty { return (host, nil) }
            guard rest.hasPrefix(":"), let port = validPort(rest.dropFirst()) else { return nil }
            return (host, port)
        }
        let parts = authority.split(separator: ":", omittingEmptySubsequences: false)
        switch parts.count {
        case 1: return (String(parts[0]), nil)
        case 2:
            guard !parts[0].isEmpty, let port = validPort(parts[1]) else { return nil }
            return (String(parts[0]), port)
        default: return nil
        }
    }

    private static func validPort(_ text: Substring) -> Int? {
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && $0.isNumber }),
              let port = Int(text), (1...65535).contains(port) else { return nil }
        return port
    }

    /// Things people search for that look like domains but whose ending isn't a real TLD.
    private static let notTLDs: Set<String> = [
        "js", "ts", "jsx", "tsx", "css", "html", "json", "xml", "yml", "yaml", "txt", "pdf",
        "swift", "java", "cpp", "go", "php", "exe", "dmg", "png", "jpg", "gif", "csv", "doc", "docx",
    ]

    private static func isDomain(_ host: String) -> Bool {
        var labels = host.split(separator: ".", omittingEmptySubsequences: false)
        if labels.last == "" { labels.removeLast() } // trailing dot is legal
        guard labels.count >= 2 else { return false }

        for label in labels {
            guard !label.isEmpty, label.count <= 63, !label.hasPrefix("-"), !label.hasSuffix("-"),
                  label.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
            else { return false }
        }

        let tld = labels.last!.lowercased()
        if tld.hasPrefix("xn--") { return true }
        return tld.count >= 2 && tld.allSatisfy(\.isLetter) && !notTLDs.contains(tld)
    }
}
