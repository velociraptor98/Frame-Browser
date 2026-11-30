import SwiftUI
import Testing
@testable import Frame

struct MotionTests {
    /// Against SwiftUI's own spring: from 0 to 1, its highest point is 1 plus the overshoot.
    @Test(arguments: [0.057, 0.065, 0.167, 0.2, 0.25, 0.3])
    func springsOvershootAsDesigned(overshoot: Double) {
        let spring = Spring(response: 0.35, dampingRatio: Motion.damping(overshoot: overshoot))
        let highest = stride(from: 0, to: 2, by: 0.001).map { spring.value(target: 1.0, time: $0) }.max() ?? 0
        #expect(abs(highest - 1 - overshoot) < 0.002)
    }

    @Test func noOvershootMeansCriticalDamping() {
        #expect(Motion.damping(overshoot: 0) == 1)
    }
}
