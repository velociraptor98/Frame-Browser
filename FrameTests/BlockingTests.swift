import Foundation
import Testing
import WebKit
@testable import Frame

@MainActor
struct BlockingTests {
    private struct Rule: Decodable {
        struct Trigger: Decodable {
            var urlFilter: String
            var resourceType: [String]?
            var loadType: [String]?
            var loadContext: [String]?
            var ifDomain: [String]?
            var unlessDomain: [String]?
            var ifTopURL: [String]?

            enum CodingKeys: String, CodingKey {
                case urlFilter = "url-filter", resourceType = "resource-type", loadType = "load-type"
                case loadContext = "load-context", ifDomain = "if-domain", unlessDomain = "unless-domain", ifTopURL = "if-top-url"
            }
        }
        struct Action: Decodable { var type: String; var selector: String? }
        var trigger: Trigger
        var action: Action
    }

    /// Without the two rules that spare navigations.
    private func convert(_ lines: String) throws -> [Rule] {
        try FilterConverter.convert([lines]).lists.flatMap { try JSONDecoder().decode([Rule].self, from: Data($0.utf8)) }
            .filter { !($0.trigger.urlFilter == ".*" && $0.trigger.ifTopURL == nil && $0.trigger.ifDomain == nil && $0.action.type == "ignore-previous-rules") }
    }

    private func matches(_ pattern: String, _ address: String) -> Bool {
        guard let filter = FilterConverter.urlFilter(pattern[...]) else { return false }
        return address.range(of: filter, options: [.regularExpression, .caseInsensitive]) != nil
    }

    @Test(arguments: [
        ("||ads.example^", "https://ads.example/a.js", true),
        ("||ads.example^", "https://x.ads.example/", true),
        ("||ads.example^", "https://ads.example:8080/", true),
        ("||ads.example^", "https://notads.example/", false),
        ("||ads.example^", "https://ads.example.com/", false),
        ("||ads.example^", "https://good.example/?u=//ads.example/", false),
        ("||a.example/ad^", "https://a.example/ad", true),
        ("||a.example/ad^", "https://a.example/ad?x", true),
        ("||a.example/ad^", "https://a.example/adverb", false),
        ("|https://a.example/", "https://a.example/x", true),
        ("|https://a.example/", "https://b.example/?https://a.example/", false),
        ("/banner.gif|", "https://a.example/banner.gif", true),
        ("/banner.gif|", "https://a.example/banner.gif?x", false),
        ("/ads/*/top.", "https://a.example/ads/1/top.png", true),
        ("a.b", "https://example/axb", false),
    ])
    func patterns(pattern: String, address: String, expected: Bool) {
        #expect(matches(pattern, address) == expected)
    }

    @Test func options() throws {
        let rules = try convert("||t.example^$script,third-party,domain=a.com|b.com")
        try #require(rules.count == 1)
        #expect(rules[0].trigger.resourceType == ["script"])
        #expect(rules[0].trigger.loadType == ["third-party"])
        #expect(rules[0].trigger.ifDomain == ["*a.com", "*b.com"])
    }

    @Test func excludedTypesAndDomains() throws {
        let rule = try #require(try convert("/ad.$~script,domain=~a.com").first)
        #expect(rule.trigger.resourceType?.contains("script") == false)
        #expect(rule.trigger.resourceType?.contains("image") == true)
        #expect(rule.trigger.unlessDomain == ["*a.com"])
    }

    @Test func exceptionsComeAfterBlocks() throws {
        #expect(try convert("@@||a.com/ad.js\n||a.com^").map(\.action.type) == ["block", "ignore-previous-rules"])
    }

    @Test func wholePagesAreOnlyBlockedWhenNamed() throws {
        let rules = try convert("||a.com^$document")
        try #require(rules.count == 1)
        #expect(rules[0].trigger.resourceType == ["document"])
        #expect(rules[0].trigger.loadContext == ["top-frame"])
    }

    @Test(arguments: [
        "||a.com^$redirect=noop.js", "||a.com^$csp=script-src 'none'", "||a.com^$removeparam=x", "||a.com^$domain=~b/c",
        "||ä.com/é", "a.com##+js(x)", "a.com#?#.x:-abp-has(y)", "a.com##.x:has-text(Ad)", "/a{3,}/$script", "/(a|b)/$script",
        "||a.com^$object", "! comment", "[Adblock Plus 2.0]", "",
    ])
    func unsupportedRulesAreDropped(line: String) throws {
        #expect(try convert(line).isEmpty)
    }

