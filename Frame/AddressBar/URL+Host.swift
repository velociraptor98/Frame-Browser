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
}
