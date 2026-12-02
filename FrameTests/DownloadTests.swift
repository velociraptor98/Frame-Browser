import Foundation
import Testing
import WebKit
@testable import Frame

struct DownloadFileTests {
    @Test(arguments: [
        ("report.pdf", "report.pdf"),
        ("../../etc/passwd", "-..-etc-passwd"),
        ("a/b:c.txt", "a-b-c.txt"),
        (".hidden", "hidden"),
        ("  ..  spaced.zip ", "spaced.zip"),
        ("invoice\u{202E}fdp.exe", "invoicefdp.exe"), // shown backwards, it would read "exe.pdf"
        ("zero\u{200B}width.txt", "zerowidth.txt"),
        ("line\nbreak.txt", "linebreak.txt"),
        ("", "Download"),
        ("...", "Download"),
    ])
    func safeNames(suggested: String, expected: String) {
        #expect(DownloadFile.safeName(suggested) == expected)
    }

    @Test func longNamesKeepTheirExtension() {
        let name = DownloadFile.safeName(String(repeating: "é", count: 300) + ".tar.gz")
        #expect(name.utf8.count <= 200)
        #expect(name.hasSuffix(".tar.gz"))
    }

    @Test func takenNamesGetANumber() throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        func touch(_ name: String) { FileManager.default.createFile(atPath: directory.appending(path: name).path, contents: nil) }

        #expect(DownloadFile.available("a.zip", in: directory, taken: []) == "a.zip")
        touch("a.zip")
        #expect(DownloadFile.available("a.zip", in: directory, taken: []) == "a 2.zip")
        touch("a 2.zip.part") // downloading
        #expect(DownloadFile.available("a.zip", in: directory, taken: ["a 3.zip"]) == "a 4.zip")
        touch("b.tar.gz")
        #expect(DownloadFile.available("b.tar.gz", in: directory, taken: []) == "b 2.tar.gz")
        touch("README")
        #expect(DownloadFile.available("README", in: directory, taken: []) == "README 2")
        // Its own unfinished file doesn't stop a download taking its name.
        touch("c.txt.part")
        #expect(DownloadFile.available("c.txt", in: directory, taken: [], finishing: true) == "c.txt")
    }

    @Test func aPageDownloadsOnceByItself() {
        var limiter = DownloadLimiter()
        var answers = [limiter.request(from: "a.example"), limiter.request(from: "a.example"), limiter.request(from: "a.example")]
        limiter.allow()
        answers.append(limiter.request(from: "a.example"))
        #expect(answers == [true, false, false, true])
    }

    @Test func whatTheUserClicksIsDownloaded() {
        var limiter = DownloadLimiter()
        var answers = [limiter.request(from: "a.example")]
        limiter.userActed()
        answers += [limiter.request(from: "a.example"), limiter.request(from: "a.example")] // one click, one file
        #expect(answers == [true, true, false])
    }

    @Test func anotherSiteStartsAfresh() {
        var limiter = DownloadLimiter()
        var answers = [limiter.request(from: "a.example")]
        limiter.allow()
        answers += [limiter.request(from: "b.example"), limiter.request(from: "b.example")]
        #expect(answers == [true, true, false])
    }
}

/// With real pages: nothing here reaches the network, and files go to a folder of their own.
@MainActor
struct DownloadTests {
    private let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func files() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted() }

    /// A page whose script follows a link to a file, as a click would.
    private func page(_ script: String, downloads: DownloadList, isPrivate: Bool = true) async -> BrowserTab {
        await ContentBlocker.shared.prepare()
        let tab = BrowserTab(context: isPrivate ? .makePrivate(downloads: downloads) : BrowsingContext(
            isPrivate: false, dataStore: .nonPersistent(), exceptions: SiteExceptions(defaults: nil), downloads: downloads))
        tab.webView?.loadSimulatedRequest(
            URLRequest(url: URL(string: "https://site.example/")!),
            responseHTML: """
            <!doctype html><title>site</title>
            <a id=file download="notes.txt" href="data:text/plain,hello">notes</a>
            <script>\(script)</script>
            """)
        return tab
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<150 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func savesTheFileUnderItsNameAndMarksIt() async throws {
        let downloads = DownloadList(directory: directory)
        let tab = await page("setTimeout(() => file.click(), 100)", downloads: downloads, isPrivate: false)
        try await waitUntil { downloads.items.first?.state == .finished }
        let item = try #require(downloads.items.first)
        #expect(item.state == .finished)
        #expect(item.name == "notes.txt")
        #expect(files() == ["notes.txt"]) // and no unfinished file left over
        #expect(try String(contentsOf: directory.appending(path: "notes.txt"), encoding: .utf8) == "hello")

        let quarantine = try #require(try directory.appending(path: "notes.txt").resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties)
        #expect(quarantine[kLSQuarantineAgentNameKey as String] as? String == "Frame")
        #expect(item.page?.host() == "site.example")
        tab.shutDown()
    }

    /// macOS keeps the addresses in a log that Frame can't read back, so this checks what it is told.
    @Test func aPrivateWindowLeavesNoAddressWithMacOS() {
        let source = URL(string: "https://files.example/a.zip")!, page = URL(string: "https://site.example/")!
        let normal = Download.quarantine(source: source, page: page, isPrivate: false)
        #expect(normal[kLSQuarantineDataURLKey as String] as? URL == source)
        #expect(normal[kLSQuarantineOriginURLKey as String] as? URL == page)
        let hidden = Download.quarantine(source: source, page: page, isPrivate: true)
        #expect(hidden[kLSQuarantineDataURLKey as String] == nil)
        #expect(hidden[kLSQuarantineOriginURLKey as String] == nil)
        #expect(hidden[kLSQuarantineAgentNameKey as String] as? String == "Frame")
    }

    /// The second needs the user's agreement, which can't be asked for without a window.
    @Test func aPageCannotDownloadAgainByItself() async throws {
        let downloads = DownloadList(directory: directory)
        let tab = await page("setTimeout(() => file.click(), 100); setTimeout(() => file.click(), 900)", downloads: downloads)
        try await Task.sleep(for: .milliseconds(1800))
        #expect(downloads.items.count == 1)
        #expect(files() == ["notes.txt"])
        tab.shutDown()
    }

    @Test func clearingKeepsTheFiles() async throws {
        let downloads = DownloadList(directory: directory)
        let tab = await page("setTimeout(() => file.click(), 100)", downloads: downloads)
        try await waitUntil { downloads.items.first?.state == .finished }
        downloads.clear()
        #expect(downloads.items.isEmpty)
        #expect(files() == ["notes.txt"])
        tab.shutDown()
    }
}
