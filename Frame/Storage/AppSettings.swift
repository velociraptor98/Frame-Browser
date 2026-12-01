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
}

/// Reads settings outside of SwiftUI views (views use `@AppStorage` with the same keys).
nonisolated enum AppSettings {
    static func searchProvider(in defaults: UserDefaults = .standard) -> SearchProvider {
        let engine = defaults.string(forKey: SettingsKey.searchEngine)
            .flatMap(SearchEngine.init(rawValue:)) ?? .default
        return SearchProvider(
            engine: engine,
            customTemplate: defaults.string(forKey: SettingsKey.customSearchTemplate) ?? ""
        )
    }

    static func blockingLevel(in defaults: UserDefaults = .standard) -> BlockingLevel {
        defaults.string(forKey: SettingsKey.blockingLevel).flatMap(BlockingLevel.init(rawValue:)) ?? .default
    }
}