    @Test func hiding() throws {
        let lines = "##.name\n###id\n##.ad\n~a.com##.x\nb.com##.y\nc.*##.z\nd.com#@#.ad\ne.com,f.com##.w\ne.com#@#.w\n##.gone\n#@#.gone\n##.a .b\n##div.c\n##.é"
        // Plain names that apply everywhere are the script's; everything else stays a rule.
        #expect(FilterConverter.convert([lines]).hiding.names == [".name", "#id"])
        let rules = try convert(lines)
        let bySelector = Dictionary(uniqueKeysWithValues: rules.map { ($0.action.selector ?? "", $0.trigger) })
        #expect(Set(bySelector.keys) == [".ad", ".x", ".y", ".z", ".w", ".a .b", "div.c", ".é"])
        for selector in [".ad", ".x", ".a .b"] { #expect(bySelector[selector]?.loadContext == ["top-frame"]) }
        #expect(bySelector[".y"]?.loadContext == nil)
        #expect(bySelector[".ad"]?.unlessDomain == ["*d.com"])
        #expect(bySelector[".x"]?.unlessDomain == ["*a.com"])
        #expect(bySelector[".y"]?.ifDomain == ["*b.com"])
        #expect(bySelector[".z"]?.ifTopURL?.count == 1)
        #expect(bySelector[".w"]?.ifDomain == ["*f.com"])
    }

    @Test func exceptionsNeverApplyEverywhere() throws {
        let rules = try convert("##.a .b\n@@*$generichide,domain=a.com|b.com\n@@*$generichide\n@@||c.com^$generichide\n@@*$document,domain=~d.com")
        let exceptions = rules.filter { $0.action.type == "ignore-previous-rules" }
        #expect(exceptions.count == 2)
        #expect(exceptions.contains { $0.trigger.ifDomain == ["*a.com", "*b.com"] })
        #expect(exceptions.contains { $0.trigger.ifTopURL?.count == 1 })
    }

    @Test func longListsAreSplitAndKeepTheirExceptions() {
        let lines = (0..<25).map { "||a\($0).com^" }.joined(separator: "\n") + "\n@@||ok.com^"
        let output = FilterConverter.convert([lines], maximumRules: 13)
        #expect(output.lists.count == 3)
        #expect(output.lists.allSatisfy { $0.contains("ok") })
    }

    @Test func strictIsTheDefault() throws {
        let defaults = try #require(UserDefaults(suiteName: "FrameTests.strict"))
        defaults.removePersistentDomain(forName: "FrameTests.strict")
        #expect(AppSettings.blockingLevel(in: defaults) == .strict)
        #expect(BlockingLevel.strict.lists == FilterList.allCases)
    }

    @Test(arguments: FilterList.allCases)
    func bundledListsAreUsable(list: FilterList) throws {
        #expect(FilterList.isPlausible(try #require(list.bundledText)))
    }

    /// WebKit rejects a whole list for one bad rule.
    @Test func webKitAcceptsTheBundledLists() async throws {
        await ContentBlocker.shared.prepare()
        #expect(ContentBlocker.shared.state == .ready)
        #expect(ContentBlocker.shared.enforcesHTTPS)
    }

    /// The whole chain, with the bundled lists, in a page. Compiling isn't proof: one exception
    /// that is too broad turns everything off.
    @Test func hidesAdsInARealPage() async throws {
        let tab = BrowserTab(context: .makePrivate())
        await ContentBlocker.shared.prepare()
        tab.webView?.loadSimulatedRequest(
            URLRequest(url: URL(string: "https://frame-test.example/")!),
            responseHTML: "<!doctype html><p class='AdSense'>ad</p><p id='cookie-law-note'>cookies</p><p id='text'>text</p>")
        let script = "return ['.AdSense', '#cookie-law-note', '#text'].map(s => getComputedStyle(document.querySelector(s)).display).join(' ')"
        var result: String?
        for _ in 0..<200 where result == nil {
            try await Task.sleep(for: .milliseconds(50))
            result = try? await tab.webView?.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .defaultClient) as? String
        }
        #expect(result == "none none block")
        tab.shutDown()
    }

    /// What the shield counts comes from WebKit through a method that isn't public, so this would
    /// show a macOS that stopped calling it.
    @Test func countsWhatItBlocksOnAPage() async throws {
        let tab = BrowserTab(context: .makePrivate())
        await ContentBlocker.shared.prepare()
        tab.webView?.loadSimulatedRequest(
            URLRequest(url: URL(string: "https://frame-test.example/")!),
            responseHTML: """
                <!doctype html>
                <script src="https://www.google-analytics.com/analytics.js"></script>
                <script src="https://www.google-analytics.com/gtag.js"></script>
                <img src="http://plain.example/a.png">
                <script>onload = () => document.title = 'done'</script>
                """)
        for _ in 0..<200 where tab.title != "done" { try await Task.sleep(for: .milliseconds(25)) }
        try #require(tab.title == "done")
        // The plain HTTP image is blocked too, but by the HTTPS rule, which isn't counted.
        #expect(tab.blocked.requests == 2)
        #expect(tab.blocked.domains == ["google-analytics.com"])

        tab.webView?.loadSimulatedRequest(
            URLRequest(url: URL(string: "https://frame-test.example/next")!), responseHTML: "<!doctype html><title>next</title>")
        for _ in 0..<200 where tab.title != "next" { try await Task.sleep(for: .milliseconds(25)) }
        #expect(tab.blocked == BlockedCount())
        tab.shutDown()
    }

    @Test nonisolated func countsEachRequestOnce() {
        let tracker = URL(string: "https://www.tracker.example/p.gif")!
        var count = BlockedCount()
        count.record(tracker, list: "a-0")
        count.record(tracker, list: "a-1") // the same request, by another list
        #expect(count.requests == 1)
        count.record(tracker, list: "a-0") // the page asked again
        count.record(URL(string: "https://ads.example/x.js")!, list: "a-1")
        #expect(count.requests == 3)
        #expect(count.domains == ["tracker.example", "ads.example"])
    }

    @Test func rejectsDamagedDownloads() {
        #expect(!FilterList.isPlausible("<html>503</html>"))
        #expect(!FilterList.isPlausible("[Adblock Plus 2.0]\n! Version: 1\n||a.com^"))
    }

    @Test func siteExceptions() throws {
        let defaults = try #require(UserDefaults(suiteName: "FrameTests.sites"))
        defaults.removePersistentDomain(forName: "FrameTests.sites")
        let exceptions = SiteExceptions(defaults: defaults)
        let page = URL(string: "https://www.example.com/a")!
        exceptions.set(true, for: page)
        #expect(exceptions.contains(page))
        #expect(exceptions.contains(URL(string: "https://shop.example.com")))
        #expect(!exceptions.contains(URL(string: "https://notexample.com")))
        #expect(SiteExceptions(defaults: defaults).contains(page))
        exceptions.set(false, for: page)
        #expect(!exceptions.contains(page))
    }
}
