import Foundation
import simd

/// The racket's 3D movement from the racket drawn on the video alone, the body left out: a rigid racket
/// of known size (handle to head, the head's oval) seen through the video's lens, so each frame's drawing
/// says where the racket is in metres from the camera and how it's turned, all but whether it leans
/// towards the camera or away; that's chosen so the swing turns smoothly. Then each frame is put right
/// with its neighbours (a racket moves smoothly), staying on what was drawn.
///
/// The camera's space: x along the picture's x, y up it, the camera at the origin looking down -z. A
/// camera held level (as filming tennis) has y up from the ground.
struct RacketPath3D: Equatable {
    struct Pose: Equatable {
        var time: Double
        /// Where it's held (metres, the camera's space).
        var grip: SIMD3<Double>
        /// From the handle to the head's top, and across the strings to the head's right side.
        var along: SIMD3<Double>
        var across: SIMD3<Double>
        /// How far its drawn points land from where the 3D racket shows (mean, pixels).
        var miss: Double
        /// The lean the drawing's oval was read with (±1, as `RacketRig2D.lean`).
        var lean: Float

        var face: SIMD3<Double> { simd_normalize(simd_cross(along, across)) }
        var head: SIMD3<Double> { grip + along * RacketPath3D.reach }
        var butt: SIMD3<Double> { grip - along * RacketPath3D.below }
    }

    var poses: [Pose]
    var camera: PictureCamera
    /// The lens it was worked out with (35 mm equivalent), and where that came from.
    var mm35: Double
    var lensFrom: String

    /// The racket's measures (metres): from the grip to the middle of the strings, the grip above the
    /// butt, the head's half length and half width.
    static let reach = 0.686 - 0.17 - 0.07, below = 0.07
    static let headAlong = Double(RacketRig2D.headAlong), headAcross = Double(RacketRig2D.headAcross)

    var meanMiss: Double { poses.isEmpty ? 0 : poses.reduce(0) { $0 + $1.miss } / Double(poses.count) }

    /// The pose nearest `t` (within `half`).
    func pose(at t: Double, half: Double) -> Pose? {
        poses.min { abs($0.time - t) < abs($1.time - t) }.flatMap { abs($0.time - t) <= half ? $0 : nil }
    }

    // MARK: Working it out

    /// The five points drawn: the grip, the head's top, its bottom, its right and left sides.
    static func drawn(_ r: RacketRig2D) -> [SIMD2<Double>] {
        let c = r.centre, s = r.side
        return [r.grip, r.top, r.bottom, c + s, c - s].map { SIMD2(Double($0.x), Double($0.y)) }
    }

    /// The same five points of a racket in 3D, through `camera` (nil: one behind it).
    static func shown(_ grip: SIMD3<Double>, _ along: SIMD3<Double>, _ across: SIMD3<Double>, _ camera: PictureCamera) -> [SIMD2<Double>]? {
        let c = grip + along * reach, a = along * headAlong, b = across * headAcross
        var out: [SIMD2<Double>] = []
        for p in [grip, c + a, c - a, c + b, c - b] {
            guard let q = camera.project(p) else { return nil }
            out.append(q)
        }
        return out
    }

