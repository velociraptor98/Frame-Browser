import Foundation
import Testing
@testable import Frame

struct StartLayoutTests {
    @Test func matchesTheDesign() {
        let layout = StartLayout(page: CGSize(width: 1360, height: 884))
        #expect(layout.stroke == CGRect(x: 260, y: -42.5, width: 895, height: 911))
        #expect(layout.contentWidth == 640)
        #expect(layout.contentCenter == 410)
    }

    /// Both sides of the stroke show in any window, and nothing sticks out of it.
    @Test(arguments: [(568, 384), (765, 1361), (1128, 784), (2488, 1424), (3000, 500)])
    func fitsAnyWindow(width: Int, height: Int) {
        let page = CGSize(width: width, height: height)
        let layout = StartLayout(page: page)
        #expect(layout.stroke.minX >= 0 && layout.stroke.maxX <= page.width)
        #expect(layout.stroke.maxY <= page.height)
        #expect(layout.contentWidth > 0 && layout.contentWidth <= page.width - 80)
        #expect((0...page.height).contains(layout.contentCenter))
    }
}
