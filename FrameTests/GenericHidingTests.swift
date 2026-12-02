import Foundation
import Testing
import WebKit
@testable import Frame

@MainActor
struct GenericHidingTests {
    private static let names: Set<String> = [".ad-box", "#ad_top", ".Banner", ".late", ".framed", ".forced"]

    /// With nothing but the script, so that no rule can do its work.
    private func page(_ html: String, names: Set<String> = names, filtering: Set<String>? = nil) async throws -> WKWebView {
        let hiding = GenericHiding(names: names)
        let source = GenericHiding(names: filtering ?? names).makeScript()
        let configuration = BrowsingContext.makePrivate().makeConfiguration()
        HidingScript(hiding, source: source).add(to: configuration.userContentController)
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 400), configuration: configuration)
        webView.loadSimulatedRequest(
            URLRequest(url: URL(string: "https://frame-test.example/")!),
            responseHTML: "<!doctype html><title>loading</title>\(html)<script>onload = () => document.title = 'done'</script>")
        for _ in 0..<200 where webView.title != "done" { try await Task.sleep(for: .milliseconds(25)) }
        #expect(webView.title == "done")
        return webView
    }

    private func run(_ script: String, in webView: WKWebView) async throws -> String {
        try #require(await webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page) as? String)
    }

    private func displays(_ selectors: [String], in webView: WKWebView) async throws -> [String] {
        let list = selectors.map { "'\($0)'" }.joined(separator: ",")
        return try await run("return [\(list)].map(s => getComputedStyle(document.querySelector(s)).display).join(' ')", in: webView)
            .split(separator: " ").map(String.init)
    }

    @Test nonisolated func namesOnly() {
        for name in [".a", "#a", "._a-1", ".aB9"] { #expect(GenericHiding.isName(name)) }
        for other in ["", ".", "a", ".a .b", ".a.b", ".a:hover", ".1a", ".-a", ".é", "#a[b]", ".a>b", ".a,.b"] { #expect(!GenericHiding.isName(other)) }
    }

    @Test nonisolated func filterKnowsEveryName() async throws {
        let texts = BlockingLevel.strict.lists.compactMap(\.bundledText)
        let hiding = FilterConverter.convert(texts).hiding
        #expect(hiding.names.count > 30_000)
        #expect(hiding.sparedDomains.count + hiding.sparedPages.count > 100)
        let filter = hiding.makeFilter()
        #expect(hiding.names.allSatisfy { GenericHiding.filter(filter, mayContain: $0) })
        let wrong = (0..<200_000).count { GenericHiding.filter(filter, mayContain: ".frame-test-\($0)") }
        #expect(wrong < 40) // about 4 expected
    }

    @Test func hidesWhatIsListedAndNothingElse() async throws {
        let webView = try await page("""
            <p class="x ad-box
            y">1</p><p id="ad_top">2</p><p class="Banner">3</p>
            <p class="banner">4</p><p id="ad-box">5</p><p class="ad-boxes">6</p><p class="é 😀" id="ü">7</p>
            <svg class="ad-box"></svg><form id="f"><input name="id"></form>
            """)
        #expect(try await displays([".x", "#ad_top", ".Banner", ".banner", "#ad-box", ".ad-boxes", "#ü", "svg"], in: webView)
            == ["none", "none", "none", "block", "block", "block", "block", "none"])
    }

    @Test func hidesWhatComesLater() async throws {
        let webView = try await page("<div id=a></div><p id=b>b</p><div id=c></div>")
        let result = try await run("""
            a.innerHTML = '<section><p class="late">1</p></section>';
            b.className = 'late';
            const t = document.createElement('p'); t.textContent = 'x'; c.append(t); t.id = 'ad_top';
            await new Promise(r => setTimeout(r, 0));
            return [document.querySelector('section .late'), b, t].map(e => getComputedStyle(e).display).join(' ')
            """, in: webView)
        #expect(result == "none none none")
    }

    /// Before it could be drawn even once.
    @Test func hidesAtOnce() async throws {
        let webView = try await page("""
            <script>shown = []; new MutationObserver(() => requestAnimationFrame(() => {}));</script>
            <p class="ad-box" id="first">1</p>
            <script>Promise.resolve().then(() => shown.push(getComputedStyle(first).display))</script>
            """)
        #expect(try await run("return shown.join()", in: webView) == "none")
    }

    @Test func pagesCannotEasilyUndoIt() async throws {
        let webView = try await page("""
            <style>body #outer p.forced.forced { display: block !important }</style>
            <div id=outer><p class="forced">1</p></div><p class="ad-box">2</p><p id=more></p>
            """)
        #expect(try await displays([".forced", ".ad-box"], in: webView) == ["none", "none"])
        // Dropped by a page that sets its own, and back with the next change.
        _ = try await run("document.adoptedStyleSheets = []; more.textContent = 'x'; await new Promise(r => setTimeout(r, 0)); return ''", in: webView)
        #expect(try await displays([".forced", ".ad-box"], in: webView) == ["none", "none"])
        #expect(try await run("return typeof webkit === 'undefined' || !webkit.messageHandlers?.hiding ? 'none' : 'reachable'", in: webView) == "none")
    }

    @Test func hidesInFrames() async throws {
        let webView = try await page("<iframe srcdoc=\"<!doctype html><p class='framed'>1</p>\"></iframe>")
        #expect(try await run("return getComputedStyle(frames[0].document.querySelector('p')).display + ''", in: webView) == "none")
    }

    /// The filter is wrong now and then. Here it knows a name that isn't listed.
    @Test func wrongMatchesAreShownAgain() async throws {
        let webView = try await page(
            "<p class='ad-box'>1</p><p class='innocent'>2</p>", filtering: Self.names.union([".innocent"]))
        var result: [String] = []
        for _ in 0..<40 where result != ["none", "block"] {
            try await Task.sleep(for: .milliseconds(25))
            result = try await displays([".ad-box", ".innocent"], in: webView)
        }
        #expect(result == ["none", "block"])
    }

    /// A name the filter seems to know that can't be a selector doesn't stop the others, nor hide more.
    @Test func namesThatAreNoSelectorsAreLeftAlone() async throws {
        let webView = try await page(
            "<p class='md:flex ad-box' id=one>1</p><p class='w-[2px]' id='x,body'>2</p><p class=late>3</p>",
            filtering: Self.names.union([".md:flex", ".w-[2px]", "#x,body"]))
        #expect(try await displays(["#one", ".late", "body"], in: webView) == ["none", "none", "block"])
    }

    /// What the script remembers is limited, and forgetting it changes nothing on the page.
    @Test func keepsHidingOnPagesThatNeverRunOutOfNames() async throws {
        let webView = try await page(
            "<p class='ad-box'>1</p><p class='innocent'>2</p><i id=i></i><p id=late>3</p>", filtering: Self.names.union([".innocent"]))
        let result = try await run("""
            for (let round = 0; round < 25; round++) {
                for (let n = 0; n < 1000; n++) { const e = document.createElement('b'); e.className = 'n' + round + '-' + n; i.append(e); }
                await new Promise(r => setTimeout(r, 0));
                i.replaceChildren();
            }
            await new Promise(r => setTimeout(r, 300));
            late.className = 'ad-box late';
            const again = document.createElement('p'); again.className = 'innocent'; document.body.append(again);
            await new Promise(r => setTimeout(r, 0));
            return [...document.querySelectorAll('p')].map(e => getComputedStyle(e).display).join(' ')
            """, in: webView)
        #expect(result == "none block none block")
    }

    @Test func respectsStrictContentPolicies() async throws {
        let webView = try await page("<meta http-equiv=Content-Security-Policy content=\"style-src 'none'\"><p class='ad-box'>1</p>")
        #expect(try await displays([".ad-box"], in: webView) == ["none"])
    }

    @Test(arguments: [
        ("https://a.example/", true), ("https://www.a.example/x", true), ("https://nota.example/", false),
        ("https://b.example/", false), ("https://c.example/app/1", true), ("https://c.example/", false), ("https://d.co.uk/", true),
    ])
    func sparesPages(address: String, spared: Bool) {
        let hiding = FilterConverter.convert(["@@*$generichide,domain=a.example|d.*\n@@||c.example/app/$generichide\n@@||b.example/x.js$script"]).hiding
        #expect(HidingScript(hiding, source: "").spares(URL(string: address)) == spared)
    }

    /// Through the tab: spared sites and sites without blocking get no script, others do.
    @Test func followsTheSite() async throws {
        let spared = try #require(URL(string: "https://accounts.google.com/")) // in the lists
        let context = BrowsingContext.makePrivate()
        let off = URL(string: "https://off.example/")!
        context.exceptions.set(true, for: off)
        let tab = BrowserTab(context: context)
        #expect(await tab.prepare())
        let controller = try #require(tab.webView?.configuration.userContentController)
        for (url, count) in [(URL(string: "https://frame-test.example/")!, 1), (spared, 0), (off, 0), (URL(string: "https://x.example/")!, 1)] {
            tab.installRules(for: url)
            #expect(controller.userScripts.count == count, "\(url)")
        }
        tab.shutDown()
    }
}
