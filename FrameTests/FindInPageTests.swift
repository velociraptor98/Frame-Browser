import AppKit
import Foundation
import Testing
import WebKit
@testable import Frame

/// With real pages: what is found, and that it shows.
@MainActor
struct FindInPageTests {
    private static let text = """
        <p id=s>one needle</p><p>two Nee<b>dle</b></p><p>NEEDLE three</p>
        <p hidden>needle</p><p style="visibility:hidden">needle</p><script>// needle</script><textarea>needle</textarea>
        <p>nee</p><p>dle</p><p>nee<br>dle</p><p>a   needle&nbsp;b</p>
        """

    private func page(_ html: String = text, title: String = "site") async throws -> BrowserTab {
        await ContentBlocker.shared.prepare()
        let tab = BrowserTab(context: .makePrivate())
        let pageView = try #require(tab.pageView), webView = try #require(tab.webView)
        pageView.frame = NSRect(x: 0, y: 0, width: 500, height: 400)
        webView.frame = pageView.bounds
        load(html, title: title, in: tab)
        for _ in 0..<100 where tab.title != title { try await Task.sleep(for: .milliseconds(20)) }
        try #require(tab.title == title)
        return tab
    }

    private func load(_ html: String, title: String, in tab: BrowserTab) {
        tab.webView?.loadSimulatedRequest(
            URLRequest(url: URL(string: "https://\(title).example/")!),
            responseHTML: "<!doctype html><title>\(title)</title><body style='margin:0;background:white'>\(html)")
    }

    private func search(_ query: String, in tab: BrowserTab) async -> PageFind.Result? {
        tab.finding.query = query
        return await tab.finding.update(.search)
    }

    private func inPage(_ script: String, _ tab: BrowserTab) async throws -> Any? {
        try await tab.webView?.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)
    }

    /// How many highlights the page has. Each world keeps its own copy of `CSS.highlights`, filled
    /// when the world first reads it and not told of changes made from another world, so it is read
    /// from a world new each time.
    private func highlightCount(_ tab: BrowserTab) async throws -> Int? {
        let world = WKContentWorld.world(name: "FindInPageTests-\(UUID().uuidString)")
        return try await tab.webView?.callAsyncJavaScript("return CSS.highlights.size", arguments: [:], in: nil, contentWorld: world) as? Int
    }

    @Test func findsTheTextAsItReads() async throws {
        let tab = try await page()
        // Across elements and in any case; not hidden, in scripts or fields, nor across paragraphs or lines.
        #expect(await search("needle", in: tab)?.count == 4)
        #expect(await search("NEEDLE  b", in: tab)?.count == 1) // white space as it reads
        #expect(await search("needlex", in: tab)?.count == 0)
        tab.shutDown()
    }

    @Test func goesFromMatchToMatchAndRoundAgain() async throws {
        let tab = try await page()
        tab.finding.show()
        var indexes = [await search("needle", in: tab)?.index]
        for _ in 0..<4 { indexes.append(await tab.finding.update(.step(1))?.index) }
        indexes.append(await tab.finding.update(.step(-1))?.index)
        #expect(indexes == [1, 2, 3, 4, 1, 4])
        tab.shutDown()
    }

    /// In a picture of the page: the current match in orange, the others in yellow.
    @Test func matchesShowOnThePage() async throws {
        let tab = try await page("<p style='font:40px sans-serif;margin:0'>needle and needle</p>")
        func colours() async throws -> (orange: Int, yellow: Int) {
            let image = try #require(try await tab.webView?.takeSnapshot(configuration: nil))
            let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            var count = (orange: 0, yellow: 0)
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                for y in stride(from: 0, to: bitmap.pixelsHigh / 3, by: 2) {
                    guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                    if c.redComponent > 0.9, (0.45...0.75).contains(c.greenComponent), c.blueComponent < 0.35 { count.orange += 1 }
                    if c.redComponent > 0.95, (0.85...0.96).contains(c.greenComponent), (0.4...0.7).contains(c.blueComponent) { count.yellow += 1 }
                }
            }
            return count
        }
        let before = try await colours()
        #expect(before.orange == 0 && before.yellow == 0)
        #expect(await search("needle", in: tab)?.count == 2)
        let after = try await colours()
        #expect(after.orange > 100)
        #expect(after.yellow > 100)
        tab.shutDown()
    }

    @Test func closingTakesTheHighlightsAwayAndSelectsTheMatch() async throws {
        let tab = try await page()
        tab.finding.show()
        _ = await search("needle", in: tab)
        _ = await tab.finding.update(.step(1))
        #expect(try await highlightCount(tab) == 2)
        tab.finding.hide()
        await tab.finding.update(.close)
        #expect(!tab.finding.isShown)
        #expect(try await highlightCount(tab) == 0)
        #expect(try await inPage("return getSelection().toString()", tab) as? String == "Needle")
        tab.shutDown()
    }

    @Test func aNewPageIsSearchedAgain() async throws {
        let tab = try await page()
        tab.finding.show()
        #expect(await search("needle", in: tab)?.count == 4)
        load("<p>needle</p><p>needle</p>", title: "other", in: tab)
        for _ in 0..<100 where tab.finding.result?.count != 2 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(tab.finding.result?.count == 2)
        tab.shutDown()
    }

    @Test func usesTheSelection() async throws {
        let tab = try await page()
        _ = try await inPage("getSelection().selectAllChildren(document.getElementById('s'))", tab)
        await tab.finding.useSelection()
        #expect(tab.finding.query == "one needle")
        tab.shutDown()
    }

    @Test func pagesCannotSeeIt() async throws {
        let tab = try await page()
        _ = await search("needle", in: tab)
        #expect(try await inPage("return typeof frameFind", tab) as? String == "undefined")
        tab.shutDown()
    }

    @Test func notOnTheStartPage() {
        let tab = BrowserTab(context: .makePrivate())
        tab.showFind()
        #expect(!tab.finding.isShown)
        tab.shutDown()
    }

    /// The window's top edge is its title bar, where macOS takes a click for a drag of the window
    /// before a button sees it; the toolbar comes down over the top of the page.
    @Test func staysOutOfTheTitleBarAndTheToolbar() {
        #expect(FindBar.top + Metrics.gap >= WindowChrome.titlebarHeight)
        #expect(FindBar.top >= Metrics.toolbarInset + Metrics.toolbarHeight)
    }
}
