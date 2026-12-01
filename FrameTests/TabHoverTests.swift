import Foundation
import Testing
@testable import Frame

@MainActor
struct TabHoverTests {
    @Test func opensOnlyOnceThePointerRests() async throws {
        let hover = TabHover(), target = TabHover.Target.tab(UUID())
        hover.enteredRow(target)
        #expect(hover.row == target)
        #expect(hover.shown == nil)
        try await Task.sleep(for: .milliseconds(150))
        #expect(hover.shown == nil)
        for _ in 0..<100 where hover.shown == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(hover.shown == target)
    }

    @Test func passingOverATabOpensNothing() async throws {
        let hover = TabHover(), target = TabHover.Target.tab(UUID())
        hover.enteredRow(target)
        hover.leftRow(target)
        // Not a fixed time: other tests may keep the main thread busy for longer.
        for _ in 0..<100 where hover.row != nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(hover.row == nil)
        try await Task.sleep(for: .milliseconds(900))
        #expect(hover.shown == nil)
    }
}
