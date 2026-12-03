import CryptoKit
import Foundation
import Observation
import WebKit

/// The compiled blocking rules.
///
/// Pages wait for the rules (see `TabDelegate`), so nothing loads unfiltered at launch. Compiling
/// takes a few seconds the first time and after a list update; otherwise WebKit has it on disk.
@Observable
final class ContentBlocker {
    static let shared = ContentBlocker()
    /// The rule list that keeps connections on HTTPS. What it blocks is no ad or tracker.
    nonisolated static let httpsRulesIdentifier = "secure-only"

    enum State { case preparing, ready, failed }

    private(set) var state = State.preparing
    /// The user chose to go on without blocking, as it isn't available. Until Frame quits.
    var allowsUnfiltered = false
    private var rules: [WKContentRuleList] = []
    private var hiding: HidingScript?
    private var secureOnly: WKContentRuleList?
    /// Changes whenever tabs need to pick up different rules.
    private var generation = 0

    @ObservationIgnored private var preparation: Task<Void, Never>?
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults
    private let store = WKContentRuleListStore.default()!

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    // MARK: Getting ready

    /// Returns once the rules are in place, or can't be.
    func prepare() async {
        if preparation == nil { rebuild() }
        // A change of level replaces the task while others wait.
        while let current = preparation {
            await current.value
            if current == preparation { return }
        }
    }

    /// After the blocking level changed. Pages loaded from then on use it.
    func levelDidChange() { rebuild() }

    func retryIfFailed() { if state == .failed || !enforcesHTTPS { rebuild() } }

    /// Looks for newer lists now and then, for as long as Frame runs.
    func startUpdating() {
        guard updates == nil else { return }
        updates = Task {
            await prepare()
            while !Task.isCancelled {
                let last = defaults.object(forKey: SettingsKey.lastListUpdate) as? Date ?? .distantPast
                // A date in the future means the clock was wrong; don't wait for it.
                if abs(last.timeIntervalSinceNow) >= FilterListUpdater.interval {
                    let result = await FilterListUpdater.update()
                    if result != .failed { defaults.set(Date.now, forKey: SettingsKey.lastListUpdate) }
                    if result == .changed { await load() } // the current rules stay in use meanwhile
                }
                try? await Task.sleep(for: .seconds(60 * 60))
            }
        }
    }

    private func rebuild() {
        let previous = preparation
        preparation = Task {
            await previous?.value
            await load()
        }
    }

    private func load() async {
        if secureOnly == nil {
            secureOnly = try? await store.compileContentRuleList(
                forIdentifier: Self.httpsRulesIdentifier, encodedContentRuleList: HTTPSPolicy.contentRules)
        }
        let level = AppSettings.blockingLevel(in: defaults)
        var loaded = await compiled(level, bundledOnly: false)
        if loaded == nil { loaded = await compiled(level, bundledOnly: true) }
        if let loaded {
            rules = loaded.rules
            hiding = loaded.hiding
            state = .ready
        } else if rules.isEmpty {
            state = .failed
        }
        generation += 1
    }

    private func compiled(_ level: BlockingLevel, bundledOnly: Bool) async -> (rules: [WKContentRuleList], hiding: HidingScript)? {
        guard let source = await Self.source(level, bundledOnly: bundledOnly) else { return nil }

        let manifest = defaults.dictionary(forKey: SettingsKey.compiledLists) as? [String: Int] ?? [:]
        if let count = manifest[source.key], count > 0, let hiding = await Self.savedHiding(for: source.key) {
            var cached: [WKContentRuleList] = []
            for index in 0..<count {
                // Fails after a macOS update that changes WebKit's format; then compile again.
                guard let list = try? await store.contentRuleList(forIdentifier: "\(source.key)-\(index)") else { break }
                cached.append(list)
            }
            if cached.count == count { return (cached, HidingScript(hiding.names, source: hiding.script)) }
        }

        let output = await Self.convert(source.texts)
        guard !output.lists.isEmpty else { return nil }
        var lists: [WKContentRuleList] = []
        for (index, json) in output.lists.enumerated() {
            guard let list = try? await store.compileContentRuleList(
                forIdentifier: "\(source.key)-\(index)", encodedContentRuleList: json) else { return nil }
            lists.append(list)
        }
        guard let hiding = await Self.save(output.hiding, for: source.key) else { return nil }
        defaults.set([source.key: lists.count], forKey: SettingsKey.compiledLists)
        for identifier in await store.availableIdentifiers() ?? []
        where identifier != Self.httpsRulesIdentifier && !identifier.hasPrefix(source.key) {
            try? await store.removeContentRuleList(forIdentifier: identifier)
        }
        return (lists, HidingScript(hiding.names, source: hiding.script))
    }

