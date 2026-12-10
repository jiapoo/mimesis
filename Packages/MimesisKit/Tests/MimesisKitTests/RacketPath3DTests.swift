import Foundation
import Testing
import simd
@testable import MimesisKit

/// A racket swung in 3D, drawn on the picture through a lens, comes back in 3D from the drawings alone:
/// where it's held (within a few centimetres) and how it's turned, the leans chosen right.
struct RacketPath3DTests {
    let size = CGSize(width: 1920, height: 1080)

    /// A forehand-like swing 7 m from the camera: the racket turning round a body over 40 frames.
    func swing() -> [(time: Double, grip: SIMD3<Double>, along: SIMD3<Double>, across: SIMD3<Double>)] {
        (0..<40).map { k in
            let s = Double(k) / 39, a = -2.2 + 3.6 * s
            let grip = SIMD3(0.45 * sin(a), 1.0 + 0.25 * s, -7 + 0.45 * cos(a))
            let along = simd_normalize(SIMD3(sin(a + 0.6), 0.35 + 0.4 * s, cos(a + 0.6)))
            var across = simd_cross(along, SIMD3(0, 1, 0))
            across = simd_normalize(across - along * simd_dot(across, along))
            return (Double(k) / 60, grip, along, across)
        }
    }

    func rig(_ grip: SIMD3<Double>, _ along: SIMD3<Double>, _ across: SIMD3<Double>, camera: PictureCamera) -> RacketRig2D {
        let q = RacketPath3D.shown(grip, along, across, camera)!.map { SIMD2(Float($0.x), Float($0.y)) }
        let side = (q[3] - q[4]) / 2
        return RacketRig2D(grip: q[0], top: q[1], bottom: q[2], side: side, lean: along.z >= 0 ? 1 : -1)
    }

    @Test func theSwingComesBack() throws {
        let camera = PictureCamera(focal: PictureCamera.focal(mm35: 52, size: size), centre: SIMD2(960, -540), turn: matrix_identity_double3x3, place: .zero)
        let truth = swing()
        let drawn = truth.enumerated().map { (k, t) in (time: t.time, rig: rig(t.grip, t.along, t.across, camera: camera), key: k % 8 == 0) }
        let path = try #require(RacketPath3D.make(drawn, size: size, mm35: 52, lensFrom: "test"))
        #expect(path.poses.count == truth.count)
        var worstGrip = 0.0, worstTurn = 0.0
        for (p, t) in zip(path.poses, truth) {
            worstGrip = max(worstGrip, simd_distance(p.grip, t.grip))
            worstTurn = max(worstTurn, acos(min(1, simd_dot(p.along, t.along))) * 180 / .pi)
        }
        #expect(worstGrip < 0.05, "held \(worstGrip) m off")
        #expect(worstTurn < 4, "turned \(worstTurn)° off")
        #expect(path.meanMiss < 1.5, "misses its drawings by \(path.meanMiss) px")
    }
}

extension RacketPath3DTests {
    /// A frame set in 3D by hand stays exactly as set; the rest still come back.
    @Test func aFrameSetIn3DIsKept() throws {
        let camera = PictureCamera(focal: PictureCamera.focal(mm35: 52, size: size), centre: SIMD2(960, -540), turn: matrix_identity_double3x3, place: .zero)
        let truth = swing()
        let drawn = truth.map { t in (time: t.time, rig: rig(t.grip, t.along, t.across, camera: camera), key: false) }
        let t = truth[20]
        let set = RacketPath3D.Pose(time: t.time, grip: t.grip + SIMD3(0, 0.02, 0), along: t.along, across: t.across, miss: 0, lean: 1)
        let path = try #require(RacketPath3D.make(drawn, size: size, mm35: 52, lensFrom: "test", fixed: [t.time: set]))
        #expect(simd_distance(path.poses[20].grip, set.grip) < 1e-9)
        #expect(simd_distance(path.poses[10].grip, truth[10].grip) < 0.05)
    }
}
