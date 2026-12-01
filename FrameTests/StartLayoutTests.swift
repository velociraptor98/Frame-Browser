import Foundation
import Testing
@testable import Frame

struct StartLayoutTests {
    @Test func matchesTheDesign() {
        let layout = StartLayout(page: CGSize(width: 1358, height: 882))
        #expect(layout.stroke == CGRect(x: 217, y: -80.28, width: 960, height: 976))
    }

    /// Both sides of the stroke show in any window.
    @Test(arguments: [(568, 384), (765, 1361), (1128, 784), (2488, 1424), (3000, 500)])
    func fitsAnyWindow(width: Int, height: Int) {
        let page = CGSize(width: width, height: height)
        let layout = StartLayout(page: page)
        #expect(layout.stroke.minX >= 0 && layout.stroke.maxX <= page.width)
        #expect(layout.stroke.midY > 0 && layout.stroke.midY < page.height)
    }
}
