import Testing
import simd
@testable import MimesisKit

/// The racket's head drawn over the picture as four points on its rim gives back the 3D racket it was
/// drawn from: its way, how its strings face, and how near the camera it is.
struct RacketRig2DTests {
    // A camera a little turned, 400 pixels a metre.
    let fit = PictureFit { p in
        let yaw = 0.4, x = p.x * cos(yaw) + p.z * sin(yaw)
        return SIMD2(100 + 400 * x, -50 + 400 * p.y)
    }

    /// Rackets every way round: leaning towards and away, strings turned.
    func rackets() -> [(along: SIMD3<Float>, face: SIMD3<Float>)] {
        var out: [(SIMD3<Float>, SIMD3<Float>)] = []
        for lean in [Float(0.8), 0.2, -0.3, -0.9] {
            for turn in [Float(0), 0.7, 1.4, 2.3] {
                let along = simd_normalize(simd_normalize(SIMD3<Float>(0.6, 0.5, 0.1)) + fit.depth * lean)
                var square = simd_cross(along, SIMD3(0, 1, 0))
                square = simd_normalize(square)
                let other = simd_cross(along, square)
                out.append((along, simd_normalize(square * cos(turn) + other * sin(turn))))
            }
        }
        return out
    }

    @Test func wayFaceAndNearnessComeBack() throws {
        let centre = SIMD3<Float>(0.3, 1.2, 0.1)
        for (along, face) in rackets() {
            for size in [Float(1), 1.25] {
                // Drawn as a racket `size` times as big (nearer the camera), solved as a racket of size 1.
                let rig = RacketRig2D.head(grip: .zero, centre: centre, along: along, face: face, size: size, fit: fit)
                let solved = try #require(rig.solve(fit, size: 1))
                #expect(simd_dot(solved.along, along) > 0.995, "along \(along) face \(face)")
                #expect(simd_dot(solved.face, face) > 0.99, "face \(face) along \(along)")
                #expect(abs(solved.near - size) < 0.01)
            }
        }
    }

    @Test func theFlipLooksTheSameButFacesTheOtherSide() throws {
        for (along, face) in rackets() {
            let rig = RacketRig2D.head(grip: .zero, centre: SIMD3(0, 1, 0), along: along, face: face, size: 1, fit: fit)
            let a = try #require(rig.solve(fit, size: 1)), b = try #require(rig.flipped.solve(fit, size: 1))
            // The same in the picture: the head's halves as drawn.
            #expect(simd_distance(fit.way(a.along), fit.way(b.along)) < 0.5)
            // Leaning the other way out of the picture, its arrow to the other side.
            #expect(simd_dot(a.along, fit.depth) * simd_dot(b.along, fit.depth) <= 1e-4)
            let arrowA = rig.faceArrow(fit, solved: a, length: 0.1), arrowB = rig.flipped.faceArrow(fit, solved: b, length: 0.1)
            #expect(simd_distance(arrowA, -arrowB) < 0.5)
        }
    }

    @Test func theHandleFollowsTheHead() throws {
        let (along, face) = rackets()[5]
        let grip3 = SIMD3<Float>(0, 1, 0), reach: Float = 0.45
        var rig = RacketRig2D.head(grip: fit.point(grip3), centre: grip3 + along * reach, along: along, face: face, size: 1, fit: fit)
        let solved = try #require(rig.solve(fit, size: 1))
        #expect(simd_distance(rig.handleFor(fit, solved: solved, reach: reach), rig.grip) < 0.5)
        #expect(!rig.handleOff(fit, solved: solved, reach: reach))
        rig.grip += SIMD2(150, 0)
        #expect(rig.handleOff(fit, solved: solved, reach: reach))
    }
}
