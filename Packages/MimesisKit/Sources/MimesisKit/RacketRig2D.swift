import Foundation
import simd

/// The straight projection that puts the 3D body over the picture (`StagePane.fitPicture`): a point of
/// the stage's space (moved as the body travelled) to the picture's pixels (y up from the top edge, as
/// the finder's points), the camera taken as far off.
struct PictureFit: Codable, Hashable {
    let origin: SIMD2<Double>
    /// The picture's x and y as straight maps of a point.
    let rx: SIMD3<Double>, ry: SIMD3<Double>

    init(origin: SIMD2<Double>, rx: SIMD3<Double>, ry: SIMD3<Double>) {
        self.origin = origin
        self.rx = rx
        self.ry = ry
    }

    init(_ fit: (SIMD3<Double>) -> SIMD2<Double>) {
        let o = fit(.zero), ex = fit(SIMD3(1, 0, 0)) - o, ey = fit(SIMD3(0, 1, 0)) - o, ez = fit(SIMD3(0, 0, 1)) - o
        origin = o
        rx = SIMD3(ex.x, ey.x, ez.x)
        ry = SIMD3(ex.y, ey.y, ez.y)
    }

    func callAsFunction(_ p: SIMD3<Double>) -> SIMD2<Double> { origin + SIMD2(simd_dot(rx, p), simd_dot(ry, p)) }

    /// A point of the stage's space (Float) to the picture.
    func point(_ p: SIMD3<Float>) -> SIMD2<Float> {
        let q = self(SIMD3(Double(p.x), Double(p.y), Double(p.z)))
        return SIMD2(Float(q.x), Float(q.y))
    }

    /// A way in 3D as it shows in the picture (pixels).
    func way(_ v: SIMD3<Float>) -> SIMD2<Float> {
        let d = SIMD3(Double(v.x), Double(v.y), Double(v.z))
        return SIMD2(Float(simd_dot(rx, d)), Float(simd_dot(ry, d)))
    }

    /// The way along which the picture shows nothing (towards or away from the camera: one camera can't tell).
    var depth: SIMD3<Float> {
        let c = simd_normalize(simd_cross(rx, ry))
        return SIMD3(Float(c.x), Float(c.y), Float(c.z))
    }

    /// How many pixels a metre is, across the picture.
    var perMetre: Double { (simd_length(rx) + simd_length(ry)) / 2 }

    /// The shortest way in 3D that shows as `d` in the picture (in the picture's plane).
    func lifted(_ d: SIMD2<Float>) -> SIMD3<Float> {
        let g = simd_double2x2(rows: [SIMD2(simd_dot(rx, rx), simd_dot(rx, ry)), SIMD2(simd_dot(ry, rx), simd_dot(ry, ry))])
        guard abs(g.determinant) > 1e-12 else { return .zero }
        let c = g.inverse * SIMD2(Double(d.x), Double(d.y))
        let v = rx * c.x + ry * c.y
        return SIMD3(Float(v.x), Float(v.y), Float(v.z))
    }

    var usable: Bool { simd_length(simd_cross(rx, ry)) > 1e-9 }
}

/// A racket drawn over the picture to put it right: where the hand holds it (`grip`), and its head as
/// four points on its rim: the top, the bottom (where the shaft comes in), and its sides (`side`: from
/// the head's middle to its right side; the left mirrored). The head's oval gives the racket's way in 3D,
/// how its strings face, and how near the camera it is (`Solved.near`: drawn bigger than at the body's
/// distance, it's nearer), all but one thing the picture can't tell: whether it leans towards the camera
/// or away (`lean`, ±1), its strings then facing the other side.
struct RacketRig2D: Codable, Hashable {
    var grip: SIMD2<Float>
    var top: SIMD2<Float>
    var bottom: SIMD2<Float>
    var side: SIMD2<Float>
    var lean: Float

    /// A racket's head: half its length along the racket and half its width across (metres, at size 1).
    static let headAlong: Float = 0.17, headAcross: Float = 0.13

