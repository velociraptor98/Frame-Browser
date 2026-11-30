import Foundation

/// Frame connects over HTTPS only, with no exceptions and no way around it.
///
/// Three layers, because each one covers less than it seems to:
/// - WebKit upgrades page loads and fails rather than falling back (`.errorOnFailure`). That
///   leaves local addresses and everything a page loads afterwards.
/// - `contentRules` blocks any `http:` or `ws:` request, whoever makes it, local ones included.
/// - App Transport Security, without exceptions in Info.plist, makes macOS refuse the rest.
nonisolated enum HTTPSPolicy {
    static let contentRules = #"""
    [{"trigger":{"url-filter":"^http:"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"^ws:"},"action":{"type":"block"}}]
    """#

    /// Hosts on this computer or the local network: localhost, `.local`, single labels, IP literals.
    static func isLocal(host: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host.contains(":") { return isIPv6(host) }
        if isIPv4(host) { return true }
        if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local") { return true }
        return !host.isEmpty && !host.contains(".")
            && host.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
    }

    /// The HTTPS form of a typed `http:` address; other addresses are returned as they are.
    static func secured(_ url: URL) -> URL {
        guard url.scheme?.lowercased() == "http",
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return url }
        parts.scheme = "https"
        if parts.port == 80 { parts.port = nil }
        return parts.url ?? url
    }

    private static func isIPv4(_ host: String) -> Bool {
        var address = in_addr()
        return inet_pton(AF_INET, host, &address) == 1
    }

    private static func isIPv6(_ host: String) -> Bool {
        var address = in6_addr()
        return inet_pton(AF_INET6, host, &address) == 1
    }
}
