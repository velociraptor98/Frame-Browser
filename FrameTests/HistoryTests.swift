import Foundation
import SQLite3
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

    // MARK: On disk

    private func bytes(of file: URL) -> Data {
        ["", "-wal", "-shm"].reduce(into: Data()) { all, suffix in
            all += (try? Data(contentsOf: URL(fileURLWithPath: file.path() + suffix))) ?? Data()
        }
    }

    /// Removed means gone from the disk, not only from the list: SQLite would otherwise leave the
    /// old rows in free space and in its log.
    @Test func removedPagesLeaveNothingOnDisk() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite")
        let history = History(file: file)
        let marker = "secret-\(UUID().uuidString.prefix(8))"
        history.record(URL(string: "https://\(marker).example/")!, title: "Secret \(marker)")
        history.record(page, title: "Kept")
        _ = await history.entries()
        #expect(bytes(of: file).range(of: Data(marker.utf8)) != nil)
        await history.remove(URL(string: "https://\(marker).example/")!)
        #expect(bytes(of: file).range(of: Data(marker.utf8)) == nil)

        history.record(other, title: marker)
        _ = await history.entries()
        await history.remove(since: .distantPast)
        #expect(bytes(of: file).range(of: Data(marker.utf8)) == nil)
    }

    /// Written by the first version, which had no `pages`.
    @Test func anEarlierFileIsBroughtUpToDate() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite")
        var db: OpaquePointer?
        try #require(sqlite3_open(file.path(), &db) == SQLITE_OK)
        sqlite3_exec(db, """
            CREATE TABLE visits (id INTEGER PRIMARY KEY, url TEXT NOT NULL, title TEXT NOT NULL, date REAL NOT NULL);
            INSERT INTO visits (url, title, date) VALUES ('https://github.com/', 'GitHub', \(now.timeIntervalSince1970));
            """, nil, nil, nil)
        sqlite3_close(db)
        #expect(await History(file: file).suggestions(for: "git").map(\.title) == ["GitHub"])
    }

    /// Anything that can write the file could put any address in it.
    @Test func onlyAddressesThatCouldHaveBeenKeptAreOffered() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite")
        _ = await History(file: file).entries() // creates it
        var db: OpaquePointer?
        try #require(sqlite3_open(file.path(), &db) == SQLITE_OK)
        sqlite3_exec(db, """
            INSERT INTO visits (url, title, date) VALUES ('javascript:alert(1)', 'Bank', \(now.timeIntervalSince1970));
            INSERT INTO pages (url, title, visits, last) VALUES ('javascript:alert(1)', 'Bank', 1, \(now.timeIntervalSince1970));
            INSERT INTO pages (url, title, visits, last) VALUES ('file:///etc/passwd', 'Bank', 1, \(now.timeIntervalSince1970));
            """, nil, nil, nil)
        sqlite3_close(db)
        let history = History(file: file)
        #expect(await history.entries().isEmpty)
        #expect(await history.suggestions(for: "bank").isEmpty)
    }

    // MARK: Suggestions

    @Test func suggestsSitesThatStartWithWhatIsTyped() async {
        let history = History(file: nil)
        let day = 24.0 * 60 * 60
        // Visited more, but only mentions it.
        for hour in 0..<5 { history.record(URL(string: "https://news.example/about-github")!, title: "News", at: now.addingTimeInterval(-Double(hour) * 3600)) }
        history.record(URL(string: "https://www.github.com/apple/swift")!, title: "Swift", at: now.addingTimeInterval(-30 * day))
        history.record(URL(string: "https://github.com/")!, title: "GitHub", at: now.addingTimeInterval(-day))
        history.record(URL(string: "https://github.com/")!, title: "GitHub", at: now)
        let urls = await history.suggestions(for: "git").map(\.url.absoluteString)
        #expect(urls == ["https://github.com/", "https://www.github.com/apple/swift", "https://news.example/about-github"])
    }

    @Test func recentVisitsCountForMore() async {
        let history = History(file: nil)
        let day = 24.0 * 60 * 60
        for days in 100..<106 { history.record(URL(string: "https://example.com/old")!, title: "Docs old", at: now.addingTimeInterval(-Double(days) * day)) }
        history.record(URL(string: "https://example.com/new")!, title: "Docs new", at: now)
        #expect(await history.suggestions(for: "docs").map(\.title) == ["Docs new", "Docs old"]) // 4 against 6 × 0.3
    }

    @Test func everyWordMustMatch() async {
        let history = History(file: nil)
        history.record(URL(string: "https://swift.org/documentation")!, title: "Documentation")
        history.record(URL(string: "https://swift.org/blog")!, title: "Blog")
        #expect(await history.suggestions(for: "swift docu").map(\.title) == ["Documentation"])
        #expect(await history.suggestions(for: "   ").isEmpty)
        #expect(await history.suggestions(for: "100%").isEmpty)
    }

    @Test func theTypedAddressIsntSuggestedTwice() {
        let entries = ["https://www.github.com/", "https://github.com/apple", "https://GitHub.com"].map {
            HistoryEntry(url: URL(string: $0)!, title: "", date: now)
        }
        let rows = Suggestion.list(for: .visit(URL(string: "https://github.com")!), pages: entries)
        #expect(rows.map(\.action.url.absoluteString) == ["https://github.com", "https://github.com/apple"])
        // A search keeps them all.
        let search = AddressAction.search(URL(string: "https://duckduckgo.com/?q=github")!, query: "github")
        #expect(Suggestion.list(for: search, pages: entries).count == 4)
    }

    @Test func addressesAreShownWithoutTheirScheme() {
        #expect(Suggestion.shown(URL(string: "https://www.github.com/")!) == "github.com")
        #expect(Suggestion.shown(URL(string: "https://example.com:8443/a/b?c=d#e")!) == "example.com:8443/a/b?c=d#e")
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
        try await Task.sleep(for: .milliseconds(1300)) // a view is kept once it has stayed a second
        // A page that changes its address over and over adds only where it stops.
        _ = try await tab.webView?.callAsyncJavaScript(
            "for (let i = 0; i < 50; i++) history.pushState({}, '', '/spam' + i)", arguments: [:], in: nil, contentWorld: .page)
        try await Task.sleep(for: .milliseconds(1300))
        let entries = await history.entries()
        #expect(entries.map { $0.url.path() } == ["/spam49", "/view", "/b", "/a"])
        #expect(entries.map(\.title) == ["View", "View", "Second", "First"], "\(entries)")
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
