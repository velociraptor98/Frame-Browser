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

    @Test func aPageThatWasToldNoAsksNoMore() {
        var limiter = DownloadLimiter()
        var answers = [limiter.mayAsk(from: "a.example")]
        limiter.refuse("a.example")
        answers += [limiter.mayAsk(from: "a.example"), limiter.mayAsk(from: "b.example")]
        #expect(answers == [true, false, true])
    }
}

/// With real pages and real clicks: nothing here reaches the network, and files go to a folder of
/// their own.
@MainActor
struct DownloadTests {
    private let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func files() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted() }

    /// A link to a file that covers the whole page, in a window of its own, off screen.
    private func page(
        _ body: String = "<a id=file download=notes.txt href='data:text/plain,hello' style='position:fixed;inset:0'>notes</a>",
        downloads: DownloadList, isPrivate: Bool = true
    ) async throws -> (BrowserTab, NSWindow) {
        await ContentBlocker.shared.prepare()
        let tab = BrowserTab(context: isPrivate ? .makePrivate(downloads: downloads) : BrowsingContext(
            isPrivate: false, dataStore: .nonPersistent(), exceptions: SiteExceptions(defaults: nil), downloads: downloads))
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 400, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let pageView = try #require(tab.pageView), webView = try #require(tab.webView)
        pageView.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        webView.frame = pageView.bounds
        window.contentView = pageView
        window.orderFrontRegardless()
        webView.loadSimulatedRequest(
            URLRequest(url: URL(string: "https://site.example/")!),
            responseHTML: "<!doctype html><title>loading</title>\(body)<script>onload = () => setTimeout(() => document.title = 'site', 100)</script>")
        for _ in 0..<150 where tab.title != "site" { try await Task.sleep(for: .milliseconds(20)) }
        try #require(tab.title == "site")
        return (tab, window)
    }

    /// As the user's mouse would, in the middle of the page.
    private func click(_ tab: BrowserTab, in window: NSWindow) throws {
        let webView = try #require(tab.webView)
        let point = webView.convert(NSPoint(x: webView.bounds.midX, y: webView.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
            if type == .leftMouseDown { webView.mouseDown(with: event) } else { webView.mouseUp(with: event) }
        }
    }

    private func close(_ tab: BrowserTab, _ window: NSWindow) {
        tab.shutDown()
        window.close()
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<150 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func aClickSavesTheFileUnderItsNameAndMarksIt() async throws {
        let downloads = DownloadList(directory: directory)
        let (tab, window) = try await page(downloads: downloads, isPrivate: false)
        try click(tab, in: window)
        try await waitUntil { downloads.items.first?.state == .finished }
        let item = try #require(downloads.items.first)
        #expect(item.state == .finished)
        #expect(item.name == "notes.txt")
        #expect(files() == ["notes.txt"]) // and no unfinished file left over
        #expect(try String(contentsOf: directory.appending(path: "notes.txt"), encoding: .utf8) == "hello")

        let quarantine = try #require(try directory.appending(path: "notes.txt").resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties)
        #expect(quarantine[kLSQuarantineAgentNameKey as String] as? String == "Frame")
        #expect(item.page?.host() == "site.example")
        close(tab, window)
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

    /// Not even once, and not after the user has clicked elsewhere. Here it would have to ask, and
    /// can't: the tab is out of sight.
    @Test func aPageCannotDownloadByItself() async throws {
        let downloads = DownloadList(directory: directory)
        let (tab, window) = try await page(
            "<p id=elsewhere style='position:fixed;inset:0'>text</p><a id=file download=notes.txt href='data:text/plain,hello'></a>",
            downloads: downloads)
        window.contentView = nil
        _ = try await tab.webView?.evaluateJavaScript("file.click(); 1")
        try await Task.sleep(for: .milliseconds(400))
        try #require(tab.pageView).frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        window.contentView = tab.pageView
        try click(tab, in: window) // on text, not a link
        try await Task.sleep(for: .milliseconds(300))
        window.contentView = nil
        _ = try await tab.webView?.evaluateJavaScript("file.click(); 1")
        try await Task.sleep(for: .milliseconds(600))
        #expect(downloads.items.isEmpty)
        #expect(files().isEmpty)
        close(tab, window)
    }

    @Test func framesCannotDownloadEvenWhenClicked() async throws {
        let downloads = DownloadList(directory: directory)
        let link = "<a download=notes.txt href=\"data:text/plain,hello\" style=\"position:fixed;inset:0\">notes</a>"
        let (tab, window) = try await page(
            "<iframe style='position:fixed;inset:0;width:100%;height:100%;border:0' srcdoc='\(link)'></iframe>", downloads: downloads)
        try click(tab, in: window)
        try await Task.sleep(for: .milliseconds(800))
        #expect(downloads.items.isEmpty)
        #expect(files().isEmpty)
        close(tab, window)
    }

    @Test func clearingKeepsTheFiles() async throws {
        let downloads = DownloadList(directory: directory)
        let (tab, window) = try await page(downloads: downloads)
        try click(tab, in: window)
        try await waitUntil { downloads.items.first?.state == .finished }
        try #require(downloads.items.first?.state == .finished)
        downloads.clear()
        #expect(downloads.items.isEmpty)
        #expect(files() == ["notes.txt"])
        close(tab, window)
    }
}
