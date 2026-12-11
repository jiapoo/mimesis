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
struct RacketPath3D: Equatable, Codable {
    struct Pose: Equatable, Codable {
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
        /// How blurred the video is here (0 sharp, 1 a smear as long as the head): the racket moving
        /// fast for the camera's shutter. Shown blurred in 3D too.
        var blur: Double? = nil

        var face: SIMD3<Double> { simd_normalize(simd_cross(along, across)) }
        var head: SIMD3<Double> { grip + along * RacketPath3D.reach }
        var butt: SIMD3<Double> { grip - along * RacketPath3D.below }
        /// The top of the head: its furthest point from the handle (what the path follows, as on the video).
        var tip: SIMD3<Double> { head + along * RacketPath3D.headAlong }
        /// How it's turned, as one turn from the stage's ways (x across, y along, z the back of its face:
        /// right-handed).
        var turn: simd_quatd {
            let x = simd_normalize(across), y = simd_normalize(along)
            return simd_quatd(simd_double3x3(columns: (x, y, simd_normalize(simd_cross(x, y)))))
        }
        /// Turned to `q` (the stage's ways to the racket's), where it's held kept.
        func turned(to q: simd_quatd) -> Pose {
            var p = self
            p.along = simd_normalize(q.act(SIMD3(0, 1, 0)))
            let x = q.act(SIMD3(1, 0, 0))
            p.across = simd_normalize(x - p.along * simd_dot(x, p.along))
            return p
        }
    }

    var poses: [Pose]
    var camera: PictureCamera
    /// The lens it was worked out with (35 mm equivalent), and where that came from.
    var mm35: Double
    var lensFrom: String

    /// The racket's measures (metres): from the grip to the middle of the strings, the grip above the
    /// butt, the head's half length and half width.
    static let reach = 0.686 - 0.17 - 0.07, below = 0.07
    /// How fast a racket can turn (degrees a second): a pro's round contact is about 2,000.
    static let maxTurnRate = 2500.0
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

    /// How close to the hand Match the hand brings the handle (metres): 0, at it (the racket still its
    /// own 3D, not bound to the hand).
    static let nearHand = 0.0
    /// The racket's handle brought near the hand in every frame (`hands`: where the hand's grip closes,
    /// as the body holds a racket): a frame whose grip is further than
    /// `within` from where `hands` says the hand is then (the stage's space) is moved towards it till
    /// it's that far, the rest left; evened out over a few frames so the racket doesn't jerk, then kept
    /// within again. Each frame's posture is kept (where the head points, which way the strings face).
    /// Not held: the racket stays its own 3D, beside the body. `before`, `after`: how far the handle is
    /// from the hand on average; `worst`: the furthest after (metres).
    func held(by hands: [Double: SIMD3<Double>], within: Double = RacketPath3D.nearHand) -> (path: RacketPath3D, frames: Int, before: Double, after: Double, worst: Double)? {
        var out = self
        let at: [Int: SIMD3<Double>] = Dictionary(uniqueKeysWithValues: poses.indices.compactMap { k in
            hands.first(where: { abs($0.key - poses[k].time) < 1e-4 }).map { (k, $0.value) } })
        guard !at.isEmpty else { return nil }
        func clamp(_ g: SIMD3<Double>, _ hand: SIMD3<Double>) -> SIMD3<Double> {
            let d = g - hand, n = simd_length(d)
            return n > within ? hand + d * (within / n) : g
        }
        var grips = poses.map(\.grip)
        for (k, hand) in at { grips[k] = clamp(grips[k], hand) }
        var even = grips
        for k in grips.indices where at[k] != nil {
            let near = (max(0, k - 2)...min(grips.count - 1, k + 2)).filter { at[$0] != nil }
            even[k] = near.map { grips[$0] }.reduce(.zero, +) / Double(near.count)
        }
        var before = 0.0, after = 0.0, worst = 0.0
        for (k, hand) in at {
            before += simd_distance(poses[k].grip, hand)
            out.poses[k].grip = clamp(even[k], hand)
            let d = simd_distance(out.poses[k].grip, hand)
            after += d; worst = max(worst, d)
        }
        let n = Double(at.count)
        return (out, at.count, before / n, after / n, worst)
    }

