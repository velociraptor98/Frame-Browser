import Foundation

nonisolated extension URL {
    /// The host in ASCII, with international names in punycode (`xn--…`).
    ///
    /// Use this instead of `host()`, which percent-encodes international names. Punycode also
    /// keeps look-alike characters from passing for a familiar site.
    var asciiHost: String? {
        guard let host = host(percentEncoded: false), !host.isEmpty else { return nil }
        return host
    }

    /// The host as it is shown: the part of an address that matters for trust.
    var displayHost: String? {
        asciiHost.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
    }
}
