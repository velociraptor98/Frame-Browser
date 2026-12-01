import CoreGraphics
import Foundation
import Testing
import WebKit
@testable import Frame

struct SavedTabsTests {
    private let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).plist")
    private let sections = (1...TabSection.count).map { TabSection(number: $0) }
    private let page = URL(string: "https://example.com/a?b=c#d")!

    private func icon(red: CGFloat, green: CGFloat, blue: CGFloat) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
        context.fill([CGRect(x: 0, y: 0, width: 32, height: 32)])
        return try #require(context.makeImage())
    }

    @Test func eachSectionKeepsItsOwn() throws {
        let saved = SavedTabs(file: file)
        saved.save(page, title: "A", icon: nil, in: sections[1])
        #expect(saved[sections[0]].isEmpty)
        #expect(saved.find(page, in: sections[1])?.title == "A")
        #expect(saved.find(page, in: sections[0]) == nil)
        saved.save(page, title: "Again", icon: nil, in: sections[1])
        #expect(saved[sections[1]].count == 1)
        saved.remove(saved[sections[1]][0], from: sections[1])
        #expect(saved[sections[1]].isEmpty)
    }

    @Test func lastsBeyondTheApp() throws {
        let saved = SavedTabs(file: file)
        saved.save(page, title: "A", icon: try icon(red: 1, green: 0.4, blue: 0), in: sections[3])
        let again = SavedTabs(file: file)
        #expect(again[sections[3]] == saved[sections[3]])
        let icon = try #require(again.icon(of: again[sections[3]][0]))
        #expect(icon.image.width == 32)
        #expect(abs(icon.hue - 24.0 / 360) < 0.02)
        #expect(icon.saturation > 0.9)
    }

    @Test func greyIconsHaveNoColour() throws {
        let data = try #require(SavedIcon.data(icon(red: 0.4, green: 0.4, blue: 0.4)))
        #expect(SavedIcon(data)?.saturation == 0)
    }

    @Test func aFileThatCannotBeReadIsNotOverwritten() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "Saved.plist")
        try Data("not a list".utf8).write(to: file)
        let saved = SavedTabs(file: file)
        saved.save(page, title: "A", icon: nil, in: sections[0])
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        #expect(files.count == 2)
        #expect(try files.contains { try Data(contentsOf: $0) == Data("not a list".utf8) })
    }

    @Test func fillsInWhatWasMissing() throws {
        let saved = SavedTabs(file: file), image = try icon(red: 0, green: 0, blue: 1)
        saved.save(page, title: "example.com", icon: nil, in: sections[0])
        saved.complete(page, title: "A", icon: image, in: sections[0])
        #expect(saved[sections[0]][0].title == "A")
        #expect(saved[sections[0]][0].icon != nil)
        saved.complete(page, title: "B", icon: image, in: sections[0])
        #expect(saved[sections[0]][0].title == "A")
    }

    @Test func movesToAnotherSection() {
        let saved = SavedTabs(file: file)
        saved.save(page, title: "A", icon: nil, in: sections[0])
        saved.save(page, title: "B", icon: nil, in: sections[2])
        saved.move(saved[sections[0]][0], from: sections[0], to: sections[1])
        #expect(saved[sections[0]].isEmpty)
        #expect(saved[sections[1]].map(\.title) == ["A"])
        saved.move(saved[sections[1]][0], from: sections[1], to: sections[2])
        #expect(saved[sections[2]].map(\.title) == ["B"]) // has this page already
    }

    @Test(arguments: [
        ("https://example.com/", "https://example.com/"),
        ("https://user:secret@example.com/x", "https://example.com/x"),
        ("http://example.com/", nil), ("about:blank", nil), ("data:text/html,x", nil), ("blob:https://example.com/1", nil),
    ])
    func keepsOnlyAddressesThatOpenAgain(address: String, kept: String?) {
        #expect(SavedTab.address(URL(string: address))?.absoluteString == kept)
    }

    @Test(arguments: [
        (0, "today"), (1, "yesterday"), (3, "3 days ago"), (7, "last week"), (14, "2 weeks ago"),
        (34, "4 weeks ago"), (35, "last month"), (100, "3 months ago"), (364, "11 months ago"), (365, "last year"), (800, "2 years ago"),
    ])
    func age(days: Int, expected: String) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 0, minute: 5)))
        let date = try #require(calendar.date(byAdding: .day, value: -days, to: now))
        let tab = SavedTab(id: UUID(), url: page, title: "", date: date)
        #expect(tab.age(now: now, calendar: calendar, locale: Locale(identifier: "en_GB")) == expected)
        // Late the evening before is yesterday, even minutes later.
        let evening = SavedTab(id: UUID(), url: page, title: "", date: now.addingTimeInterval(-600))
        #expect(evening.age(now: now, calendar: calendar, locale: Locale(identifier: "en_GB")) == "yesterday")
    }

    // MARK: In a window

    private func show(_ url: URL, title: String, in tab: BrowserTab) async throws {
        #expect(await tab.prepare())
        let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "text/html"]))
        tab.webView?.loadSimulatedRequest(
            URLRequest(url: url), response: response, responseData: Data("<!doctype html><title>\(title)</title>".utf8))
        for _ in 0..<200 where tab.title != title || tab.isLoading { try await Task.sleep(for: .milliseconds(20)) }
        #expect(tab.title == title)
    }

    @Test func savesThePageInTheSectionOfItsTab() async throws {
        let saved = SavedTabs(file: file), browser = BrowserModel(saved: saved)
        #expect(!browser.saveSelectedTab()) // the start page
        browser.selectSection(number: 2)
        let tab = browser.selectedTab
        try await show(page, title: "Page", in: tab)
        #expect(browser.saveSelectedTab())
        #expect(browser.saveSelectedTab()) // once is enough
        #expect(saved[browser.sections[1]].map(\.title) == ["Page"])
        #expect(browser.isSaved(tab))

        browser.move(tab, to: browser.sections[0])
        #expect(!browser.isSaved(tab))
        browser.move(tab, to: browser.sections[1])
        browser.toggleSaved(tab)
        #expect(saved[browser.sections[1]].isEmpty)
        browser.toggleSaved(tab)
        #expect(saved[browser.sections[1]].count == 1)
    }

    @Test func savesNothingWhileAnotherPageLoads() async throws {
        let saved = SavedTabs(file: file), browser = BrowserModel(saved: saved)
        try await show(page, title: "Page", in: browser.selectedTab)
        browser.open(.visit(URL(string: "https://elsewhere.example/")!))
        #expect(!browser.saveSelectedTab())
        browser.selectedTab.stop()
    }

    @Test func savesNothingFromAPrivateWindow() async throws {
        let saved = SavedTabs(file: file), browser = BrowserModel.makePrivate(saved: saved)
        try await show(page, title: "Page", in: browser.selectedTab)
        #expect(!browser.saveSelectedTab())
        browser.toggleSaved(browser.selectedTab)
        #expect(saved[browser.currentSection].isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path()))
    }

    @Test func clearingEverythingKeepsSavedTabs() async throws {
        let saved = SavedTabs(file: file), browser = BrowserModel(saved: saved)
        saved.save(page, title: "A", icon: nil, in: browser.currentSection)
        browser.reset(to: .makePrivate())
        #expect(saved[browser.currentSection].count == 1)
    }
}
