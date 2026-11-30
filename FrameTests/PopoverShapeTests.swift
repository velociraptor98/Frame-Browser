import CoreGraphics
import Testing
@testable import Frame

struct PopoverShapeTests {
    private let rect = CGRect(x: 0, y: 0, width: 308, height: 76)

    @Test func arrowPointsAtTheGivenHeight() {
        let path = PopoverShape(arrowY: 29).path(in: rect)
        #expect(path.contains(CGPoint(x: 2, y: 29)))
        #expect(!path.contains(CGPoint(x: 2, y: 20)))
        #expect(!path.contains(CGPoint(x: 2, y: 38)))
    }

    @Test(arguments: [-50.0, 0, 76, 500])
    func arrowStaysClearOfTheCorners(y: Double) {
        let bounds = PopoverShape(arrowY: y).path(in: rect).boundingRect
        #expect(abs(bounds.minY) < 0.01 && abs(bounds.maxY - 76) < 0.01)
        #expect(bounds.minX >= 0 && bounds.minX < 1)
        #expect(!PopoverShape(arrowY: y).path(in: rect).contains(CGPoint(x: 8.5, y: 1)))
    }
}
