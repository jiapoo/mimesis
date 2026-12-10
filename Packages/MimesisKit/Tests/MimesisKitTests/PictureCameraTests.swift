import Foundation
import Testing
import simd
@testable import MimesisKit

/// A body seen by a real camera 6 m off: the camera fitted to it lands its points where they were seen
/// (far better than the far-off fit can), and the local straight fit round a point matches it there.
struct PictureCameraTests {
    @Test func aRealCameraComesBack() throws {
        let size = CGSize(width: 1920, height: 1080)
        let focal = PictureCamera.focal(mm35: 26, size: size)
        let x = simd_normalize(SIMD3<Double>(1, 0, 0.3)), y = SIMD3<Double>(0, 1, 0), z = simd_cross(x, y)
        let truth = PictureCamera(focal: focal, centre: SIMD2(960, -540), turn: simd_double3x3(rows: [x, y, z]), place: SIMD3(0.1, -0.9, -6))
        // A body's worth of points, a metre and more deep.
        var points: [(p: SIMD3<Double>, q: SIMD2<Double>, w: Double)] = []
        for i in 0..<40 {
            let p = SIMD3(Double(i % 5) * 0.2 - 0.4, Double(i / 5) * 0.22, Double((i * 7) % 6) * 0.25 - 0.6)
            points.append((p, try #require(truth.project(p)), 1))
        }
        // The far-off fit, least squares, to start from.
        var a = simd_double4x4(), bx = SIMD4<Double>.zero, by = SIMD4<Double>.zero
        for point in points {
            let row = SIMD4(point.p, 1)
            a += simd_double4x4(columns: (row * row.x, row * row.y, row * row.z, row * row.w))
            bx += row * point.q.x; by += row * point.q.y
        }
        let fx = a.inverse * bx, fy = a.inverse * by
        let straightMiss = points.reduce(0) { $0 + simd_distance(SIMD2(simd_dot(fx, SIMD4($1.p, 1)), simd_dot(fy, SIMD4($1.p, 1))), $1.q) } / Double(points.count)
        let found = try #require(PictureCamera.fit(points, focal: focal, size: size,
                                                   straight: (SIMD2(fx.w, fy.w), SIMD3(fx.x, fx.y, fx.z), SIMD3(fy.x, fy.y, fy.z))))
        #expect(found.miss < 0.5, "miss \(found.miss)")
        #expect(found.miss < straightMiss / 4, "\(found.miss) vs far-off \(straightMiss)")
        // Round a point, the local straight fit is the camera's.
        let at = SIMD3<Double>(0.1, 0.8, 0.2)
        let local = PictureFit({ found.camera.project($0)! }, at: at)
        #expect(simd_distance(local(at), found.camera.project(at)!) < 1e-6)
        #expect(simd_distance(local(at + SIMD3(0.05, 0, 0)), found.camera.project(at + SIMD3(0.05, 0, 0))!) < 0.5)
    }
}
