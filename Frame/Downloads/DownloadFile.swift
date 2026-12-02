import Foundation

/// Names for downloaded files, decided without WebKit so they can be tested.
nonisolated enum DownloadFile {
    /// Added to a file while it downloads, so that half a file never passes for a whole one.
    static let partialExtension = "part"
    private static let maximumLength = 200

    /// A name a site suggested, made safe to put in the Downloads folder: no folders, no hidden
    /// file, and none of the invisible characters that make `exe.pdf` read as `fdp.exe`.
    static func safeName(_ suggested: String?) -> String {
        let visible = (suggested ?? "").unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .privateUse, .unassigned: false
            default: true
            }
        }
        var name = String(String.UnicodeScalarView(visible))
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-") // which Finder shows as a slash
            .trimmingCharacters(in: .whitespaces)
        while name.hasPrefix(".") { name.removeFirst() }
        name = name.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { return "Download" }
        guard name.utf8.count > maximumLength else { return name }

        let (stem, ext) = split(name)
        var shortened = Substring(stem)
        while shortened.utf8.count + ext.utf8.count > maximumLength, !shortened.isEmpty { shortened.removeLast() }
        return String(shortened) + ext
    }

    /// The first of `name`, `name 2`, `name 3` … that is neither in the folder, nor downloading
    /// there, nor taken by another download.
    /// - Parameter finishing: for a download that has its own unfinished file there, which doesn't count.
    static func available(_ name: String, in directory: URL, taken: Set<String>, finishing: Bool = false) -> String {
        let (stem, ext) = split(name)
        for number in 1... {
            let candidate = number == 1 ? name : "\(stem) \(number)\(ext)"
            let isFree = !taken.contains(candidate)
                && !exists(candidate, in: directory)
                && (finishing || !exists(candidate + "." + partialExtension, in: directory))
            if isFree { return candidate }
        }
        return name
    }

    /// The name and its extension, with the dot: `archive.tar.gz` is `archive` and `.tar.gz`.
    private static func split(_ name: String) -> (stem: String, ext: String) {
        let file = name as NSString
        var ext = file.pathExtension
        var stem = file.deletingPathExtension
        if ["tar", "warc"].contains((stem as NSString).pathExtension.lowercased()) {
            ext = (stem as NSString).pathExtension + "." + ext
            stem = (stem as NSString).deletingPathExtension
        }
        guard !ext.isEmpty, !stem.isEmpty, ext.count <= 16 else { return (name, "") }
        return (stem, "." + ext)
    }

    private static func exists(_ name: String, in directory: URL) -> Bool {
        // Without following a link, which may point nowhere and still take the name.
        (try? directory.appending(path: name).checkResourceIsReachable()) == true
            || (try? FileManager.default.destinationOfSymbolicLink(atPath: directory.appending(path: name).path)) != nil
    }
}

/// Keeps a page from filling the Downloads folder on its own.
///
/// What the user clicks or asks for downloads at once. A site may also start one download by
/// itself, which is how "your download will begin shortly" pages work; after that, it asks.
nonisolated struct DownloadLimiter {
    private var host: String?
    private var hasUserActed = false
    private var hasDownloaded = false
    private var isAllowed = false

    /// The user clicked a link or opened an address, which may well be a file.
    mutating func userActed() { hasUserActed = true }

    /// - Returns: whether to start it without asking.
    mutating func request(from host: String) -> Bool {
        if host != self.host {
            let hasUserActed = hasUserActed
            self = DownloadLimiter()
            self.host = host
            self.hasUserActed = hasUserActed
        }
        guard hasUserActed || isAllowed || !hasDownloaded else { return false }
        hasUserActed = false
        hasDownloaded = true
        return true
    }

    /// The user agreed: the site may download what it likes until they go elsewhere.
    mutating func allow() { isAllowed = true }
}
