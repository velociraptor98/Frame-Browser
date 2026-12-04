import CoreGraphics
import Foundation
import Testing
@testable import Frame

struct SessionTests {
    private let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).plist")
    private let defaults: UserDefaults

    init() throws {
        let name = "FrameTests.session.\(UUID())"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
    }

    private func tab(_ path: String, _ title: String) -> Session.Tab {
        Session.Tab(url: URL(string: "https://example.com/\(path)")!, title: title)
    }

    /// Two sections with pages, a split in one, and the second on display.
    private var window: Session.Window {
        var sections = Array(repeating: Session.Section(), count: TabSection.count)
        sections[0] = Session.Section(tabs: [tab("a", "A"), tab("b", "B")], selected: 0)
        sections[2] = Session.Section(
            tabs: [tab("c", "C"), tab("d", "D"), tab("e", "E")], selected: 2, pairs: [Session.Pair(leading: 1, trailing: 2)])
        return Session.Window(sections: sections, current: 3)
    }

    private func icon() throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill([CGRect(x: 0, y: 0, width: 16, height: 16)])
        return try #require(context.makeImage())
    }

    @Test func aWindowComesBackAsItWas() {
        let browser = BrowserModel()
        browser.restore(window)
        #expect(browser.currentSection.number == 3)
        #expect(browser.shownTabs.map(\.displayTitle) == ["D", "E"])
        #expect(browser.selectedTab.displayTitle == "E")
        #expect(browser.sections[0].tabs.map(\.displayTitle) == ["A", "B"])
        #expect(browser.sections[1].tabs.isEmpty) // no start page where it isn't needed
        #expect(browser.session { _ in nil } == window)
    }

    @Test func restoredTabsWaitToLoad() throws {
        let browser = BrowserModel()
        browser.restore(window)
        let tab = browser.sections[0].tabs[0]
        #expect(!tab.isEmpty)
        #expect(!tab.isLoading)
        #expect(tab.displayAddress == "example.com")
        #expect(tab.security == .none) // nothing on screen yet to vouch for
        #expect(tab.canSave(in: browser))
    }

    @Test func startPagesAndInsecurePagesAreLeftOut() {
        let browser = BrowserModel()
        #expect(browser.session { _ in nil } == nil) // only a start page

        var window = window
        window.sections[0].tabs[1].url = URL(string: "http://example.com/b")!
        browser.restore(window)
        let kept = browser.session { _ in nil }
        #expect(kept?.sections[0].tabs.map(\.title) == ["A"])
        #expect(kept?.sections[0].selected == 0)
    }

    @Test func aSplitWithATabLeftOutComesApart() {
        var window = window
        window.sections[2].tabs[1].url = URL(string: "http://example.com/d")!
        let browser = BrowserModel()
        browser.restore(window)
        #expect(browser.session { _ in nil }?.sections[2].pairs == [])
    }

    @Test func damagedSplitsAreIgnored() {
        var window = window
        window.sections[2].pairs = [.init(leading: 0, trailing: 0), .init(leading: 0, trailing: 9), .init(leading: 0, trailing: 1),
                                    .init(leading: 1, trailing: 2)]
        let browser = BrowserModel()
        browser.restore(window)
        #expect(browser.sections[2].pairs.count == 1)
        #expect(browser.sections[2].tabs.map(\.displayTitle) == ["C", "D", "E"])
    }

    /// Anything that can write the file could put any address in it.
    @Test func onlyAddressesThatCouldHaveBeenKeptAreRestored() {
        var window = window
        window.sections[2].tabs[0].url = URL(string: "javascript:alert(1)")!
        window.sections[2].tabs[1].url = URL(string: "file:///etc/passwd")!
        let browser = BrowserModel()
        browser.restore(window)
        #expect(browser.sections[2].tabs.map(\.displayTitle) == ["E"])
        #expect(browser.sections[2].pairs.isEmpty)
        #expect(browser.selectedTab.displayTitle == "E")
    }

    @Test func iconsAreKept() throws {
        var window = window
        window.sections[0].tabs[0].icon = SavedIcon.data(try icon())
        let browser = BrowserModel()
        browser.restore(window)
        #expect(browser.sections[0].tabs[0].favicon != nil)
        #expect(browser.sections[0].tabs[1].favicon == nil)
    }

    @Test func theStoreKeepsWindowsUntilTheyOpen() throws {
        try PropertyListEncoder().encode(Session(windows: [window, window])).write(to: file)
        let store = SessionStore(file: file, defaults: defaults)
        let first = BrowserModel()
        store.adopt(first)
        #expect(first.currentSection.number == 3)
        #expect(store.windowsToOpen() == 1)
        #expect(store.windowsToOpen() == 0) // once only
        #expect(store.current().windows.count == 2) // the one still to open is kept meanwhile

        let second = BrowserModel()
        store.adopt(second)
        #expect(second.currentSection.number == 3)
        let third = BrowserModel()
        store.adopt(third)
        #expect(third.tabs.count == 1 && third.selectedTab.isEmpty) // nothing left for it

        store.quit()
        #expect(SessionStore.read(file).windows == [window, window])
        first.reset(to: BrowsingProfile.shared.context) // closing after quitting changes nothing
        #expect(SessionStore.read(file).windows == [window, window])
    }

    @Test func writesAMomentAfterAChange() async throws {
        let store = SessionStore(file: file, defaults: defaults)
        let browser = BrowserModel()
        store.adopt(browser)
        browser.restore(window)
        #expect(!FileManager.default.fileExists(atPath: file.path())) // not straight away
        // Other tests keep the main actor busy, so this waits for as long as it takes.
        for _ in 0..<100 where SessionStore.read(file).windows != [window] { try await Task.sleep(for: .milliseconds(100)) }
        #expect(SessionStore.read(file).windows == [window])

        browser.reset(to: BrowsingProfile.shared.context) // the window closed
        for _ in 0..<100 where FileManager.default.fileExists(atPath: file.path()) { try await Task.sleep(for: .milliseconds(100)) }
        #expect(!FileManager.default.fileExists(atPath: file.path()))
    }

    @Test func turnedOffKeepsNothing() throws {
        try PropertyListEncoder().encode(Session(windows: [window])).write(to: file)
        defaults.set(false, forKey: SettingsKey.restoresTabs)
        let store = SessionStore(file: file, defaults: defaults)
        let browser = BrowserModel()
        store.adopt(browser)
        #expect(browser.selectedTab.isEmpty)
        browser.restore(window)
        store.quit()
        #expect(!FileManager.default.fileExists(atPath: file.path()))
    }

    @Test func privateWindowsAreNeverKept() {
        let store = SessionStore(file: file, defaults: defaults)
        let browser = BrowserModel.makePrivate()
        browser.restore(window)
        store.adopt(browser)
        #expect(store.current().windows.isEmpty)
    }

    /// The tests run inside the app, which mustn't open or overwrite the user's own tabs.
    @Test func theTestHostLeavesTheUsersTabsAlone() {
        #expect(!SessionStore.shared.isEnabled)
    }
}

private extension BrowserTab {
    func canSave(in browser: BrowserModel) -> Bool { browser.canSave(self) }
}
