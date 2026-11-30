import Foundation

/// How much to block. Strict unless the user chooses otherwise.
nonisolated enum BlockingLevel: String, CaseIterable, Identifiable, Sendable {
    case strict, standard

    static let `default` = BlockingLevel.strict

    var id: Self { self }

    var name: String {
        switch self {
        case .strict: "Strict"
        case .standard: "Standard"
        }
    }

    var lists: [FilterList] {
        switch self {
        case .strict: [.easyList, .easyPrivacy, .annoyances]
        case .standard: [.easyList, .easyPrivacy]
        }
    }
}

/// A published filter list. A copy ships with Frame, so blocking works from the first page on;
/// newer copies are downloaded over it.
nonisolated enum FilterList: String, CaseIterable, Sendable {
    case easyList = "easylist"
    case easyPrivacy = "easyprivacy"
    /// Cookie banners, social widgets, newsletter pop-ups and other nuisances.
    case annoyances = "fanboy-annoyance"

    var source: URL {
        switch self {
        case .easyList: URL(string: "https://easylist.to/easylist/easylist.txt")!
        case .easyPrivacy: URL(string: "https://easylist.to/easylist/easyprivacy.txt")!
        case .annoyances: URL(string: "https://secure.fanboy.co.nz/fanboy-annoyance.txt")!
        }
    }

    private static let directory = URL.applicationSupportDirectory.appending(path: "Frame/FilterLists", directoryHint: .isDirectory)
    private var downloadedFile: URL { Self.directory.appending(path: rawValue + ".txt") }

    var bundledText: String? {
        Bundle.main.url(forResource: rawValue, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    /// The newer of the bundled and downloaded copies.
    var text: String? {
        let downloaded = (try? String(contentsOf: downloadedFile, encoding: .utf8)).flatMap { Self.isPlausible($0) ? $0 : nil }
        guard let downloaded, let bundled = bundledText else { return downloaded ?? bundledText }
        return Self.version(of: downloaded) > Self.version(of: bundled) ? downloaded : bundled
    }

    func save(_ text: String) throws {
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: downloadedFile, options: .atomic)
    }

    /// The `! Version:` line, a timestamp in these lists.
    static func version(of text: String) -> Int {
        for line in text.prefix(2_000).split(whereSeparator: \.isNewline) where line.hasPrefix("! Version:") {
            return Int(line.dropFirst("! Version:".count).trimmingCharacters(in: .whitespaces)) ?? 0
        }
        return 0
    }

    /// Rejects error pages and truncated downloads, which would quietly turn blocking off.
    static func isPlausible(_ text: String) -> Bool {
        text.hasPrefix("[Adblock Plus") && version(of: text) > 0
            && text.utf8.count > 500_000 && text.utf8.count < FilterListUpdater.maximumBytes
    }
}
