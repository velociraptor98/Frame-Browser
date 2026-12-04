import CoreGraphics
import Foundation
import Observation
import OSLog

/// The tabs of the normal windows, as they were when Frame last had them open.
nonisolated struct Session: Codable, Equatable, Sendable {
    struct Tab: Codable, Equatable, Sendable {
        var url: URL
        var title: String
        /// A PNG that Frame made.
        var icon: Data?
    }

    struct Pair: Codable, Equatable, Sendable {
        var leading: Int
        var trailing: Int
    }

    struct Section: Codable, Equatable, Sendable {
        var tabs: [Tab] = []
        /// `nil` when the selected tab wasn't kept, such as a start page.
        var selected: Int?
        /// Splits, by position in `tabs`.
        var pairs: [Pair] = []

        /// Without tabs whose address couldn't have been kept, such as `javascript:` or `file:` ones:
        /// the file is checked like anything from outside.
        func valid() -> Section {
            var positions: [Int: Int] = [:]
            var kept: [Tab] = []
            for (index, tab) in tabs.enumerated() where SavedTab.address(tab.url) == tab.url {
                positions[index] = kept.count
                kept.append(tab)
            }
            return Section(
                tabs: kept, selected: selected.flatMap { positions[$0] },
                pairs: pairs.compactMap { pair in
                    guard let leading = positions[pair.leading], let trailing = positions[pair.trailing] else { return nil }
                    return Pair(leading: leading, trailing: trailing)
                })
        }
    }

    struct Window: Codable, Equatable, Sendable {
        /// One for each of the window's sections, in order.
        var sections: [Section]
        /// 1-based, as `TabSection.number`.
        var current: Int
    }

    var windows: [Window] = []
}

/// Keeps the tabs of the normal windows so that they open again at the next launch, if the user
/// wants that. Private windows are never kept.
///
/// Written a moment after anything changes rather than only when Frame quits, so that a crash or a
/// forced quit loses little. Restored tabs load only once they're shown.
final class SessionStore {
    static let shared = SessionStore(
        file: .applicationSupportDirectory.appending(path: "Frame/Session.plist"),
        // The test host is the app itself: it must neither open nor overwrite the user's tabs.
        isEnabled: !AppSettings.isTestHost)

    /// How long after a change the file is written.
    static let delay = Duration.seconds(2)

    let isEnabled: Bool
    private let file: URL
    private let defaults: UserDefaults
    /// In the order they opened.
    private var windows: [Weak] = []
    /// Read at launch, and given to the windows that open then.
    private var pending: [Session.Window]
    /// Whether the first window has asked for the others yet.
    private var hasOpenedOthers = false
    /// Once Frame is quitting, the windows closing mustn't take their tabs off the list.
    private var isQuitting = false
    private var write: Task<Void, Never>?
    /// What was written last, which needn't be again.
    private var written: Session?
    /// PNGs of the tabs' icons, made once for each icon.
    private var icons: [BrowserTab.ID: (image: CGImage, data: Data?)] = [:]

    private struct Weak { weak var browser: BrowserModel? }

    init(file: URL, isEnabled: Bool = true, defaults: UserDefaults = .standard) {
        self.file = file
        self.isEnabled = isEnabled
        self.defaults = defaults
        let restores = isEnabled && AppSettings.restoresTabs(in: defaults)
        pending = restores ? Self.read(file).windows : []
    }

    // MARK: Windows

    /// A normal window has opened. It gets the tabs of a window from last time, if one is waiting.
    func adopt(_ browser: BrowserModel) {
        guard isEnabled, !browser.isPrivate else { return }
        if !pending.isEmpty { browser.restore(pending.removeFirst()) }
        windows.removeAll { $0.browser == nil }
        windows.append(Weak(browser: browser))
        track()
    }

    /// How many more windows the first one should open, for the rest of last time's. Once only.
    func windowsToOpen() -> Int {
        guard !hasOpenedOthers else { return 0 }
        hasOpenedOthers = true
        return pending.count
    }

    /// Everything was cleared: windows from last time that haven't opened yet go too.
    func forgetPending() {
        pending = []
        changed()
    }

    /// Before the windows close. Writes at once, and nothing after.
    func quit() {
        guard isEnabled, !isQuitting else { return }
        write?.cancel()
        save()
        isQuitting = true
    }

    /// The setting was turned on or off.
    func settingDidChange() { changed() }

    // MARK: Writing

    /// What would be written now: the open windows with pages, then those still to open.
    func current() -> Session {
        let open = windows.compactMap { $0.browser?.session(icon: icon) }
        return Session(windows: open + pending)
    }

    /// Writes again when tabs open, close, move or go to another address. Not when only a title
    /// changes, as some pages keep doing: titles go with the next change, and when Frame quits.
    private func track() {
        withObservationTracking { observeLayout() } onChange: { [weak self] in
            Task { @MainActor in self?.changed() }
        }
    }

    private func observeLayout() {
        for browser in windows.compactMap(\.browser) {
            _ = browser.currentSection
            for section in browser.sections {
                _ = (section.selectedTab, section.pairs)
                for tab in section.tabs { _ = (tab.url, tab.loadError) }
            }
        }
    }

    private func changed() {
        guard isEnabled, !isQuitting, write == nil else { return }
        write = Task { [weak self] in
            try? await Task.sleep(for: Self.delay)
            guard let self, !Task.isCancelled else { return }
            write = nil
            save()
            track()
        }
    }

    private func save() {
        guard isEnabled, !isQuitting else { return }
        let session = AppSettings.restoresTabs(in: defaults) ? current() : Session()
        let open = Set(windows.flatMap { $0.browser?.sections.flatMap(\.tabs).map(\.id) ?? [] })
        icons = icons.filter { open.contains($0.key) }
        guard session != written else { return }
        written = session
        Self.write(session, to: file)
    }

    private func icon(of tab: BrowserTab) -> Data? {
        guard let image = tab.favicon else { return nil }
        if let cached = icons[tab.id], cached.image === image { return cached.data }
        let data = SavedIcon.data(image)
        icons[tab.id] = (image, data)
        return data
    }

    // MARK: File

    static func read(_ file: URL) -> Session {
        do {
            return try PropertyListDecoder().decode(Session.self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            return Session()
        } catch {
            Logger.session.error("Can't read the tabs from last time: \(error)")
            try? FileManager.default.removeItem(at: file)
            return Session()
        }
    }

    /// Nothing to keep leaves no file.
    private static func write(_ session: Session, to file: URL) {
        do {
            guard !session.windows.isEmpty else {
                if FileManager.default.fileExists(atPath: file.path()) { try FileManager.default.removeItem(at: file) }
                return
            }
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(session).write(to: file, options: .atomic)
        } catch {
            Logger.session.error("Can't keep the open tabs: \(error)")
        }
    }
}

private extension Logger {
    nonisolated static let session = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Frame", category: "Session")
}
