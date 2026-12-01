import Foundation
import ImageIO
import Testing
@testable import Frame

struct FaviconLoaderTests {
    private let page = URL(string: "https://example.com/a/b")!

    private func link(_ href: String, sizes: String = "", rel: String = "icon", type: String = "") -> FaviconLoader.Link {
        .init(href: href, rel: rel, sizes: sizes, type: type)
    }

    @Test func prefersSmallestSharpIcon() {
        let links = [
            link("https://example.com/16.png", sizes: "16x16"),
            link("https://example.com/512.png", sizes: "512x512"),
            link("https://example.com/64.png", sizes: "64x64"),
        ]
        #expect(FaviconLoader.candidates(from: links, page: page).map(\.lastPathComponent)
            == ["64.png", "512.png", "16.png", "favicon.ico"])
    }

    @Test func fallsBackToDefaultLocationAndSkipsSVG() {
        let links = [link("https://example.com/i.svg"), link("https://example.com/i", type: "image/svg+xml")]
        #expect(FaviconLoader.candidates(from: links, page: page).map(\.absoluteString)
            == ["https://example.com/favicon.ico"])
    }

    @Test(arguments: [
        ("https://cdn.example.net/i.png", "https://example.com", true),
        ("http://example.com/i.png", "https://example.com", false),
        ("https://192.168.1.1/i.png", "https://example.com", false),
        ("http://localhost:3000/i.png", "https://example.com", false),
        ("http://localhost:3000/i.png", "https://localhost:3000", false),
        ("https://localhost:3000/i.png", "https://localhost:3000", true),
        ("file:///etc/passwd", "https://example.com", false),
        ("data:image/png;base64,AA==", "https://example.com", false),
    ])
    func allowedAddresses(icon: String, page: String, allowed: Bool) {
        #expect(FaviconLoader.isAllowed(URL(string: icon)!, page: URL(string: page)!) == allowed)
    }

    @Test func rejectsDataThatIsNotAnImage() {
        #expect(FaviconLoader.decode(Data("<html></html>".utf8)) == nil)
        #expect(FaviconLoader.decode(Data()) == nil)
    }

    @Test func decodesIconsButNotOtherPictures() throws {
        #expect(FaviconLoader.decode(try picture(side: 32, type: "public.png")) != nil)
        #expect(FaviconLoader.decode(try picture(side: 32, type: "public.tiff")) == nil)
        #expect(FaviconLoader.decode(try picture(side: 3000, type: "public.png")) == nil)
    }

    private func picture(side: Int, type: String) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, type as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
