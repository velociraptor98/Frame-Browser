import Foundation

/// What Frame says it is: Safari, whose engine it uses. Sites then treat it as they do Safari, and
/// can't tell its few users apart from Safari's many.
nonisolated enum UserAgent {
    /// What WebKit's own user agent lacks. Without it many sites serve their "unsupported browser" page.
    static let safari: String = {
        // Safari's version matches macOS from 26 on; before that it was three ahead.
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let version = os.majorVersion >= 26 ? "\(os.majorVersion).\(os.minorVersion)" : "\(os.majorVersion + 3).\(os.minorVersion)"
        return "Version/\(version) Safari/605.1.15"
    }()

    /// All of it, for requests that WebKit doesn't make. The system in it is the same on every Mac.
    static let full = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) " + safari
}