    /// The middle of the strings, in the picture.
    var centre: SIMD2<Float> { (top + bottom) / 2 }
    /// The head's halves in the picture: along it (to the top) and across it (to the right side).
    var halfAlong: SIMD2<Float> { (top - bottom) / 2 }

    /// The racket in 3D as its head's drawn: its way along (to the head), across its strings (to the
    /// right side), the way its strings face, and how much bigger it shows than at the body's distance.
    struct Solved {
        var along: SIMD3<Float>
        var across: SIMD3<Float>
        var face: SIMD3<Float>
        var near: Float
    }

    /// The head's oval taken back to 3D. Its halves along and across are the head's own two halves,
    /// square to each other, seen by a far camera: three conditions for the three things the picture
    /// doesn't show (how far each half goes towards the camera, and how near the racket is).
    func solve(_ fit: PictureFit, size: Float) -> Solved? {
        let n = fit.depth, a = Self.headAlong * size, b = Self.headAcross * size
        let u = fit.lifted(halfAlong), v = fit.lifted(side)
        let p = simd_length_squared(u), q = simd_length_squared(v), c = simd_dot(u, v)
        guard p > 1e-10 || q > 1e-10 else { return nil }
        // (a²b²)x² − (a²q + b²p)x + (pq − c²) = 0, x the nearness squared: the larger root (the other leaves
        // a half shorter than it shows).
        let A = a * a * b * b, B = a * a * q + b * b * p, C = p * q - c * c
        let x = (B + max(0, B * B - 4 * A * C).squareRoot()) / (2 * A)
        let k = x.squareRoot()
        let sign: Float = lean < 0 ? -1 : 1
        var alpha = sign * max(0, a * a * x - p).squareRoot()
        var beta: Float
        if abs(alpha) > 1e-5 * max(a, 1e-3) {
            beta = -c / alpha
        } else {
            alpha = 0
            beta = sign * max(0, b * b * x - q).squareRoot()
        }
        let along = simd_normalize(u + n * alpha), across = simd_normalize(v + n * beta)
        // (Its strings face along × across: the side the arrow's drawn.)
        let face = simd_normalize(simd_cross(along, across))
        guard along.x.isFinite, across.x.isFinite, face.x.isFinite else { return nil }
        return Solved(along: along, across: across, face: face, near: k)
    }

    /// The same picture, the racket leaning the other way (towards the camera or away): its strings face
    /// the other side, its arrow on the other side.
    var flipped: RacketRig2D { var r = self; r.lean = -lean; return r }

    /// The head's rim in the picture (exact: a far camera keeps an oval's halves its halves).
    func rim(count: Int = 40) -> [SIMD2<Float>] {
        let c = centre, u = halfAlong
        return (0...count).map { k in
            let t = Float(k) / Float(count) * 2 * .pi
            return c + u * cos(t) + side * sin(t)
        }
    }

    /// The way the strings face as it shows in the picture (an arrow out of the strings, `length` metres
    /// as near as the racket is).
    func faceArrow(_ fit: PictureFit, solved: Solved, length: Float) -> SIMD2<Float> {
        fit.way(solved.face * length * solved.near)
    }

    /// Where the handle would be for this head (`reach`: metres from where it's held to the middle of the
    /// strings), and whether the handle drawn is far from it: the head and the handle can't both be right.
    func handleFor(_ fit: PictureFit, solved: Solved, reach: Float) -> SIMD2<Float> {
        centre - fit.way(solved.along * reach * solved.near)
    }

    func handleOff(_ fit: PictureFit, solved: Solved, reach: Float) -> Bool {
        let expected = handleFor(fit, solved: solved, reach: reach)
        return simd_distance(expected, grip) > max(simd_length(halfAlong), 4) * 0.9
    }

