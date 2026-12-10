import Foundation
import MotionKit
import Testing
import simd
@testable import MimesisKit

/// A reel's camera: which way round it goes, when it moves, and steps joined so they run on as one.
struct ReelCameraWayTests {
    @Test func roundTheWayAsked() {
        let a = StageCamera(yaw: 0, pitch: 0.1, distance: 4), b = StageCamera(yaw: 0.5, pitch: 0.1, distance: 4)
        #expect(abs(ReelCamera.blend(a, b, 1, way: .shorter).yaw - 0.5) < 1e-9)
        #expect(abs(ReelCamera.blend(a, b, 1, way: .right).yaw - 0.5) < 1e-9)
        // Round to the left, the long way: down past zero.
        #expect(abs(ReelCamera.blend(a, b, 1, way: .left).yaw - (0.5 - 2 * .pi)) < 1e-9)
        #expect(ReelCamera.blend(a, b, 0.5, way: .left).yaw < 0)
        // The same angle, round to the right: all the way round.
        #expect(abs(ReelCamera.blend(a, a, 1, way: .right).yaw - 2 * .pi) < 1e-9)
        #expect(abs(ReelCamera.blend(a, a, 1, way: .shorter).yaw) < 1e-9)
    }

    @Test func movesBetweenTheMomentsSet() {
        var plan = ReelPlan()
        plan.steps = [ReelStep(start: 0, end: 2)]
        plan.steps[0].camera = ReelCamera(StageCamera(yaw: 0))
        plan.steps[0].endCamera = ReelCamera(StageCamera(yaw: 1))
        plan.steps[0].moveOver = .between
        plan.steps[0].moveFrom = 0.5
        plan.steps[0].moveTo = 1.5
        func share(_ local: Double) -> Double { plan.moveShare(0, at: ReelTimeline.Moment(part: .step(0), clip: 0, local: local, dip: 0, length: 3)) }
        #expect(share(0.2) == 0)
        #expect(abs(share(1.0) - 0.5) < 1e-9)
        #expect(share(2.5) == 1)
    }

    @Test func startAndEndHereJoinTheNeighbours() {
        var plan = ReelPlan()
        plan.steps = [ReelStep(start: 0, end: 1), ReelStep(start: 1.2, end: 2), ReelStep(start: 2.1, end: 3)]
        plan.steps[0].camera = ReelCamera(StageCamera(yaw: 0))
        plan.steps[0].endCamera = ReelCamera(StageCamera(yaw: 0.8))
        plan.steps[1].fade = true
        // The middle step starts at 0.9: the first ends there, and the middle starts where its camera ended.
        plan.start(1, at: 0.9)
        #expect(plan.steps[0].end == 0.9 && plan.steps[1].start == 0.9)
        #expect(plan.steps[1].follows && !plan.steps[1].fade)
        #expect(abs(plan.startCamera(of: 1).yaw - 0.8) < 1e-9)
        // It ends at 2.3: the last starts there, from where the middle ends (it stays still: where it started).
        plan.end(1, at: 2.3)
        #expect(plan.steps[2].start == 2.3 && plan.steps[1].end == 2.3)
        #expect(abs(plan.startCamera(of: 2).yaw - 0.8) < 1e-9)
        // The first step's end turned: the ones joined on follow it.
        plan.steps[0].endCamera = ReelCamera(StageCamera(yaw: 1.1))
        #expect(abs(plan.startCamera(of: 2).yaw - 1.1) < 1e-9)
    }
}

/// A new racket key's stretch to the next goes smoothly unless it's set to follow what was detected.
@MainActor
struct SmoothByDefaultTests {
    @Test func newKeysGoSmoothly() {
        let clip = Clip()
        clip.racketKeys = [RacketKey(time: 1, turn: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), size: 1, lift: .zero)]
        #expect(clip.racketSmoothFrom == [1])
        // Set to follow what was detected: adding another key leaves it so.
        clip.racketSmoothFrom = []
        clip.racketKeys.append(RacketKey(time: 2, turn: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), size: 1, lift: .zero))
        #expect(clip.racketSmoothFrom == [2])
    }
}
