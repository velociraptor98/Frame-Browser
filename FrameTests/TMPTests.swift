import AppKit
import Testing
import WebKit
@testable import Frame
func tmpLog(_ s: String) {
    let p = NSTemporaryDirectory() + "log.txt"
    if !FileManager.default.fileExists(atPath: p) { FileManager.default.createFile(atPath: p, contents: nil) }
    let h = FileHandle(forWritingAtPath: p)!; h.seekToEndOfFile(); h.write(Data((s + "\n").utf8)); try? h.close()
}
final class W { weak var v: WKWebView?; init(_ v: WKWebView?) { self.v = v } }
@MainActor @Suite(.serialized) struct TMPTests {
    @Test func leak() async throws {
        try await Task.sleep(for: .seconds(3))
        let b = try #require(BrowserModel.tmpLast); var weaks: [W] = []
        for u in ["https://en.wikipedia.org/wiki/WebKit", "https://github.com/WebKit/WebKit", "https://example.com"] { b.newTab(); b.selectedTab.open(.visit(URL(string: u)!)); b.isEditingAddress = false; weaks.append(W(b.selectedTab.webView)); try await Task.sleep(for: .seconds(3)) }
        while b.tabs.count > 1 { b.close(b.tabs.last!) }
        try await Task.sleep(for: .seconds(5))
        let addrs = weaks.map { w -> String in autoreleasepool { w.v.map { "\(Unmanaged.passUnretained($0).toOpaque()) super=\($0.superview != nil) win=\($0.window != nil) rc=\(CFGetRetainCount($0))" } ?? "freed" } }
        tmpLog("PID \(getpid())\n" + addrs.joined(separator: "\n") + "\nREADY")
        try await Task.sleep(for: .seconds(45))
    }
}
