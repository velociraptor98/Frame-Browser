import Foundation
import Testing
@testable import Frame

struct PagePolicyTests {
    @Test(arguments: [
        ("https://a.com", true, PagePolicy.Destination.web), ("http://a.com", true, .web), ("about:blank", true, .web),
        ("blob:https://a.com/1", true, .web), ("data:text/html,x", true, .blocked), ("data:text/html,x", false, .web),
        ("file:///etc/hosts", true, .blocked), ("FILE:///etc/hosts", false, .blocked),
        ("smb://server/share", false, .blocked), ("AFP://server", true, .blocked), ("ftp://host/f", true, .blocked),
        ("mailto:a@b.c", true, .otherApp), ("zoommtg://x", true, .otherApp), ("ssh://host", true, .otherApp),
    ])
    func destinations(address: String, isWholePage: Bool, expected: PagePolicy.Destination) {
        #expect(PagePolicy.destination(of: URL(string: address), isWholePage: isWholePage) == expected)
    }

    @Test(arguments: [
        ("attachment", true), ("Attachment; filename=\"a.html\"", true), ("  attachment ;filename=a", true), ("unknown", true),
        ("inline", false), ("inline; filename=a.pdf", false), ("filename=a.pdf", false), ("", false), (nil, false),
    ] as [(String?, Bool)])
    func attachments(header: String?, expected: Bool) throws {
        let response = try #require(HTTPURLResponse(
            url: URL(string: "https://a.com")!, statusCode: 200, httpVersion: nil,
            headerFields: header.map { ["content-disposition": $0] }))
        #expect(PagePolicy.isAttachment(response) == expected)
    }

    @Test(arguments: [
        ("https://bank.com/", "https://evil.com/", "https://evil.com/"),
        ("https://evil.com.bank.com/", "https://evil.com/", "https://evil.com/"),
        ("https://evil.com:8443/", "https://evil.com/", "https://evil.com/"),
        ("https://evil.com/other#x", "https://evil.com/", "https://evil.com/other#x"),
        ("https://EVIL.com/a", "https://evil.com/", "https://EVIL.com/a"),
        ("http://evil.com/", "https://evil.com/", "https://evil.com/"),
        ("about:blank", "https://evil.com/", "https://evil.com/"),
        (nil, "https://evil.com/", "https://evil.com/"),
        ("https://bank.com/", nil, nil),
        ("https://bank.com/", "about:blank", "about:blank"),
    ] as [(String?, String?, String?)])
    func onlyTheSiteOnScreenIsShown(reported: String?, committed: String?, shown: String?) {
        #expect(PagePolicy.shownURL(
            reported: reported.flatMap(URL.init), committed: committed.flatMap(URL.init)) == shown.flatMap(URL.init))
    }

    @Test func dialogsCanBeSilenced() {
        var limiter = DialogLimiter()
        #expect(limiter.request(from: "a") == (true, false))
        #expect(limiter.request(from: "a") == (true, true))
        limiter.silence()
        #expect(limiter.request(from: "a") == (false, false))
        #expect(limiter.request(from: "b") == (true, false))
    }
}

/// With real pages: nothing here reaches the network, or needs it to answer.
@MainActor
struct AddressSpoofingTests {
    private func evilPage(_ script: String) async throws -> BrowserTab {
        await ContentBlocker.shared.prepare()
        let tab = BrowserTab(context: .makePrivate())
        tab.webView?.loadSimulatedRequest(
            URLRequest(url: URL(string: "https://evil.example/")!),
            responseHTML: "<!doctype html><title>evil</title><script>\(script)</script>")
        for _ in 0..<100 where tab.title != "evil" { try await Task.sleep(for: .milliseconds(20)) }
        #expect(tab.displayAddress == "evil.example")
        return tab
    }

    @Test func aPageCannotShowAnotherSitesAddress() async throws {
        // Documentation address: never answers.
        let tab = try await evilPage("setTimeout(() => location = 'https://192.0.2.1/', 100)")
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(25))
            if tab.loadError != nil { break } // then Frame's own page is on screen
            #expect(tab.displayAddress == "evil.example")
        }
        tab.shutDown()
    }

    @Test func whatTheUserAskedForHasNoLockUntilItArrives() async throws {
        let tab = try await evilPage("")
        tab.open(.visit(URL(string: "https://192.0.2.1/")!))
        #expect(tab.displayAddress == "192.0.2.1")
        #expect(tab.security == .none)
        tab.stop()
        for _ in 0..<100 where tab.displayAddress != "evil.example" { try await Task.sleep(for: .milliseconds(20)) }
        #expect(tab.displayAddress == "evil.example")
        tab.shutDown()
    }

    @Test func aPageCannotHideBehindWhatTheUserAskedFor() async throws {
        let tab = try await evilPage("setTimeout(() => location = 'https://192.0.2.2/', 300)")
        tab.open(.visit(URL(string: "https://192.0.2.1/")!))
        try await Task.sleep(for: .milliseconds(900))
        if tab.loadError == nil { #expect(tab.displayAddress != "192.0.2.2") }
        tab.shutDown()
    }
}