    /// The racket over `drawn` (time, the rig drawn, and whether it's one of your keys), through a camera
    /// with a `mm35` lens on a picture `size` pixels. `outward` (where known): the way out of the body
    /// at the hand (from the chest to the hand, the camera's space): the racket's head always points out
    /// of the body, never back into it, so the lean that would turn it in is taken only if nothing else fits.
    ///
    /// The racket ends up in the stage's space: through `stage` (the camera fitted to the body, the
    /// stage's space to the camera's), so it's where it was beside the body; or, with none, moved so it's
    /// held round `anchor` on average. `fixed`: frames set in 3D by hand (the stage's space), kept as set.
    static func make(_ drawn: [(time: Double, rig: RacketRig2D, key: Bool)], outward: (Double) -> SIMD3<Double>? = { _ in nil },
                     size: CGSize, mm35: Double, lensFrom: String, stage: PictureCamera? = nil, anchor: SIMD3<Double>? = nil,
                     fixed: [Double: Pose] = [:]) -> RacketPath3D? {
        let frames = drawn.sorted { $0.time < $1.time }
        guard !frames.isEmpty, size.width > 0 else { return nil }
        // (Worked out in the camera's own space: x across the picture, y up it, looking down -z.)
        let camera = PictureCamera(focal: stage?.focal ?? PictureCamera.focal(mm35: mm35, size: size),
                                   centre: stage?.centre ?? SIMD2(Double(size.width) / 2, -Double(size.height) / 2),
                                   turn: matrix_identity_double3x3, place: .zero)
        var toCamera = stage
        func inCamera(_ p: Pose) -> Pose? {
            guard let f = toCamera else { return nil }
            var c = p
            c.grip = f.turn * p.grip + f.place
            c.along = f.turn * p.along
            c.across = f.turn * p.across
            return c
        }
        func fixedAt(_ t: Double) -> Pose? { fixed.first { abs($0.key - t) < 1e-4 }?.value }
        // Each frame read both ways (leaning towards the camera, or away).
        // (Without the body's camera, the stage's space is the camera's moved: known once the path is.)
        var both: [[Pose]] = frames.map { f in [1, -1].compactMap { lean in single(f.rig, lean: Float(lean), time: f.time, camera: camera) } }
        if toCamera == nil {
            let all = both.compactMap(\.first)
            let mean = all.reduce(SIMD3<Double>.zero) { $0 + $1.grip } / Double(max(1, all.count))
            toCamera = PictureCamera(focal: camera.focal, centre: camera.centre, turn: matrix_identity_double3x3, place: mean - (anchor ?? mean))
        }
        for k in frames.indices {
            guard let set = fixedAt(frames[k].time), var c = inCamera(set) else { continue }
            if let q = shown(c.grip, c.along, c.across, camera) {
                let target: [SIMD2<Double>] = RacketPath3D.drawn(frames[k].rig)
                var sum = 0.0
                for (a, b) in zip(q, target) { sum += simd_distance(a, b) }
                c.miss = sum / Double(target.count)
            }
            both[k] = [c]
        }
        guard both.allSatisfy({ !$0.isEmpty }) else { return nil }
        // The leans chosen over the whole swing: least miss, and least turn from frame to frame (a racket
        // can't flip over between two frames); at your keys, the lean you drew counts too.
        let out = frames.map { outward($0.time).map { simd_normalize($0) } }
        func cost(_ p: Pose, _ k: Int) -> Double {
            var c = p.miss + (frames[k].key && p.lean != frames[k].rig.lean ? 15 : 0)
            if let o = out[k] { c += 120 * max(0, -simd_dot(p.along, o) + 0.05) }
            return c
        }
        func turn(_ a: Pose, _ b: Pose) -> Double {
            let d1 = acos(min(1, max(-1, simd_dot(a.along, b.along)))), d2 = acos(min(1, max(-1, simd_dot(a.face, b.face))))
            return (d1 + d2) * 180 / .pi * 0.4
        }
        var total = both[0].map { cost($0, 0) }, back: [[Int]] = [both[0].map { _ in 0 }]
        for k in 1..<max(1, both.count) where both.count > 1 {
            var next: [Double] = [], from: [Int] = []
            for p in both[k] {
                let options = both[k - 1].indices.map { total[$0] + turn(both[k - 1][$0], p) }
                let best = options.indices.min { options[$0] < options[$1] }!
                next.append(options[best] + cost(p, k)); from.append(best)
            }
            total = next; back.append(from)
        }
        var pick = total.indices.min { total[$0] < total[$1] }!
        var poses = [Pose](repeating: both[0][0], count: both.count)
        for k in stride(from: both.count - 1, through: 0, by: -1) {
            poses[k] = both[k][pick]
            pick = back[k][pick]
        }
        // A frame far nearer or further than those round it (the drawing's head foreshortened, read as
        // further than it is) starts again from between them.
        for k in poses.indices where poses.count > 4 && fixedAt(frames[k].time) == nil {
            let round = (max(0, k - 4)...min(poses.count - 1, k + 4)).filter { $0 != k }.map { poses[$0].grip.z }.sorted()
            let middle = round[round.count / 2]
            if abs(poses[k].grip.z - middle) > 0.35 {
                var start = poses[k]
                start.grip *= middle / start.grip.z
                poses[k] = refine(start, rig: frames[k].rig, camera: camera, near: nil)
            }
        }
        // Smoothly: each frame put right towards its neighbours, staying on its drawing.
        for _ in 0..<12 where poses.count > 2 {
            var smoothed = poses
            for k in poses.indices where fixedAt(frames[k].time) == nil {
                let a = poses[max(0, k - 1)], b = poses[min(poses.count - 1, k + 1)]
                let near = (grip: (a.grip + b.grip) / 2, along: simd_normalize(a.along + b.along), across: simd_normalize(a.across + b.across))
                smoothed[k] = refine(poses[k], rig: frames[k].rig, camera: camera, near: k == 0 || k == poses.count - 1 ? nil : near)
            }
            poses = smoothed
        }
        // Into the stage's space.
        guard let f = toCamera else { return nil }
        let undo = f.turn.transpose
        let staged = poses.map { p -> Pose in
            var o = p
            o.grip = undo * (p.grip - f.place)
            o.along = undo * p.along
            o.across = undo * p.across
            return o
        }
        return RacketPath3D(poses: staged, camera: f, mm35: mm35, lensFrom: lensFrom)
    }

