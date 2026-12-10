import Testing
import simd
@testable import MimesisKit

/// The 2D pass: the keys drawn come back exactly; between them a smooth curve, or what was detected bent
/// through them; outside them nothing.
struct Racket2DBetweenTests {
    func rig(_ x: Float) -> RacketRig2D {
        RacketRig2D(grip: SIMD2(x, 0), top: SIMD2(x, 30), bottom: SIMD2(x, 20), side: SIMD2(5, 0), lean: 1)
    }

    @Test func keysStayAsDrawn() {
        let keys = [(time: 1.0, rig: rig(0)), (time: 2.0, rig: rig(10)), (time: 3.0, rig: rig(40))]
        for key in keys { #expect(RacketRig2D.between(keys, at: key.time) == key.rig) }
        #expect(RacketRig2D.between(keys, at: 0.5) == nil)
        #expect(RacketRig2D.between(keys, at: 3.5) == nil)
        let mid = RacketRig2D.between(keys, at: 1.5)!
        #expect(mid.grip.x > 0 && mid.grip.x < 10)
    }

    @Test func followBendsWhatWasDetectedThroughTheKeys() {
        let keys = [(time: 1.0, rig: rig(5)), (time: 2.0, rig: rig(5))]
        // Detected 2 px left of the keys all along, with a wiggle at 1.5: kept, moved 2 px.
        let detected = { (t: Double) -> RacketRig2D in self.rig(t == 1.5 ? 10 : 3) }
        let mid = RacketRig2D.between(keys, follow: [1], at: 1.5, base: detected)!
        #expect(abs(mid.grip.x - 12) < 1e-4)
        let smooth = RacketRig2D.between(keys, at: 1.5, base: detected)!
        #expect(abs(smooth.grip.x - 5) < 1e-4)
    }
}