    /// The path moved as one piece to lie along `hands` (where the hand is at each time, the stage's
    /// space): sized about the camera (`size`, so each frame still lands on the picture where it did) and
    /// shifted (`shift`), least squares. Each frame's posture stays; the racket isn't put in the hand.
    /// `before` and `after`: how far the handle is from the hand, on average (metres).
    /// `onDrawings`: sized only, no shift, so every frame stays exactly where it lands on the picture
    /// (only how far off the racket is changes).
    func matched(to hands: [Double: SIMD3<Double>], onDrawings: Bool = false) -> (path: RacketPath3D, size: Double, shift: SIMD3<Double>, before: Double, after: Double)? {
        let pairs = poses.compactMap { p in hands.first { abs($0.key - p.time) < 1e-4 }.map { (grip: p.grip, hand: $0.value) } }
        guard pairs.count >= 3 else { return nil }
        let eye = -(camera.turn.transpose * camera.place)
        let a = pairs.map { $0.grip - eye }, b = pairs.map { $0.hand - eye }
        let am = a.reduce(.zero, +) / Double(a.count), bm = b.reduce(.zero, +) / Double(b.count)
        var num = 0.0, den = 0.0
        for (x, y) in zip(a, b) { num += simd_dot(x - am, y - bm); den += simd_length_squared(x - am) }
        var size = min(2, max(0.5, den > 1e-9 ? num / den : 1)), shift = bm - am * size
        if onDrawings {
            // (Sized alone: s·(grip − eye) on the hand, least squares.)
            var n = 0.0, d = 0.0
            for (x, y) in zip(a, b) { n += simd_dot(x, y); d += simd_length_squared(x) }
            size = min(2, max(0.5, d > 1e-9 ? n / d : 1))
            shift = .zero
        }
        var out = self
        for k in out.poses.indices { out.poses[k].grip = eye + (poses[k].grip - eye) * size + shift }
        let before = pairs.map { simd_distance($0.grip, $0.hand) }.reduce(0, +) / Double(pairs.count)
        let after = zip(a, b).map { simd_distance($0 * size + shift, $1) }.reduce(0, +) / Double(pairs.count)
        return (out, size, shift, before, after)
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
            // (The lean you drew is only a hint: a foreshortened racket's is easily misread.)
            var c = p.miss + (frames[k].key && p.lean != frames[k].rig.lean ? 6 : 0)
            if let o = out[k] { c += 120 * max(0, -simd_dot(p.along, o) + 0.05) }
            return c
        }
        // (A racket turns at most about 2,500° a second, even round contact: faster than that between two
        // frames is a lean read the wrong way, and costs far more than any drawing's lean.)
        func turn(_ a: Pose, _ b: Pose) -> Double {
            let d1 = acos(min(1, max(-1, simd_dot(a.along, b.along)))), d2 = acos(min(1, max(-1, simd_dot(a.face, b.face))))
            let degrees = (d1 + d2) * 180 / .pi, dt = max(1e-3, abs(b.time - a.time))
            return degrees * 0.4 + 3 * max(0, d1 * 180 / .pi - maxTurnRate * dt)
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

// MARK: The whole swing at once

extension RacketPath3D {
    /// A frame of the swing to fit: what's drawn there (nil: nothing, the curve goes through), how much it
    /// counts (your keys 1, what the AI saw a little), whether it's one of your keys.
    struct Frame {
        var time: Double
        var rig: RacketRig2D?
        var weight: Double
        var key: Bool
        /// How much smoothness counts here (1 as usual; less lets the movement turn a corner: a sharp
        /// key, contact).
        var jolt: Double = 1
    }

    /// How hard the swing is kept smooth: pixels a centimetre of jolt costs (a jolt: how far a frame is
    /// from where its neighbours' straight line would put it), and a degree of turn's jolt; eased where
    /// the racket's fast (`fast`, m/s), so contact isn't rounded off.
    static let joltPerCm = 1.5, joltPerDegree = 2.0, fast = 8.0
    /// How far (pixels) a drawing can be off the smooth movement before it counts only half.
    static let keySoftness = 10.0
    /// How much smoother the racket moves towards and away from the camera than across the picture: depth
    /// comes only from how big a drawn head looks (the least sure thing in a drawing, worse through a
    /// long lens), across and up from where it's drawn.
    static let depthStiffness = 4.0

    /// The racket over the whole swing at once: one smooth 3D movement fitted to every frame drawn, each
    /// by how much it counts, through the video's lens; frames set in 3D (`fixed`) held as set. Started
    /// from each frame read alone (`make`, over the frames drawn), the frames between filled in, then put
    /// right all together (Levenberg-Marquardt): where each lands on the picture against how smoothly the
    /// racket moves and turns. Between drawn frames it goes where the smooth movement takes it, so a change
    /// at one frame carries to the frames round it. The blur (`Pose.blur`): from how far the head moves
    /// on the picture in a frame against its own length.
    static func fit(_ frames: [Frame], outward: (Double) -> SIMD3<Double>? = { _ in nil }, size: CGSize, mm35: Double, lensFrom: String,
                    stage: PictureCamera? = nil, anchor: SIMD3<Double>? = nil, fixed: [Double: Pose] = [:], smoothness: Double = 1) -> RacketPath3D? {
        let frames = frames.sorted { $0.time < $1.time }
        let drawn = frames.compactMap { f in f.rig.map { (time: f.time, rig: $0, key: f.key) } }
        guard drawn.count >= 2, let start = make(drawn, outward: outward, size: size, mm35: mm35, lensFrom: lensFrom, stage: stage, anchor: anchor, fixed: fixed)
        else { return nil }
        let camera = start.camera
        // Every frame's start: as read where drawn, else between the frames read either side.
        var poses = frames.map { f -> Pose in
            if let p = start.poses.first(where: { abs($0.time - f.time) < 1e-6 }) { return p }
            let before = start.poses.last { $0.time < f.time }, after = start.poses.first { $0.time > f.time }
            var p: Pose
            if let a = before, let b = after {
                let s = (f.time - a.time) / (b.time - a.time)
                let along = simd_normalize(a.along * (1 - s) + b.along * s)
                let across = a.across * (1 - s) + b.across * s
                p = Pose(time: f.time, grip: a.grip * (1 - s) + b.grip * s, along: along,
                         across: simd_normalize(across - along * simd_dot(across, along)), miss: 0, lean: s < 0.5 ? a.lean : b.lean)
            } else {
                p = before ?? after!
                p.time = f.time
            }
            return p
        }
        func fixedAt(_ t: Double) -> Pose? { fixed.first { abs($0.key - t) < 1e-4 }?.value }
        for k in poses.indices { if let set = fixedAt(frames[k].time) { poses[k] = set } }
        // Drawings are guides, not measurements (a lean misread, a foreshortened head): solved once as
        // drawn, then again with each frame counting less the further the smooth movement had to stay
        // from it (robust, Cauchy: a frame `keySoftness` px off counts half), and blurred frames less.
        let base = frames.map(\.weight)
        var weights = base
        poses = solve(poses, frames: frames, weights: weights, camera: camera, fixed: fixedAt, smoothness: smoothness)
        var blur = blurs(poses, camera: camera)
        for _ in 0..<3 {
            for k in frames.indices {
                var miss = 0.0
                if let rig = frames[k].rig, let q = shown(poses[k].grip, poses[k].along, poses[k].across, camera) {
                    miss = zip(q, RacketPath3D.drawn(rig)).reduce(0) { $0 + simd_distance($1.0, $1.1) } / 5
                }
                let r = miss / keySoftness
                weights[k] = base[k] / (1 + r * r) * (1 - (frames[k].key ? 0.5 : 0.8) * blur[k])
            }
            poses = solve(poses, frames: frames, weights: weights, camera: camera, fixed: fixedAt, smoothness: smoothness)
            blur = blurs(poses, camera: camera)
        }
        for k in poses.indices {
            poses[k].blur = blur[k]
            poses[k].miss = 0
            if let rig = frames[k].rig, let q = shown(poses[k].grip, poses[k].along, poses[k].across, camera) {
                poses[k].miss = zip(q, RacketPath3D.drawn(rig)).reduce(0) { $0 + simd_distance($1.0, $1.1) } / 5
            }
        }
        return RacketPath3D(poses: poses, camera: camera, mm35: mm35, lensFrom: lensFrom)
    }

    /// How blurred each frame is: how far the head's middle moves on the picture over a frame (half to the
    /// frame before, half to the one after), against the head's own length there; 0 below a third of it.
    static func blurs(_ poses: [Pose], camera: PictureCamera) -> [Double] {
        let heads = poses.map { p -> (SIMD2<Double>, Double)? in
            let c = p.grip + p.along * reach
            guard let m = camera.project(c), let top = camera.project(c + p.along * headAlong), let bottom = camera.project(c - p.along * headAlong),
                  let right = camera.project(c + p.across * headAcross), let left = camera.project(c - p.across * headAcross) else { return nil }
            return (m, max(simd_distance(top, bottom), simd_distance(right, left)))
        }
        return poses.indices.map { k in
            guard let (m, length) = heads[k], length > 1 else { return 0 }
            var moved: [Double] = []
            if k > 0, let (a, _) = heads[k - 1] { moved.append(simd_distance(a, m)) }
            if k + 1 < poses.count, let (b, _) = heads[k + 1] { moved.append(simd_distance(b, m)) }
            guard !moved.isEmpty else { return 0 }
            let streak = moved.reduce(0, +) / Double(moved.count) / length
            return min(1, max(0, (streak - 0.33) / 0.67))
        }
    }

    /// The pose at `t` between the frames either side (where it is, and how it's turned, in between).
    func interpolated(at t: Double) -> Pose? {
        guard let first = poses.first, let last = poses.last else { return nil }
        if t <= first.time { return first }
        if t >= last.time { return last }
        guard let i = poses.firstIndex(where: { $0.time >= t }), i > 0 else { return nil }
        let a = poses[i - 1], b = poses[i], s = (t - a.time) / max(1e-9, b.time - a.time)
        let along = simd_normalize(a.along * (1 - s) + b.along * s), across = a.across * (1 - s) + b.across * s
        var p = s < 0.5 ? a : b
        p.time = t
        p.grip = a.grip * (1 - s) + b.grip * s
        p.along = along
        p.across = simd_normalize(across - along * simd_dot(across, along))
        return p
    }

    /// Levenberg-Marquardt over every frame at once: each frame's grip (3) and turn (3); residuals, each
    /// drawn frame's five points on the picture (by its weight), a frame set in 3D held, and the jolt of
    /// the grip and of the racket's two ways at each frame against the two either side. The system is
    /// banded (a frame only touches its neighbours), solved as such: quick for a whole clip.
    static func solve(_ start: [Pose], frames: [Frame], weights: [Double], camera: PictureCamera, fixed: (Double) -> Pose?, smoothness: Double) -> [Pose] {
        let n = start.count
        guard n >= 3 else { return start }
        let targets = frames.map { $0.rig.map(drawn) }
        let sets = frames.map { fixed($0.time) }
        // (The frames' spacing, for the jolt where frames aren't evenly apart; a typical gap's its unit.)
        let gaps = (1..<n).map { start[$0].time - start[$0 - 1].time }.sorted()
        let unit = max(1e-4, gaps[gaps.count / 2])
        // (Slower where the racket's fast: its speed at each frame, from where it starts.)
        let speed: [Double] = (0..<n).map { k in
            let a = max(0, k - 1), b = min(n - 1, k + 1)
            let ha = start[a].grip + start[a].along * reach, hb = start[b].grip + start[b].along * reach
            return simd_distance(ha, hb) / max(1e-6, start[b].time - start[a].time)
        }
        let gripJolt = joltPerCm * 100 * smoothness, turnJolt = joltPerDegree * 180 / .pi * smoothness
        // (The camera's own depth way, in the racket's space; a jolt along it counts `depthStiffness` times.)
        let zc = simd_normalize(SIMD3(camera.turn[0, 2], camera.turn[1, 2], camera.turn[2, 2]))
        func deep(_ g: SIMD3<Double>) -> SIMD3<Double> { g + zc * ((depthStiffness - 1) * simd_dot(g, zc)) }
        func moved(_ p: Pose, _ s: ArraySlice<Double>) -> Pose {
            var out = p
            let i = s.startIndex
            out.grip += SIMD3(s[i], s[i + 1], s[i + 2])
            let w = SIMD3(s[i + 3], s[i + 4], s[i + 5]), angle = simd_length(w)
            if angle > 1e-12 {
                let q = simd_quatd(angle: angle, axis: w / angle)
                out.along = simd_normalize(q.act(p.along))
                let x = q.act(p.across)
                out.across = simd_normalize(x - out.along * simd_dot(x, out.along))
            }
            return out
        }
        // The jolt's weights at frame k (1...n-2) for k-1, k, k+1.
        func jolt(_ k: Int, _ poses: [Pose]) -> (c: [Double], scale: Double) {
            let h1 = poses[k].time - poses[k - 1].time, h2 = poses[k + 1].time - poses[k].time
            let a = 2 * unit * unit / ((h1 + h2) * max(1e-9, h1)), b = 2 * unit * unit / ((h1 + h2) * max(1e-9, h2))
            return ([a, -(a + b), b], frames[k].jolt / (1 + speed[k] / fast))
        }
        func pointResiduals(_ p: Pose, _ k: Int) -> [Double] {
            guard let target = targets[k], weights[k] > 0, let q = shown(p.grip, p.along, p.across, camera) else { return [] }
            let w = weights[k].squareRoot()
            return zip(q, target).flatMap { [w * ($0.x - $1.x), w * ($0.y - $1.y)] }
        }
        func setResiduals(_ p: Pose, _ k: Int) -> [Double] {
            guard let set = sets[k] else { return [] }
            let g = (p.grip - set.grip) * 1e5, u = (p.along - set.along) * 1e4, v = (p.across - set.across) * 1e4
            return [g.x, g.y, g.z, u.x, u.y, u.z, v.x, v.y, v.z]
        }
        func joltResiduals(_ k: Int, _ poses: [Pose]) -> [Double] {
            let (c, scale) = jolt(k, poses)
            let g = deep((poses[k - 1].grip * c[0] + poses[k].grip * c[1] + poses[k + 1].grip * c[2]) * gripJolt * scale)
            let u = (poses[k - 1].along * c[0] + poses[k].along * c[1] + poses[k + 1].along * c[2]) * turnJolt * scale
            let v = (poses[k - 1].across * c[0] + poses[k].across * c[1] + poses[k + 1].across * c[2]) * turnJolt * scale
            return [g.x, g.y, g.z, u.x, u.y, u.z, v.x, v.y, v.z]
        }
        func cost(_ poses: [Pose]) -> Double {
            var total = 0.0
            for k in 0..<n {
                for r in pointResiduals(poses[k], k) + setResiduals(poses[k], k) { total += r * r }
                if k > 0 && k < n - 1 { for r in joltResiduals(k, poses) { total += r * r } }
            }
            return total
        }
        func skew(_ a: SIMD3<Double>) -> [[Double]] { [[0, -a.z, a.y], [a.z, 0, -a.x], [-a.y, a.x, 0]] }

        var poses = start, lambda = 1e-3, now = cost(poses)
        let size = 6 * n, band = 17
        for _ in 0..<20 {
            // The normal equations, banded: h[i][d] = H(i, i - d).
            var h = [[Double]](repeating: [Double](repeating: 0, count: band + 1), count: size)
            var g = [Double](repeating: 0, count: size)
            // (A residual block over frames `at`, its rows `r`, and for each frame its 6 columns.)
            func add(_ r: [Double], _ blocks: [(frame: Int, jac: [[Double]])]) {
                for (fa, ja) in blocks {
                    for i in 0..<6 {
                        let gi = 6 * fa + i
                        var dot = 0.0
                        for row in r.indices { dot += ja[row][i] * r[row] }
                        g[gi] += dot
                        for (fb, jb) in blocks {
                            for j in 0..<6 {
                                let gj = 6 * fb + j
                                guard gj <= gi, gi - gj <= band else { continue }
                                var s = 0.0
                                for row in r.indices { s += ja[row][i] * jb[row][j] }
                                h[gi][gi - gj] += s
                            }
                        }
                    }
                }
            }
            for k in 0..<n {
                // The points on the picture, and the frame set in 3D: their own frame alone (numerically).
                let r0 = pointResiduals(poses[k], k) + setResiduals(poses[k], k)
                if !r0.isEmpty {
                    var jac = [[Double]](repeating: [Double](repeating: 0, count: 6), count: r0.count)
                    for i in 0..<6 {
                        var step = [Double](repeating: 0, count: 6); step[i] = 1e-6
                        let p = moved(poses[k], step[...])
                        let r1 = pointResiduals(p, k) + setResiduals(p, k)
                        guard r1.count == r0.count else { continue }
                        for row in r0.indices { jac[row][i] = (r1[row] - r0[row]) / 1e-6 }
                    }
                    add(r0, [(k, jac)])
                }
                // The jolt: three frames, worked out exactly.
                if k > 0 && k < n - 1 {
                    let r = joltResiduals(k, poses), (c, scale) = jolt(k, poses)
                    var blocks: [(frame: Int, jac: [[Double]])] = []
                    for (m, frame) in [k - 1, k, k + 1].enumerated() {
                        var jac = [[Double]](repeating: [Double](repeating: 0, count: 6), count: 9)
                        let a = gripJolt * scale * c[m], b = turnJolt * scale * c[m]
                        // (I + (k-1) zc zcᵀ, scaled.)
                        for i in 0..<3 { for j in 0..<3 { jac[i][j] = a * ((i == j ? 1 : 0) + (depthStiffness - 1) * zc[i] * zc[j]) } }
                        // (Turned by w, a way moves by w × it: -skew(it) w.)
                        let su = skew(poses[frame].along), sv = skew(poses[frame].across)
                        for i in 0..<3 { for j in 0..<3 { jac[3 + i][3 + j] = -b * su[i][j]; jac[6 + i][3 + j] = -b * sv[i][j] } }
                        blocks.append((frame, jac))
                    }
                    add(r, blocks)
                }
            }
            // Damped, then solved by its band (Cholesky).
            var improved = false
            while lambda < 1e9 {
                var a = h
                for i in 0..<size { a[i][0] = h[i][0] * (1 + lambda) + 1e-9 }
                guard let step = bandSolve(a, g.map { -$0 }, band: band) else { lambda *= 10; continue }
                let tried = (0..<n).map { moved(poses[$0], step[(6 * $0)..<(6 * $0 + 6)]) }
                let c = cost(tried)
                if c < now {
                    let gain = (now - c) / max(now, 1e-12)
                    poses = tried; now = c; lambda = max(1e-7, lambda / 3); improved = true
                    if gain < 1e-6 { return poses }
                    break
                }
                lambda *= 4
            }
            if !improved { break }
        }
        return poses
    }

    /// `a x = b` for a symmetric banded `a` (`a[i][d]` = A(i, i - d), d ≤ `band`), by Cholesky; nil if it
    /// isn't positive definite.
    static func bandSolve(_ a: [[Double]], _ b: [Double], band: Int) -> [Double]? {
        let n = b.count
        var l = a
        for i in 0..<n {
            for d in stride(from: min(i, band), through: 0, by: -1) {
                let j = i - d
                var s = l[i][d]
                for k in max(0, i - band)..<j where j - k <= band { s -= l[i][i - k] * l[j][j - k] }
                if d == 0 {
                    guard s > 1e-15 else { return nil }
                    l[i][0] = s.squareRoot()
                } else {
                    l[i][d] = s / l[j][0]
                }
            }
        }
        var y = b
        for i in 0..<n {
            var s = y[i]
            for k in max(0, i - band)..<i { s -= l[i][i - k] * y[k] }
            y[i] = s / l[i][0]
        }
        var x = y
        for i in stride(from: n - 1, through: 0, by: -1) {
            var s = x[i]
            for k in (i + 1)..<min(n, i + band + 1) { s -= l[k][k - i] * x[k] }
            x[i] = s / l[i][0]
        }
        return x
    }
}

// MARK: Through the keys set in 3D

extension RacketPath3D {
    /// The racket at `times` through the keys set in 3D (`keys`), and only those: each key just as set;
    /// between two, turned in one smooth curve through the keys (Catmull-Rom on the turns), never the long
    /// way round, and with the racket's two faces taken as the same (a racket turned half over about its
    /// length looks the same), so it never flips between keys: the face turns as little as it can. Where
    /// it's held: by the hand (`hand`, where the hand's grip closes then), with each key's own way off the
    /// hand carried smoothly between keys (none, for keys set at the hand). Outside the keys: nothing.
    static func through(_ keys: [Pose], times: [Double], hand: (Double) -> SIMD3<Double>?) -> [Pose] {
        let keys = keys.sorted { $0.time < $1.time }
        guard let first = keys.first, let last = keys.last else { return [] }
        // Each key's turn: of its two looks-the-same turns, the one nearer the key before's.
        var q: [simd_quatd] = []
        for k in keys {
            let a = k.turn, b = a * simd_quatd(angle: .pi, axis: SIMD3(0, 1, 0))
            guard let prev = q.last else { q.append(a); continue }
            func gap(_ x: simd_quatd) -> Double { 1 - abs(simd_dot(x.vector, prev.vector)) }
            var pick = gap(b) < gap(a) - 1e-9 ? b : a
            if simd_dot(pick.vector, prev.vector) < 0 { pick = simd_quatd(vector: -pick.vector) }
            q.append(pick)
        }
        let offsets = keys.map { k in hand(k.time).map { k.grip - $0 } }
        let t = keys.map(\.time)
        func towards(_ a: simd_quatd, _ b: simd_quatd, _ s: Double) -> simd_quatd {
            var b = b
            if simd_dot(a.vector, b.vector) < 0 { b = simd_quatd(vector: -b.vector) }
            let d = simd_normalize(a.inverse * b), angle = 2 * atan2(simd_length(d.imag), d.real)
            guard angle > 1e-9 else { return a }
            return simd_normalize(a * simd_quatd(angle: angle * s, axis: simd_normalize(d.imag)))
        }
        func s(_ x: Double, _ from: Double, _ to: Double) -> Double { to - from > 1e-12 ? (x - from) / (to - from) : 0 }
        func spline<T>(_ p: [T], _ x: Double, a: Int, b: Int, mix: (T, T, Double) -> T) -> T {
            let t0 = a > 0 ? t[a - 1] : t[a] - (t[b] - t[a]), p0 = a > 0 ? p[a - 1] : p[a]
            let t3 = b + 1 < t.count ? t[b + 1] : t[b] + (t[b] - t[a]), p3 = b + 1 < p.count ? p[b + 1] : p[b]
            let a1 = mix(p0, p[a], s(x, t0, t[a])), a2 = mix(p[a], p[b], s(x, t[a], t[b])), a3 = mix(p[b], p3, s(x, t[b], t3))
            let b1 = mix(a1, a2, s(x, t0, t[b])), b2 = mix(a2, a3, s(x, t[a], t3))
            return mix(b1, b2, s(x, t[a], t[b]))
        }
        var out: [Pose] = []
        for x in times where x >= first.time - 1e-4 && x <= last.time + 1e-4 {
            if let k = keys.first(where: { abs($0.time - x) < 1e-4 }) { out.append(k); continue }
            guard let b = keys.firstIndex(where: { $0.time > x }), b > 0 else { continue }
            let a = b - 1
            var p = keys[abs(x - t[a]) <= abs(t[b] - x) ? a : b].turned(to: spline(q, x, a: a, b: b, mix: towards))
            p.time = x
            p.miss = 0
            p.blur = nil
            if let h = hand(x), offsets.allSatisfy({ $0 != nil }) {
                p.grip = h + spline(offsets.map { $0! }, x, a: a, b: b) { $0 + ($1 - $0) * $2 }
            } else {
                p.grip = spline(keys.map(\.grip), x, a: a, b: b) { $0 + ($1 - $0) * $2 }
            }
            out.append(p)
        }
        return out
    }
}