    /// One frame read with a lean: the head's oval read as a near-enough far camera at the racket's
    /// distance (its size in the picture gives that), then put right through the real lens.
    static func single(_ rig: RacketRig2D, lean: Float, time: Double, camera: PictureCamera) -> Pose? {
        let f = camera.focal
        let along = Double(simd_length(rig.top - rig.bottom)) / (2 * headAlong), across = Double(simd_length(rig.side)) / headAcross
        let handle = Double(simd_distance(rig.grip, rig.centre)) / reach
        let perMetre = max(along, across, handle, 1)
        let c = SIMD2(Double(rig.centre.x), Double(rig.centre.y))
        let depth = f / perMetre
        let ray = SIMD3((c.x - camera.centre.x) / f, (c.y - camera.centre.y) / f, -1)
        let at = ray * depth
        let fit = PictureFit({ camera.project($0) ?? .zero }, at: at)
        var r = rig
        r.lean = lean
        guard let solved = r.solve(fit, size: 1) else { return nil }
        let centre = ray * (depth / Double(solved.near))
        let u = SIMD3<Double>(Double(solved.along.x), Double(solved.along.y), Double(solved.along.z))
        let v = SIMD3<Double>(Double(solved.across.x), Double(solved.across.y), Double(solved.across.z))
        let start = Pose(time: time, grip: centre - u * reach, along: u, across: simd_normalize(v - u * simd_dot(v, u)), miss: 0, lean: lean)
        return refine(start, rig: rig, camera: camera, near: nil)
    }

    /// `pose` put right (Levenberg-Marquardt on where it's held and how it's turned) to land its five
    /// points where they're drawn, and (`near`) not far from its neighbours.
    static func refine(_ pose: Pose, rig: RacketRig2D, camera: PictureCamera, near: (grip: SIMD3<Double>, along: SIMD3<Double>, across: SIMD3<Double>)?) -> Pose {
        let target = drawn(rig)
        // (A centimetre off its neighbours counts as much as 1.5 pixels off the drawing; 1° as 2 pixels.)
        let gripWeight = 150.0, turnWeight = 2 * 180 / Double.pi
        func residuals(_ p: Pose) -> [Double]? {
            guard let q = shown(p.grip, p.along, p.across, camera) else { return nil }
            var r: [Double] = []
            for (a, b) in zip(q, target) { r.append(a.x - b.x); r.append(a.y - b.y) }
            if let near {
                let g = (p.grip - near.grip) * gripWeight, u = (p.along - near.along) * turnWeight, v = (p.across - near.across) * turnWeight
                r += [g.x, g.y, g.z, u.x, u.y, u.z, v.x, v.y, v.z]
            }
            return r
        }
        func moved(_ p: Pose, _ s: [Double]) -> Pose {
            var out = p
            out.grip += SIMD3(s[0], s[1], s[2])
            let w = SIMD3(s[3], s[4], s[5]), angle = simd_length(w)
            if angle > 1e-12 {
                let q = simd_quatd(angle: angle, axis: w / angle)
                out.along = simd_normalize(q.act(p.along))
                let x = q.act(p.across)
                out.across = simd_normalize(x - out.along * simd_dot(x, out.along))
            }
            return out
        }
        var p = pose, lambda = 1e-3
        guard var r = residuals(p) else { return pose }
        for _ in 0..<25 {
            var jac: [[Double]] = []
            for i in 0..<6 {
                var s = [Double](repeating: 0, count: 6); s[i] = 1e-5
                guard let r2 = residuals(moved(p, s)) else { return p }
                jac.append(zip(r2, r).map { ($0 - $1) / 1e-5 })
            }
            var a = [[Double]](repeating: [Double](repeating: 0, count: 6), count: 6), b = [Double](repeating: 0, count: 6)
            for i in 0..<6 {
                for j in 0..<6 { a[i][j] = zip(jac[i], jac[j]).reduce(0) { $0 + $1.0 * $1.1 } }
                a[i][i] *= 1 + lambda
                b[i] = -zip(jac[i], r).reduce(0) { $0 + $1.0 * $1.1 }
            }
            guard let step = PictureCamera.solve(a, b) else { break }
            let tried = moved(p, step)
            if let r2 = residuals(tried), r2.reduce(0, { $0 + $1 * $1 }) < r.reduce(0, { $0 + $1 * $1 }) {
                p = tried; r = r2; lambda = max(1e-7, lambda / 3)
                if step.reduce(0, { $0 + $1 * $1 }) < 1e-14 { break }
            } else {
                lambda *= 4
                if lambda > 1e8 { break }
            }
        }
        if let q = shown(p.grip, p.along, p.across, camera) {
            p.miss = zip(q, target).reduce(0) { $0 + simd_distance($1.0, $1.1) } / Double(target.count)
        }
        return p
    }
}
