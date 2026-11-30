import Foundation
import Testing
@testable import Frame

struct AddressResolverTests {
    let resolver = AddressResolver()

    @Test(arguments: [
        ("example.com", "https://example.com"),
        ("  example.com/path?q=1#top ", "https://example.com/path?q=1#top"),
        ("news.ycombinator.com", "https://news.ycombinator.com"),
        ("example.com:8443", "https://example.com:8443"),
        ("example.com:443", "https://example.com:443"),
        ("https://example.com", "https://example.com"),
        ("HTTPS://Example.com/A", "HTTPS://Example.com/A"),
        // Plain HTTP is never kept, not even for local hosts.
        ("http://example.com", "https://example.com"),
        ("http://example.com:80/a?b=c#d", "https://example.com/a?b=c#d"),
        ("HTTP://example.com:8080", "https://example.com:8080"),
        ("localhost", "https://localhost"),
        ("localhost:3000/app", "https://localhost:3000/app"),
        ("http://localhost:3000", "https://localhost:3000"),
        ("nas:8080", "https://nas:8080"),
        ("192.168.1.1", "https://192.168.1.1"),
        ("printer.local", "https://printer.local"),
        ("[::1]:8080", "https://[::1]:8080"),
        ("about:blank", "about:blank"),
    ])
    func addresses(input: String, url: String) {
        #expect(resolver.resolve(input) == .visit(URL(string: url)!))
    }

    @Test(arguments: [
        "swift concurrency", "weather", "what is example.com", "3.14", "1.2.3.4.5", "node.js",
        "me@example.com", "trusted.com@evil.com", "javascript:alert(1)", "data:text/html,hi",
        "file:///etc/passwd", "foo:bar", "example..com", "-bad.com", "example.com:99999", "http://",
    ])
    func searches(input: String) {
        guard case .search(let url, let query) = resolver.resolve(input) else {
            Issue.record("\(input) was not treated as a search"); return
        }
        #expect(query == input)
        #expect(url.asciiHost == "duckduckgo.com")
    }

    @Test func emptyInput() {
        #expect(resolver.resolve("") == nil)
        #expect(resolver.resolve("  \n ") == nil)
    }

    @Test func internationalDomain() {
        guard case .visit(let url) = resolver.resolve("münchen.de") else {
            Issue.record("not an address"); return
        }
        #expect(url.asciiHost == "xn--mnchen-3ya.de")
        #expect(url.absoluteString == "https://xn--mnchen-3ya.de")
    }
}

struct SearchProviderTests {
    @Test func encodesReservedCharacters() {
        #expect(SearchProvider().url(for: "c++ & c#")?.absoluteString
            == "https://duckduckgo.com/?q=c%2B%2B%20%26%20c%23")
    }

    @Test func customEngine() {
        let provider = SearchProvider(engine: .custom, customTemplate: "https://s.example/find?x=%s&l=en")
        #expect(provider.url(for: "a b")?.absoluteString == "https://s.example/find?x=a%20b&l=en")
        #expect(provider.displayName == "s.example")
    }

    @Test(arguments: ["", "https://s.example/", "http://s.example/?q=%s", "javascript:%s", "%s"])
    func invalidCustomEngineFallsBack(template: String) {
        #expect(!SearchProvider.isValid(template: template))
        let provider = SearchProvider(engine: .custom, customTemplate: template)
        #expect(provider.url(for: "a")?.asciiHost == "duckduckgo.com")
    }
}
