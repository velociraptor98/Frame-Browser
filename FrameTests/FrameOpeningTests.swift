import CoreGraphics
import Testing
@testable import Frame

struct FrameOpeningTests {
    private let rect = CGRect(x: 0, y: 0, width: 400, height: 300)

    @Test func onlyTheTopEdgeMoves() {
        #expect(FrameOpening(topInset: 0).path(in: rect).boundingRect == rect)
        #expect(FrameOpening(topInset: 32).path(in: rect).boundingRect == CGRect(x: 0, y: 32, width: 400, height: 268))
    }

    @Test func survivesAWindowShorterThanTheToolbar() {
        #expect(FrameOpening(topInset: 32).path(in: CGRect(x: 0, y: 0, width: 400, height: 10)).boundingRect.height <= 0)
    }
}
