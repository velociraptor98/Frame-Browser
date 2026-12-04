import Foundation

/// Keys for the values Frame keeps in UserDefaults.
nonisolated enum SettingsKey {
    static let searchEngine = "searchEngine"
    static let customSearchTemplate = "customSearchTemplate"
    static let blockingLevel = "blockingLevel"
    static let allowedSites = "blockingAllowedSites"
    static let compiledLists = "blockingCompiledLists"
    static let lastListUpdate = "blockingLastListUpdate"
    static let storeID = "websiteDataStore"
    static let discardedStores = "websiteDataStoresToDelete"
    static let hasCarriedOver = "websiteDataCarriedOver"
    static let erasesOldStore = "websiteDataErasesDefaultStore"
    static let restoresTabs = "restoresTabs"
}

/// Reads settings outside of SwiftUI views (views use `@AppStorage` with the same keys).
nonisolated enum AppSettings {
    /// Whether this is the app hosting the tests, which mustn't read or change the user's own data.
    static let isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    static func searchProvider(in defaults: UserDefaults = .standard) -> SearchProvider {
        let engine = defaults.string(forKey: SettingsKey.searchEngine)
            .flatMap(SearchEngine.init(rawValue:)) ?? .default
        return SearchProvider(
            engine: engine,
            customTemplate: defaults.string(forKey: SettingsKey.customSearchTemplate) ?? ""
        )
    }

    /// Whether the tabs open when Frame quits open again at the next launch. On unless turned off.
    static func restoresTabs(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: SettingsKey.restoresTabs) as? Bool ?? true
    }

    static func blockingLevel(in defaults: UserDefaults = .standard) -> BlockingLevel {
        defaults.string(forKey: SettingsKey.blockingLevel).flatMap(BlockingLevel.init(rawValue:)) ?? .default
    }
}
