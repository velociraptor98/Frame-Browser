import Foundation
import Testing
@testable import Frame

@MainActor
struct HTTPSPolicyTests {
    @Test func appTransportSecurityHasNoExceptions() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "NSAppTransportSecurity") == nil)
    }

    /// Past the address bar, the way a link or a script would. Nothing listens on this port; the
    /// point is that the request is refused rather than tried.
    @Test(arguments: ["http://127.0.0.1:8765/", "http://localhost:8765/"])
    func plainHTTPIsRefusedEvenLocally(address: String) async throws {
        let tab = BrowserTab(context: .makePrivate())
        tab.webView?.load(URLRequest(url: URL(string: address)!))
        for _ in 0..<600 where tab.loadError == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(tab.loadError?.title == "This page isn’t secure")
        tab.shutDown()
    }
}
