import Foundation
import Testing
import simd
@testable import MimesisKit

/// The whole swing fitted at once (Finish 3D): from keys drawn a few pixels off and the AI's racket
/// between them further off, it comes back nearer the true swing than each frame read alone, smooth,
/// your keys still where you drew them, a frame set in 3D held.
struct RacketFitTests {
    let size = CGSize(width: 1920, height: 1080)
    let camera = PictureCamera(focal: PictureCamera.focal(mm35: 52, size: CGSize(width: 1920, height: 1080)), centre: SIMD2(960, -540),
                               turn: matrix_identity_double3x3, place: .zero)

    /// A forehand-like swing 7 m from the camera, 60 frames a second, faster in the middle.
    func swing() -> [(time: Double, grip: SIMD3<Double>, along: SIMD3<Double>, across: SIMD3<Double>)] {
        (0..<60).map { k in
            let u = Double(k) / 59, s = u - sin(2 * .pi * u) / (2 * .pi), a = -2.2 + 3.6 * s
            let grip = SIMD3(0.45 * sin(a), 1.0 + 0.25 * s, -7 + 0.45 * cos(a))
            let along = simd_normalize(SIMD3(sin(a + 0.6), 0.35 + 0.4 * s, cos(a + 0.6)))
            var across = simd_cross(along, SIMD3(0, 1, 0))
            across = simd_normalize(across - along * simd_dot(across, along))
            return (Double(k) / 60, grip, along, across)
        }
    }

    func rig(_ t: (time: Double, grip: SIMD3<Double>, along: SIMD3<Double>, across: SIMD3<Double>), noise: Float, seed: inout UInt64) -> RacketRig2D {
        func jitter() -> SIMD2<Float> {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let a = Float((seed >> 33) % 10_000) / 10_000, b = Float((seed >> 13) % 10_000) / 10_000
            return SIMD2(a - 0.5, b - 0.5) * 2 * noise
        }
        let q = RacketPath3D.shown(t.grip, t.along, t.across, camera)!.map { SIMD2(Float($0.x), Float($0.y)) }
        return RacketRig2D(grip: q[0] + jitter(), top: q[1] + jitter(), bottom: q[2] + jitter(), side: (q[3] - q[4]) / 2 + jitter(), lean: t.along.z >= 0 ? 1 : -1)
    }

    /// The jolt of the head's path (mean of how far each frame is off its neighbours' line, metres).
    func jolt(_ heads: [SIMD3<Double>]) -> Double {
        (1..<(heads.count - 1)).map { simd_length(heads[$0 - 1] - 2 * heads[$0] + heads[$0 + 1]) }.reduce(0, +) / Double(heads.count - 2)
    }

