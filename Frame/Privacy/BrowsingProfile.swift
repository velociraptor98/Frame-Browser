import Foundation
import WebKit

/// What normal windows share, and the means to erase it.
///
/// WebKit's "remove all data" leaves HSTS, alternative services and tracking-prevention records
/// behind, which tell where someone has been. Deleting a whole store doesn't, but WebKit's default
/// one can't be deleted, so Frame uses one of its own and starts another when everything is cleared.
@Observable
final class BrowsingProfile {
    static let shared = BrowsingProfile()

    enum Range: String, CaseIterable, Identifiable {
        case hour, day, week, everything

        var id: Self { self }

        var name: String {
            switch self {
            case .hour: "Last hour"
            case .day: "Last 24 hours"
            case .week: "Last 7 days"
            case .everything: "Everything"
            }
        }

        /// `nil` for everything.
        var duration: TimeInterval? {
            switch self {
            case .hour: 60 * 60
            case .day: 24 * 60 * 60
            case .week: 7 * 24 * 60 * 60
            case .everything: nil
            }
        }
    }

    /// Changes when everything is cleared.
    private(set) var context: BrowsingContext
    private(set) var isClearing = false

    @ObservationIgnored private let defaults: UserDefaults
    /// The pages visited in normal windows.
    let history: History
    /// WebKit's default store, where Frame's data was until it got its own.
    @ObservationIgnored private let oldStore: WKWebsiteDataStore
    @ObservationIgnored private let windows = NSHashTable<BrowserModel>.weakObjects()
    @ObservationIgnored private var storeID: UUID
    @ObservationIgnored private var cleanup: Task<Void, Never>?

    /// - Parameter library: where WebKit keeps the files of its default store.
    init(
        defaults: UserDefaults = .standard, oldStore: @autoclosure () -> WKWebsiteDataStore = .default(),
        library: URL = .libraryDirectory, history: History = .shared
    ) {
        self.defaults = defaults
        self.history = history
        // Before anything uses the store.
        if defaults.bool(forKey: SettingsKey.erasesOldStore) {
            Self.eraseFilesOfDefaultStore(in: library)
            defaults.removeObject(forKey: SettingsKey.erasesOldStore)
        }
        let oldStore = oldStore()
        self.oldStore = oldStore

        let id = defaults.string(forKey: SettingsKey.storeID).flatMap(UUID.init) ?? UUID()
        defaults.set(id.uuidString, forKey: SettingsKey.storeID)
        storeID = id
        let store = WKWebsiteDataStore(forIdentifier: id)
        let exceptions = SiteExceptions(defaults: defaults)
        let carryOver = defaults.bool(forKey: SettingsKey.hasCarriedOver) ? nil : Task {
            await Self.copyCookies(from: oldStore, to: store)
            defaults.set(true, forKey: SettingsKey.hasCarriedOver)
        }
        context = BrowsingContext(
            isPrivate: false, dataStore: store, exceptions: exceptions, downloads: DownloadList(), history: history,
            preparation: carryOver)
    }

    /// Deletes cleared stores that were still in use, for as long as Frame runs. WebKit can hold on
    /// to one long after its last page is gone.
    func startDeletingLeftovers() {
        guard cleanup == nil else { return }
        cleanup = Task {
            while !Task.isCancelled {
                await deleteLeftovers()
                try? await Task.sleep(for: .seconds(5 * 60))
            }
        }
    }

    private func deleteLeftovers() async {
        guard !discarded.isEmpty else { return }
        let existing = Set(await WKWebsiteDataStore.allDataStoreIdentifiers)
        for id in discarded where id != storeID {
            if existing.contains(id) { guard (try? await WKWebsiteDataStore.remove(forIdentifier: id)) != nil else { continue } }
            discarded.removeAll { $0 == id }
        }
    }

    /// Windows to empty when everything is cleared.
    func register(_ window: BrowserModel) { windows.add(window) }

    // MARK: Clearing

    func clear(_ range: Range) async {
        guard !isClearing else { return }
        isClearing = true
        defer { isClearing = false }
        if let duration = range.duration {
            let date = Date(timeIntervalSinceNow: -duration)
            for store in [context.dataStore, oldStore] { await Self.removeData(from: store, since: date) }
            await history.remove(since: date)
        } else {
            await clearEverything()
        }
    }

    private func clearEverything() async {
        await context.prepare() // or it would copy things while they are removed
        let oldID = storeID
        // First, so that quitting halfway doesn't leave anything.
        discarded.append(oldID)
        defaults.set(true, forKey: SettingsKey.erasesOldStore)
        defaults.set(true, forKey: SettingsKey.hasCarriedOver)
        storeID = UUID()
        defaults.set(storeID.uuidString, forKey: SettingsKey.storeID)
        context.exceptions.removeAll()
        context.downloads.clear() // the list, not the files

        context = BrowsingContext(
            isPrivate: false, dataStore: WKWebsiteDataStore(forIdentifier: storeID), exceptions: SiteExceptions(defaults: defaults),
            downloads: context.downloads, history: history)
        for window in windows.allObjects { window.reset(to: context) }
        await history.remove(since: .distantPast) // once no page is left to add to it
        if self === Self.shared { SessionStore.shared.forgetPending() }

        // At once, whether or not the store can be deleted yet.
        await Self.removeData(from: WKWebsiteDataStore(forIdentifier: oldID), since: .distantPast)
        await Self.removeData(from: oldStore, since: .distantPast)
        URLCache.shared.removeAllCachedResponses()
        for _ in 0..<4 where discarded.contains(oldID) {
            await deleteLeftovers()
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private static func removeData(from store: WKWebsiteDataStore, since date: Date) async {
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: date)
    }

    private var discarded: [UUID] {
        get { (defaults.stringArray(forKey: SettingsKey.discardedStores) ?? []).compactMap(UUID.init) }
        set { defaults.set(newValue.map(\.uuidString), forKey: SettingsKey.discardedStores) }
    }

    // MARK: Sites

    /// Sites with data, by name.
    func sites() async -> [String] {
        var names = Set<String>()
        for store in [context.dataStore, oldStore] {
            for record in await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) {
                names.insert(record.displayName)
            }
        }
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func clear(sites: Set<String>) async {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        for store in [context.dataStore, oldStore] {
            let records = await store.dataRecords(ofTypes: types).filter { sites.contains($0.displayName) }
            if !records.isEmpty { await store.removeData(ofTypes: types, for: records) }
        }
    }

    // MARK: The old store

    /// Keeps people signed in to most sites. Not local storage: WebKit's export (macOS 26) is empty
    /// for pages that aren't loaded.
    private static func copyCookies(from old: WKWebsiteDataStore, to new: WKWebsiteDataStore) async {
        for cookie in await old.httpCookieStore.allCookies() { await new.httpCookieStore.setCookie(cookie) }
    }

    /// What WebKit doesn't remove. Frame's own stores and the compiled rules are elsewhere.
    private static func eraseFilesOfDefaultStore(in library: URL) {
        for path in ["WebKit/WebsiteData", "Caches/WebKit", "Cookies/Cookies.binarycookies"] {
            try? FileManager.default.removeItem(at: library.appending(path: path))
        }
    }
}