    /// The head as the 3D racket has it: its middle at `centre` (stage space), its ways, size and lean.
    static func head(grip: SIMD2<Float>, centre: SIMD3<Float>, along: SIMD3<Float>, face: SIMD3<Float>, size: Float, fit: PictureFit) -> RacketRig2D {
        let across = simd_normalize(simd_cross(face, along))
        let a = along * headAlong * size, b = across * headAcross * size
        let leanWay = abs(simd_dot(along, fit.depth)) > 1e-3 ? simd_dot(along, fit.depth) : simd_dot(across, fit.depth)
        return RacketRig2D(grip: grip, top: fit.point(centre + a), bottom: fit.point(centre - a), side: fit.way(b), lean: leanWay < 0 ? -1 : 1)
    }
}

/// A frame's racket put right on the video and not finished yet (Fix's Edit on video): drawn (its rig and
/// the picture's fit that frame), left out, or back to what was detected. Kept with the clip and saved.
enum RigDraft: Codable, Hashable { case rig(RacketRig2D, PictureFit), hidden, detected }

extension RacketRig2D {
    /// The racket on the picture at `t`, between the keys drawn (Fix's 2D pass): the keys themselves just
    /// as drawn; between two, either a smooth curve through the keys alone (each point on a Catmull-Rom
    /// curve), or (`follow`, by the stretch's first key) the racket as detected there (`base`) bent so it
    /// passes through both keys. Outside the keys: nil (what was detected, as it is). The lean is the
    /// nearer key's.
    static func between(_ keys: [(time: Double, rig: RacketRig2D)], follow: Set<Double> = [], at t: Double,
                        base: (Double) -> RacketRig2D? = { _ in nil }) -> RacketRig2D? {
        let keys = keys.sorted { $0.time < $1.time }
        guard let first = keys.first, let last = keys.last, t >= first.time, t <= last.time else { return nil }
        if let key = keys.first(where: { abs($0.time - t) < 1e-6 }) { return key.rig }
        guard let after = keys.firstIndex(where: { $0.time > t }), after > 0 else { return nil }
        let a = keys[after - 1], b = keys[after]
        let s = Float((t - a.time) / max(1e-9, b.time - a.time))
        let lean = s < 0.5 ? a.rig.lean : b.rig.lean
        if follow.contains(where: { abs($0 - a.time) < 1e-6 }), let here = base(t), let atA = base(a.time), let atB = base(b.time) {
            // (Each point moved as the keys move it from what was detected, eased from one key to the next.)
            let w = s * s * (3 - 2 * s)
            func bent(_ p: KeyPath<RacketRig2D, SIMD2<Float>>) -> SIMD2<Float> {
                here[keyPath: p] + (a.rig[keyPath: p] - atA[keyPath: p]) * (1 - w) + (b.rig[keyPath: p] - atB[keyPath: p]) * w
            }
            return RacketRig2D(grip: bent(\.grip), top: bent(\.top), bottom: bent(\.bottom), side: bent(\.side), lean: lean)
        }
        // A smooth curve through the keys (Catmull-Rom; the ends' neighbours mirrored).
        let p0 = after >= 2 ? keys[after - 2] : nil, p3 = after + 1 < keys.count ? keys[after + 1] : nil
        func curve(_ p: KeyPath<RacketRig2D, SIMD2<Float>>) -> SIMD2<Float> {
            let y1 = a.rig[keyPath: p], y2 = b.rig[keyPath: p]
            let y0 = p0?.rig[keyPath: p] ?? (2 * y1 - y2), y3 = p3?.rig[keyPath: p] ?? (2 * y2 - y1)
            // (Tangents scaled for keys unevenly apart.)
            let d = Float(b.time - a.time)
            let m1 = (y2 - y0) / Float(b.time - (p0?.time ?? (2 * a.time - b.time))) * d
            let m2 = (y3 - y1) / Float((p3?.time ?? (2 * b.time - a.time)) - a.time) * d
            let s2 = s * s, s3 = s2 * s
            return (2 * s3 - 3 * s2 + 1) * y1 + (s3 - 2 * s2 + s) * m1 + (-2 * s3 + 3 * s2) * y2 + (s3 - s2) * m2
        }
        return RacketRig2D(grip: curve(\.grip), top: curve(\.top), bottom: curve(\.bottom), side: curve(\.side), lean: lean)
    }
}
