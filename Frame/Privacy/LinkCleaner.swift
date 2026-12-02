import Foundation

/// Takes tracking parameters out of the addresses of pages: the identifiers ad networks and mailing
/// tools add to a link so that a click can be traced back to a person or a campaign.
///
/// Only names that are used for nothing else, so no page that needs its parameters loses them.
/// Affiliate codes stay too, as removing them takes money from whoever shared the link.
nonisolated enum LinkCleaner {
    /// Campaign tags, whatever comes after: `utm_source`, `utm_medium`, `utm_id` …
    static let prefixes = ["utm_"]

    static let names: Set<String> = [
        // Ad clicks: Google, Microsoft, Meta, X, TikTok, LinkedIn, Pinterest, Yandex
        "gclid", "gclsrc", "dclid", "gbraid", "wbraid", "gad_source", "srsltid",
        "msclkid", "fbclid", "igshid", "igsh", "twclid", "ttclid", "li_fat_id", "epik", "yclid", "ysclid",
        // Mailing tools: Mailchimp, HubSpot, Marketo, Vero, Olytics, Drip
        "mc_cid", "mc_eid", "_hsenc", "_hsmi", "__hssc", "__hstc", "__hsfp", "hsctatracking",
        "mkt_tok", "vero_id", "vero_conv", "oly_anon_id", "oly_enc_id", "__s",
        // Analytics that follow people from site to site
        "_gl", "_openstat", "wickedid", "rb_clickid", "s_cid",
    ]

    /// The address without its tracking parameters, or `nil` if it has none. The rest of the query
    /// stays as it was written, in its order.
    static func cleaned(_ url: URL) -> URL? {
        guard ["http", "https"].contains(url.scheme?.lowercased()),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let query = parts.percentEncodedQuery else { return nil }
        let fields = query.split(separator: "&", omittingEmptySubsequences: false)
        let kept = fields.filter { !isTracking($0) }
        guard kept.count < fields.count else { return nil }
        parts.percentEncodedQuery = kept.isEmpty ? nil : kept.joined(separator: "&")
        return parts.url
    }

    private static func isTracking(_ field: Substring) -> Bool {
        let rawName = field.prefix { $0 != "=" }
        let name = (rawName.removingPercentEncoding ?? String(rawName)).lowercased()
        return names.contains(name) || prefixes.contains { name.hasPrefix($0) && name.count > $0.count }
    }
}
