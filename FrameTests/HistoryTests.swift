import Foundation
import Testing
import WebKit
@testable import Frame

struct HistoryTests {
    private let page = URL(string: "https://example.com/a")!
    private let other = URL(string: "https://example.org/b")!
    private let now = Date.now

    @Test func oneEntryForEachPageAndDay() async {
        let history = History(file: nil)
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now)!
        history.record(page, title: "Old", at: yesterday)
        history.record(page, title: "First", at: now.addingTimeInterval(-60))
        history.record(other, title: "Other", at: now.addingTimeInterval(-30))
        history.record(page, title: "Latest", at: now)
        let entries = await history.entries()
        #expect(entries.map(\.title) == ["Latest", "Other", "Old"])
        #expect(entries.first?.date.timeIntervalSince1970 == now.timeIntervalSince1970)
    }

    @Test func titlesArriveLater() async {
        let history = History(file: nil)
        history.record(page, title: "")
        history.setTitle("Page", of: page)
        history.setTitle("", of: page) // a page without one keeps what it had
        #expect(await history.entries().map(\.title) == ["Page"])
    }

    @Test func onlyPagesThatCanBeOpenedAgain() async {
        let history = History(file: nil)
        history.record(URL(string: "http://example.com/")!, title: "Plain")
        history.record(URL(string: "about:blank")!, title: "Blank")
        history.record(URL(string: "https://me:secret@example.com/x")!, title: "Signed in")
        #expect(await history.entries().map(\.url.absoluteString) == ["https://example.com/x"])
    }

    @Test func searchesTitlesAndAddresses() async {
        let history = History(file: nil)
        history.record(page, title: "Weather Forecast")
        history.record(other, title: "100% Off_Sale")
        #expect(await history.entries(matching: "weather").map(\.url) == [page])
        #expect(await history.entries(matching: "EXAMPLE.ORG").map(\.url) == [other])
        #expect(await history.entries(matching: "%").map(\.url) == [other]) // literally
        #expect(await history.entries(matching: "o_f").isEmpty) // `_` isn't a wildcard, or it would find "Off"
        #expect(await history.entries(matching: "  weather ").map(\.url) == [page])
    }

    @Test func removing() async {
        let history = History(file: nil)
        history.record(page, title: "A", at: now.addingTimeInterval(-2 * 60 * 60))
        history.record(page, title: "A", at: now.addingTimeInterval(-3 * 24 * 60 * 60))
        history.record(other, title: "B", at: now.addingTimeInterval(-90 * 60))
        history.record(other, title: "B", at: now)
        await history.remove(since: now.addingTimeInterval(-60 * 60))
        #expect(await history.entries().map(\.title) == ["B", "A", "A"])
        await history.remove(page) // every day's
        #expect(await history.entries().map(\.title) == ["B"])
        await history.remove(since: .distantPast)
        #expect(await history.entries().isEmpty)
    }

    @Test func oldVisitsGo() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite")
        do {
            let history = History(file: file)
            history.record(page, title: "Old", at: now.addingTimeInterval(-History.keepsFor - 60))
            history.record(other, title: "Recent", at: now.addingTimeInterval(-History.keepsFor + 60 * 60))
            #expect(await history.entries().count == 2)
        }
        #expect(await History(file: file).entries().map(\.title) == ["Recent"])
    }

    @Test func aDamagedFileIsReplaced() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite")
        try Data("not a database".utf8).write(to: file)
        let history = History(file: file)
        history.record(page, title: "A")
        #expect(await history.entries().count == 1)
    }

    // MARK: Tabs

    @MainActor
    private func load(_ html: String, at url: URL, in tab: BrowserTab, until title: String) async throws {
        tab.webView?.loadSimulatedRequest(URLRequest(url: url), responseHTML: html)
        for _ in 0..<200 where tab.title != title || tab.isLoading { try await Task.sleep(for: .milliseconds(25)) }
        try #require(tab.title == title)
    }

    @MainActor
    @Test func tabsRecordWhatTheyShow() async throws {
        await ContentBlocker.shared.prepare()
        let history = History(file: nil)
        let context = BrowsingContext(
            isPrivate: false, dataStore: .nonPersistent(), exceptions: SiteExceptions(defaults: nil), downloads: DownloadList(),
            history: history)
        let tab = BrowserTab(context: context)
        try await load("<!doctype html><title>First</title>", at: page, in: tab, until: "First")
        try await load("<!doctype html><title>Second</title>", at: other, in: tab, until: "Second")
        // The page moves to another view by itself, as many apps do, then names it.
        _ = try await tab.webView?.callAsyncJavaScript(
            "history.pushState({}, '', '/view'); document.title = 'View'", arguments: [:], in: nil, contentWorld: .page)
        for _ in 0..<200 where tab.title != "View" { try await Task.sleep(for: .milliseconds(25)) }
        try await Task.sleep(for: .milliseconds(100))
        let entries = await history.entries()
        #expect(entries.map(\.url.absoluteString) == ["https://example.org/view", "https://example.org/b", "https://example.com/a"])
        #expect(entries.map(\.title) == ["View", "Second", "First"], "\(entries)")
        tab.shutDown()
    }

    @MainActor
    @Test func privateWindowsKeepNoHistory() {
        let context = BrowsingContext(
            isPrivate: true, dataStore: .nonPersistent(), exceptions: SiteExceptions(defaults: nil), downloads: DownloadList(),
            history: History(file: nil))
        #expect(context.history == nil)
        #expect(BrowsingContext.makePrivate().history == nil)
    }

    @MainActor
    @Test func theTestHostKeepsNothing() async {
        #expect(AppSettings.isTestHost)
    }
}
