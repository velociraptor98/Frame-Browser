import AppKit
import Testing
@testable import Frame

struct TabCyclingTests {
    private func key(_ code: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    @Test func controlTabGoesForwardAndWithShiftBack() throws {
        #expect(TabCycling.offset(for: try key(48, "\t", .control)) == 1)
        #expect(TabCycling.offset(for: try key(48, "\u{19}", [.control, .shift])) == -1)
        // Caps Lock or the function key changes nothing.
        #expect(TabCycling.offset(for: try key(48, "\t", [.control, .capsLock])) == 1)
    }

    @Test func otherKeysAreLeftAlone() throws {
        #expect(TabCycling.offset(for: try key(48, "\t", [])) == nil) // moves between fields
        #expect(TabCycling.offset(for: try key(48, "\t", .shift)) == nil)
        #expect(TabCycling.offset(for: try key(48, "\t", .command)) == nil) // switches apps
        #expect(TabCycling.offset(for: try key(48, "\t", [.control, .option])) == nil)
        #expect(TabCycling.offset(for: try key(17, "t", .control)) == nil)
    }

    @Test func cyclesWithinTheSection() {
        let browser = BrowserModel()
        browser.newTab(); browser.newTab()
        let tabs = browser.tabs
        browser.selectSection(number: 2)
        browser.selectSection(number: 1)
        browser.select(tabs[2])
        browser.selectTab(offset: 1)
        #expect(browser.selectedTab === tabs[0])
        #expect(browser.currentSection === browser.sections[0])
        browser.selectTab(offset: -1)
        #expect(browser.selectedTab === tabs[2])
    }
}
