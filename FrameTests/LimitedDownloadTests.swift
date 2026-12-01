import Foundation
import Testing
@testable import Frame

/// Answers without a network.
private nonisolated final class FakeServer: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let client, let url = request.url else { return }
        func answer(_ status: Int, _ headers: [String: String] = [:]) -> HTTPURLResponse {
            HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!
        }
        switch url.lastPathComponent {
        case "never": return
        case "missing": client.urlProtocol(self, didReceive: answer(404), cacheStoragePolicy: .notAllowed)
        case "moved":
            let target = URL(string: url.query() ?? "")!
            client.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: answer(302, ["Location": target.absoluteString]))
            return
        case "declared": client.urlProtocol(self, didReceive: answer(200, ["Content-Length": "5000"]), cacheStoragePolicy: .notAllowed)
        default: client.urlProtocol(self, didReceive: answer(200), cacheStoragePolicy: .notAllowed)
        }
        let size = url.lastPathComponent == "large" ? 5000 : 100
        for _ in 0..<(size / 100) { client.urlProtocol(self, didLoad: Data(repeating: 1, count: 100)) }
        client.urlProtocolDidFinishLoading(self)
    }
}

struct LimitedDownloadTests {
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeServer.self]
        return URLSession(configuration: configuration)
    }()

    private func get(_ path: String, maximumBytes: Int = 1000) async -> Data? {
        await LimitedDownload.data(
            from: URL(string: "https://a.example/\(path)")!, session: session, maximumBytes: maximumBytes
        ) { $0.host() == "a.example" }
    }

    @Test func returnsTheWholeFile() async {
        #expect(await get("file")?.count == 100)
        #expect(await get("file", maximumBytes: 100)?.count == 100)
    }

    @Test(arguments: ["missing", "large", "declared"])
    func givesUp(path: String) async {
        #expect(await get(path) == nil)
    }

    @Test func followsOnlyAllowedRedirects() async {
        #expect(await get("moved?https://a.example/file")?.count == 100)
        #expect(await get("moved?https://b.example/file") == nil)
    }

    @Test(.timeLimit(.minutes(1))) func canBeCancelled() async throws {
        for delay in [0, 0, 0, 50] {
            let task = Task { await get("never") }
            if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
            task.cancel()
            #expect(await task.value == nil)
        }
    }
}

struct IconSessionTests {
    /// Documentation addresses never answer.
    private let url = URL(string: "https://192.0.2.1/favicon.ico")!

    /// Starting a load in a session that is no longer valid crashes.
    @Test func lastsAsLongAsALoadDoes() async throws {
        for _ in 0..<20 {
            var icons: IconSession? = IconSession()
            let load = Task { [icons, url] in await icons?.data(from: url, maximumBytes: 100) { _ in true } }
            icons = nil
            try await Task.sleep(for: .milliseconds(5))
            load.cancel()
            #expect(await load.value == nil)
        }
    }
}
