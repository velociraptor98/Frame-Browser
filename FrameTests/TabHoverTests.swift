import Foundation
import Testing
@testable import Frame

@MainActor
struct TabHoverTests {
    @Test func opensOnlyOnceThePointerRests() async throws {
        let hover = TabHover(), id = UUID()
        hover.enteredRow(id)
        #expect(hover.rowID == id)
        #expect(hover.tabID == nil)
        try await Task.sleep(for: .milliseconds(150))
        #expect(hover.tabID == nil)
        for _ in 0..<100 where hover.tabID == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(hover.tabID == id)
    }

    @Test func passingOverATabOpensNothing() async throws {
        let hover = TabHover(), id = UUID()
        hover.enteredRow(id)
        hover.leftRow(id)
        try await Task.sleep(for: .milliseconds(900))
        #expect(hover.tabID == nil)
        #expect(hover.rowID == nil)
    }
}
