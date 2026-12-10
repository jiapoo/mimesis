import Testing
import simd
@testable import MimesisKit

/// The racket drawn over the picture gives back the 3D racket it was drawn from.
struct RacketRig2DTests {
    // A camera a little turned, 400 pixels a metre.
    let fit = PictureFit { p in
        let yaw = 0.4, x = p.x * cos(yaw) + p.z * sin(yaw)
        return SIMD2(100 + 400 * x, -50 + 400 * p.y)
    }

    @Test func wayAndFaceComeBack() {
        let grip = SIMD3<Float>(0.1, 1.0, 0.2), reach: Float = 0.5
        for lean in [Float(1), -1] {
            let flat = simd_normalize(SIMD3<Float>(0.6, 0.5, 0.1))
            let along = simd_normalize(flat + fit.depth * lean * 0.7)
            let head = grip + along * reach
            let face = simd_normalize(simd_cross(along, SIMD3(0, 0, 1)))
            let rig = RacketRig2D(grip: fit.point(grip), tip: fit.point(head), lean: simd_dot(along, fit.depth) < 0 ? -1 : 1,
                                  face: RacketRig2D.faceTurn(face, along: along, depth: fit.depth))
            let back = rig.along(fit, reach: reach)
            #expect(simd_distance(back, along) < 1e-3)
            #expect(simd_distance(RacketRig2D.faceWay(rig.face, along: back, depth: fit.depth), face) < 1e-3)
            // Flipping the lean looks the same in the picture.
            let flipped = rig.flipped
            let other = flipped.along(fit, reach: reach)
            #expect(simd_distance(fit.way(other), fit.way(along)) < 1e-2)
            #expect(simd_distance(flipped.faceHandle(fit, along: other, size: 1), rig.faceHandle(fit, along: back, size: 1)) < 0.05)
            // ... but its face arrow goes to the other side.
            let a = rig.faceArrow(fit, along: back, length: 0.1), b = flipped.faceArrow(fit, along: other, length: 0.1)
            #expect(simd_distance(a.way, -b.way) < 0.05)
        }
    }

    @Test func faceHandleFindsItsTurn() {
        let rig = RacketRig2D(grip: SIMD2(0, 0), tip: SIMD2(150, 80), lean: 1, face: 0.6)
        let along = rig.along(fit, reach: 0.5)
        let handle = rig.faceHandle(fit, along: along, size: 1)
        var other = rig
        other.face = 0.2
        let found = other.faceTurn(towards: handle, fit, along: along, size: 1)
        var check = rig
        check.face = found
        #expect(simd_distance(check.faceHandle(fit, along: along, size: 1), handle) < 1.5)
    }
}
