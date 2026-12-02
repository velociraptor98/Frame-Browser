import AppKit
import Foundation
import Testing
@testable import Frame

@MainActor
struct FindInPageTests {
    @Test func showsAndHidesTheFindBar() async throws {
        await ContentBlocker.shared.prepare()
        let tab = BrowserTab(context: .makePrivate())
        tab.webView?.loadSimulatedRequest(
            URLRequest(url: URL(string: "https://site.example/")!), responseHTML: "<!doctype html><title>site</title><p>needle</p>")
        for _ in 0..<100 where tab.title != "site" { try await Task.sleep(for: .milliseconds(20)) }
        let page = try #require(tab.pageView)
        #expect(!page.isFindBarVisible)
        tab.find(.showFindInterface)
        #expect(page.isFindBarVisible)
        #expect(page.findBarView?.superview != nil)
        tab.find(.hideFindInterface)
        #expect(!page.isFindBarVisible)
        #expect(page.findBarView?.superview == nil)
        tab.find(.showFindInterface) // and again
        #expect(page.isFindBarVisible)
        tab.shutDown()
    }

    /// The window's top edge is its title bar, where macOS takes a click for a drag of the window
    /// before a view sees it: there, the find bar's arrows did nothing. A click made in Frame's own
    /// process would skip that step, so this checks where the bar is instead.
    @Test func staysOutOfTheTitleBar() async throws {
        await ContentBlocker.shared.prepare()
        let tab = BrowserTab(context: .makePrivate())
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let page = try #require(tab.pageView)
        window.contentView?.addSubview(page)
        page.frame = window.contentView!.bounds
        tab.webView?.loadSimulatedRequest(
            URLRequest(url: URL(string: "https://site.example/")!), responseHTML: "<!doctype html><title>site</title><p>needle</p>")
        for _ in 0..<100 where tab.title != "site" { try await Task.sleep(for: .milliseconds(20)) }
        tab.find(.showFindInterface)

        let card = try #require(page.findBarView?.superview)
        let top = page.isFlipped ? card.frame.minY : page.bounds.maxY - card.frame.maxY
        #expect(top + Metrics.gap >= WindowChrome.titlebarHeight) // the page starts a gap below the window's top
        #expect(top >= Metrics.toolbarInset + Metrics.toolbarHeight) // and the toolbar doesn't cover it
        #expect(!card.mouseDownCanMoveWindow)
        tab.shutDown()
    }

    @Test func notOnTheStartPage() {
        let tab = BrowserTab(context: .makePrivate())
        tab.find(.showFindInterface)
        #expect(tab.pageView?.isFindBarVisible == false)
        tab.shutDown()
    }
}
