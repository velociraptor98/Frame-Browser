import Foundation
import Observation

/// The sites the user turned blocking off for.
@Observable
final class SiteExceptions {
    private(set) var sites: [String]
    /// `nil` keeps them in memory only: the list says where someone has been.
    @ObservationIgnored private let defaults: UserDefaults?

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        sites = defaults?.stringArray(forKey: SettingsKey.allowedSites) ?? []
    }

    static func site(of url: URL?) -> String? {
        guard let host = url?.asciiHost?.lowercased() else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    func contains(_ url: URL?) -> Bool {
        guard let site = Self.site(of: url) else { return false }
        return sites.contains { site == $0 || site.hasSuffix("." + $0) }
    }

    func set(_ allowed: Bool, for url: URL?) {
        guard let site = Self.site(of: url) else { return }
        if allowed {
            if !contains(url) { sites.append(site) }
        } else {
            sites.removeAll { site == $0 || site.hasSuffix("." + $0) }
        }
        save()
    }

    func remove(_ site: String) {
        sites.removeAll { $0 == site }
        save()
    }

    func removeAll() {
        sites = []
        save()
    }

    private func save() { defaults?.set(sites, forKey: SettingsKey.allowedSites) }
}
