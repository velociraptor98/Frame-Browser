import Foundation

/// What pages may do, decided without WebKit so it can be tested.
nonisolated enum PagePolicy {
    enum Destination: Equatable {
        /// WebKit loads it.
        case web
        /// Another app's, if the user agrees.
        case otherApp
        case blocked
    }

    /// File sharing, which Finder would connect to for a link, sending the server the Mac's sign-in.
    static let fileSharing: Set<String> = ["smb", "cifs", "afp", "nfs", "ftp", "ftps", "sftp", "webdav", "webdavs", "dav", "davs"]

    /// Pages have no business in files, and a whole page without an address of its own (`data:`)
    /// can pass itself off as anything. WebKit refuses these as well.
    static func destination(of url: URL?, isWholePage: Bool) -> Destination {
        guard let scheme = url?.scheme?.lowercased() else { return .web }
        if fileSharing.contains(scheme) { return .blocked }
        switch scheme {
        case "file": return .blocked
        case "data": return isWholePage ? .blocked : .web
        case "http", "https", "about", "blob", "javascript": return .web
        default: return .otherApp
        }
    }

    /// Whether a server asked for a file to be saved rather than shown. Sites rely on that to keep
    /// what their users upload from running as part of the site.
    static func isAttachment(_ response: URLResponse) -> Bool {
        guard let header = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") else { return false }
        let type = header.prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces).lowercased()
        // As browsers do, anything unknown counts as an attachment.
        return !type.isEmpty && type != "inline" && !type.contains("=")
    }

    /// The address to show for what is on screen.
    ///
    /// WebKit reports the one being loaded, even when a page asked for it, and the page that did
    /// stays on screen until the other answers. It could so appear under any site's name.
    /// - Parameters:
    ///   - reported: WebKit's address.
    ///   - committed: the address of the page on screen when it began.
    static func shownURL(reported: URL?, committed: URL?) -> URL? {
        guard let committed else { return nil }
        guard let reported, let host = reported.asciiHost, !host.isEmpty else { return committed }
        // Moving about within a page or site changes the address without a new page.
        let isSameOrigin = reported.scheme?.lowercased() == committed.scheme?.lowercased()
            && host.lowercased() == committed.asciiHost?.lowercased() && reported.port == committed.port
        return isSameOrigin ? reported : committed
    }
}

/// Keeps a page from trapping people in dialogs, which hold up the whole window.
nonisolated struct DialogLimiter {
    private var host: String?
    private var count = 0
    private var isSilenced = false

    /// - Returns: whether to show one more dialog, and whether to offer to make it the last.
    mutating func request(from host: String) -> (allowed: Bool, offersSilence: Bool) {
        if host != self.host { self = DialogLimiter(host: host) }
        guard !isSilenced else { return (false, false) }
        count += 1
        return (true, count > 1)
    }

    mutating func silence() { isSilenced = true }

    private init(host: String) { self.host = host }
    init() {}
}