    // MARK: Names, kept beside the compiled rules

    private nonisolated static let hidingFile = URL.applicationSupportDirectory.appending(path: "Frame/Hiding.plist")

    private nonisolated struct SavedHiding: Codable, Sendable {
        var key: String
        var names: GenericHiding
        var script: String
    }

    @concurrent
    private nonisolated static func savedHiding(for key: String) async -> SavedHiding? {
        guard let data = try? Data(contentsOf: hidingFile),
              let saved = try? PropertyListDecoder().decode(SavedHiding.self, from: data), saved.key == key else { return nil }
        return saved
    }

    /// - Returns: `nil` only if it can't be encoded. Without the file, the rules are compiled again at the next launch.
    @concurrent
    private nonisolated static func save(_ names: GenericHiding, for key: String) async -> SavedHiding? {
        let saved = SavedHiding(key: key, names: names, script: names.makeScript())
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(saved) else { return nil }
        try? FileManager.default.createDirectory(at: hidingFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: hidingFile, options: .atomic)
        return saved
    }

    private nonisolated struct Source: Sendable {
        var key: String
        var texts: [String]
    }

    @concurrent
    private nonisolated static func source(_ level: BlockingLevel, bundledOnly: Bool) async -> Source? {
        let texts = level.lists.compactMap { bundledOnly ? $0.bundledText : $0.text }
        guard texts.count == level.lists.count else { return nil }
        var hash = SHA256()
        hash.update(data: Data("\(FilterConverter.version)".utf8))
        for text in texts { hash.update(data: Data(text.utf8)) }
        let key = hash.finalize().prefix(12).map { String(format: "%02x", $0) }.joined()
        return Source(key: key, texts: texts)
    }

    @concurrent
    private nonisolated static func convert(_ texts: [String]) async -> FilterConverter.Output {
        FilterConverter.convert(texts)
    }

    // MARK: Applying

    /// What a tab's rules were set up for, so they're only replaced when needed.
    struct Installation: Equatable {
        fileprivate var generation: Int
        fileprivate(set) var blocks: Bool
        fileprivate(set) var hides: Bool
    }

    /// Whether plain HTTP is ruled out. If not, nothing may load.
    var enforcesHTTPS: Bool { secureOnly != nil }

    /// Whether a page that wants blocking has to wait for the user to do without.
    var refusesPages: Bool { state == .failed && !allowsUnfiltered }

    /// Gives a tab its rules. The HTTPS rule applies everywhere, without exceptions.
    func install(in controller: WKUserContentController, for url: URL?, blocking: Bool, current: Installation?) -> Installation {
        let hides = blocking && hiding?.spares(url) == false
        let wanted = Installation(generation: generation, blocks: blocking, hides: hides)
        guard wanted != current else { return wanted }
        controller.removeAllContentRuleLists()
        if let secureOnly { controller.add(secureOnly) }
        if wanted.blocks { rules.forEach(controller.add) }
        HidingScript.remove(from: controller)
        if wanted.hides { hiding?.add(to: controller) }
        return wanted
    }
}