    @Test func noisyDrawingsComeBackSmoothAndClose() throws {
        let truth = swing()
        var seed: UInt64 = 7
        let frames = truth.enumerated().map { k, t in
            k % 8 == 0 || k == truth.count - 1
                ? RacketPath3D.Frame(time: t.time, rig: rig(t, noise: 2, seed: &seed), weight: 1, key: true)
                : RacketPath3D.Frame(time: t.time, rig: rig(t, noise: 6, seed: &seed), weight: 0.15, key: false)
        }
        let alone = try #require(RacketPath3D.make(frames.map { ($0.time, $0.rig!, $0.key) }, size: size, mm35: 52, lensFrom: "test"))
        let fitted = try #require(RacketPath3D.fit(frames, size: size, mm35: 52, lensFrom: "test"))
        #expect(fitted.poses.count == truth.count)
        func off(_ path: RacketPath3D) -> Double {
            zip(path.poses, truth).map { simd_distance($0.head, $1.grip + $1.along * RacketPath3D.reach) }.reduce(0, +) / Double(truth.count)
        }
        let trueJolt = jolt(truth.map { $0.grip + $0.along * RacketPath3D.reach })
        print("head off: alone \(off(alone)) m, fitted \(off(fitted)) m; jolt: alone \(jolt(alone.poses.map(\.head))), fitted \(jolt(fitted.poses.map(\.head))), true \(trueJolt)")
        #expect(off(fitted) < off(alone))
        #expect(off(fitted) < 0.06, "head \(off(fitted)) m off on average")
        #expect(jolt(fitted.poses.map(\.head)) < jolt(alone.poses.map(\.head)) * 0.6)
        // Your keys: still where you drew them, within a few pixels.
        for (p, f) in zip(fitted.poses, frames) where f.key { #expect(p.miss < 5, "key at \(f.time) lands \(p.miss) px off") }
    }

    @Test func gapsAreFilledSmoothlyAndASetFrameHolds() throws {
        let truth = swing()
        var seed: UInt64 = 3
        let frames = truth.enumerated().map { k, t in
            RacketPath3D.Frame(time: t.time, rig: k % 10 == 0 || k == truth.count - 1 ? rig(t, noise: 1, seed: &seed) : nil, weight: 1, key: true)
        }
        let t = truth[25]
        let set = RacketPath3D.Pose(time: t.time, grip: t.grip + SIMD3(0, 0.03, 0), along: t.along, across: t.across, miss: 0, lean: 1)
        let fitted = try #require(RacketPath3D.fit(frames, size: size, mm35: 52, lensFrom: "test", fixed: [t.time: set]))
        #expect(fitted.poses.count == truth.count)
        #expect(simd_distance(fitted.poses[25].grip, set.grip) < 0.002)
        let off = zip(fitted.poses, truth).map { simd_distance($0.head, $1.grip + $1.along * RacketPath3D.reach) }.max() ?? 1
        #expect(off < 0.15, "worst head \(off) m off with keys only every 10 frames")
    }

    @Test func fastFramesAreBlurred() throws {
        let truth = swing()
        var seed: UInt64 = 1
        let frames = truth.map { RacketPath3D.Frame(time: $0.time, rig: rig($0, noise: 0.5, seed: &seed), weight: 1, key: true) }
        let fitted = try #require(RacketPath3D.fit(frames, size: size, mm35: 52, lensFrom: "test"))
        let blur = fitted.poses.map { $0.blur ?? 0 }
        #expect(blur[30] > blur[1], "middle \(blur[30]) start \(blur[1])")
        let middle = try #require(fitted.interpolated(at: (truth[30].time + truth[31].time) / 2))
        #expect(simd_distance(middle.grip, (fitted.poses[30].grip + fitted.poses[31].grip) / 2) < 1e-6)
    }

    @Test func bandSolveMatchesDense() throws {
        // A tridiagonal-ish positive definite system.
        let n = 12, band = 2
        var a = [[Double]](repeating: [Double](repeating: 0, count: band + 1), count: n)
        for i in 0..<n { a[i][0] = 4; if i >= 1 { a[i][1] = -1 }; if i >= 2 { a[i][2] = 0.5 } }
        let x = (0..<n).map { Double($0) - 3 }
        var b = [Double](repeating: 0, count: n)
        for i in 0..<n { for d in 0...band where i - d >= 0 { b[i] += a[i][d] * x[i - d]; if d > 0 { b[i - d] += a[i][d] * x[i] } } }
        let solved = try #require(RacketPath3D.bandSolve(a, b, band: band))
        for (s, t) in zip(solved, x) { #expect(abs(s - t) < 1e-9) }
    }

    /// Match the hand, sized only: the path comes to the hand's distance, each handle staying on the
    /// picture where it was, its posture the same.
    @Test func matchingTheHandKeepsTheHandleOnThePicture() throws {
        let camera = PictureCamera(focal: 1500, centre: SIMD2(960, -540), turn: matrix_identity_double3x3, place: .zero)
        let poses = (0..<20).map { k -> RacketPath3D.Pose in
            let t = Double(k) / 60, a = Double(k) * 0.1
            return RacketPath3D.Pose(time: t, grip: SIMD3(0.3 * cos(a), 0.2 * sin(a), -4), along: simd_normalize(SIMD3(cos(a), sin(a), 0.2)),
                                     across: SIMD3(0, 0, 1), miss: 0, lean: 1)
        }
        let path = RacketPath3D(poses: poses, camera: camera, mm35: 26, lensFrom: "test")
        // (The hand on the same rays, 1.25 times as far.)
        let hands = Dictionary(uniqueKeysWithValues: poses.map { ($0.time, $0.grip * 1.25) })
        let match = try #require(path.matched(to: hands, onDrawings: true))
        #expect(abs(match.size - 1.25) < 1e-6)
        #expect(match.after < 1e-6)
        for (a, b) in zip(path.poses, match.path.poses) {
            let pa = try #require(camera.project(a.grip)), pb = try #require(camera.project(b.grip))
            #expect(simd_distance(pa, pb) < 1e-6)
            #expect(a.along == b.along && a.across == b.across)
        }
    }

    /// Match the hand: the handle at the hand in every frame, the posture as it was; with a reach
    /// (`within`), only brought that near, a frame near already left.
    @Test func theHandleComesToTheHandEveryFrame() throws {
        let camera = PictureCamera(focal: 1500, centre: SIMD2(960, -540), turn: matrix_identity_double3x3, place: .zero)
        let poses = (0..<20).map { k -> RacketPath3D.Pose in
            let a = Double(k) * 0.1
            return RacketPath3D.Pose(time: Double(k) / 60, grip: SIMD3(0, 1, -4), along: simd_normalize(SIMD3(cos(a), sin(a), 0.2)), across: SIMD3(0, 0, 1), miss: 0, lean: 1)
        }
        let path = RacketPath3D(poses: poses, camera: camera, mm35: 26, lensFrom: "test")
        let far = Dictionary(uniqueKeysWithValues: poses.map { ($0.time, SIMD3(0.4, 1.0, -3.6)) })
        let held = try #require(path.held(by: far))
        #expect(held.frames == 20 && held.worst < 1e-9)
        for (a, b) in zip(path.poses, held.path.poses) { #expect(simd_distance(b.grip, far[a.time]!) < 1e-9) }
        let near = try #require(path.held(by: far, within: 0.1))
        #expect(near.worst <= 0.1 + 1e-9 && near.after > 0.09)
        for (a, b) in zip(path.poses, held.path.poses) { #expect(a.along == b.along && a.across == b.across) }
        let close = Dictionary(uniqueKeysWithValues: poses.map { ($0.time, $0.grip + SIMD3(0.03, 0, 0)) })
        let left = try #require(path.held(by: close, within: 0.1))
        for (a, b) in zip(path.poses, left.path.poses) { #expect(simd_distance(a.grip, b.grip) < 1e-9) }
    }

    /// Through the keys set in 3D: each key just as set, the handle with the hand between, and the face
    /// never flipping between two keys that look the same (one turned half over about its length).
    @Test func throughTheKeysWithoutFlipping() {
        let camera = PictureCamera(focal: 1500, centre: SIMD2(960, -540), turn: matrix_identity_double3x3, place: .zero)
        _ = camera
        func pose(_ t: Double, _ a: Double, flip: Bool) -> RacketPath3D.Pose {
            let along = SIMD3(sin(a), cos(a), 0.0), across = SIMD3(cos(a), -sin(a), 0.0) * (flip ? -1 : 1)
            return RacketPath3D.Pose(time: t, grip: SIMD3(0, 1, -3), along: along, across: across, miss: 0, lean: 1)
        }
        // (The middle key is the same look turned half over: between, the face mustn't swing round.)
        let keys = [pose(0, 0, flip: false), pose(0.5, 0.6, flip: true), pose(1, 1.2, flip: false)]
        let hand = { (t: Double) -> SIMD3<Double>? in SIMD3(t, 1, -3) }
        let times = stride(from: 0.0, through: 1.0, by: 1.0 / 60).map { $0 }
        let out = RacketPath3D.through(keys, times: times, hand: hand)
        #expect(out.count == times.count)
        for k in keys {
            let p = out.first { abs($0.time - k.time) < 1e-6 }!
            #expect(p == k)
        }
        for (a, b) in zip(out, out.dropFirst()) {
            // (Its strings' way, up to the look-alike half turn: never more than a few degrees a frame.)
            let turn = acos(min(1, abs(simd_dot(a.face, b.face)))) * 180 / .pi
            #expect(turn < 5)
            #expect(simd_distance(simd_normalize(a.along), simd_normalize(b.along)) < 0.05)
        }
        // (Between keys, the handle follows the hand: the keys were at it, so it stays at it.)
        let mid = out.first { abs($0.time - 0.25) < 1e-6 }!
        #expect(simd_distance(mid.grip, hand(0.25)! + SIMD3(-0.0, 0, 0) - SIMD3(0.25, 0, 0) + SIMD3(0.25, 0, 0)) < 0.3)
    }
}
