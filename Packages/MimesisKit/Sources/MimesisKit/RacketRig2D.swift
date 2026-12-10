import Foundation
import simd

/// The straight projection that puts the 3D body over the picture (`StagePane.fitPicture`): a point of
/// the stage's space (moved as the body travelled) to the picture's pixels (y up from the top edge, as
/// the finder's points), the camera taken as far off.
struct PictureFit {
    let origin: SIMD2<Double>
    /// The picture's x and y as straight maps of a point.
    let rx: SIMD3<Double>, ry: SIMD3<Double>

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

/// A racket drawn over the picture to put it right: where the hand holds it, the top of its head (easier
/// to see than the middle of its strings, and further from the hand, so its way is surer), which way it
/// leans (towards the camera or away: the picture can't tell), and its strings' turn about its length
/// (`face`, radians: 0 its strings facing the camera, as near as its lean lets them).
struct RacketRig2D: Equatable {
    var grip: SIMD2<Float>
    var tip: SIMD2<Float>
    var lean: Float
    var face: Float

    /// A racket's head: half its length along the racket and half its width across (metres, at size 1).
    static let headAlong: Float = 0.17, headAcross: Float = 0.13

    /// The way the racket goes in 3D for this picture, the top of its head `reach` from the hand: leaning
    /// out of the picture as far as its length there says (flat, if it's drawn longer than it is).
    func along(_ fit: PictureFit, reach: Float) -> SIMD3<Float> {
        let flat = fit.lifted(tip - grip), length = simd_length(flat)
        guard length > 1e-6 else { return fit.depth * (lean < 0 ? -1 : 1) }
        guard length < reach else { return flat / length }
        return simd_normalize(flat + fit.depth * (lean < 0 ? -1 : 1) * (reach * reach - length * length).squareRoot())
    }

    /// Drawn longer than the racket reaches (by its picture), so it can't lie there.
    func tooLong(_ fit: PictureFit, reach: Float) -> Bool { simd_length(fit.lifted(tip - grip)) > reach * 1.03 }

    /// The middle of the strings in the picture, for the racket going `along`.
    func centre(_ fit: PictureFit, along: SIMD3<Float>, size: Float) -> SIMD2<Float> { tip - fit.way(along * Self.headAlong * size) }

    /// The way the strings face as it shows in the picture (an arrow out of the strings): of the two
    /// rackets that look alike (`flipped`), on opposite sides.
    func faceArrow(_ fit: PictureFit, along: SIMD3<Float>, length: Float) -> (way: SIMD2<Float>, towards: Bool) {
        let n = Self.faceWay(face, along: along, depth: fit.depth)
        return (fit.way(n * length), simd_dot(n, fit.depth) >= 0)
    }

    /// The same racket in the picture, leaning the other way (towards the camera or away) with its strings
    /// as they'd look then: its face arrow goes to the other side.
    var flipped: RacketRig2D { var r = self; r.lean = -lean; r.face = -face; return r }

    /// The two ways square to the racket the face turns between: nearest the camera, and across.
    static func axes(along: SIMD3<Float>, depth: SIMD3<Float>) -> (toward: SIMD3<Float>, across: SIMD3<Float>) {
        var toward = depth - along * simd_dot(depth, along)
        if simd_length(toward) < 1e-4 {
            // (Pointing at the camera: any way square to it.)
            toward = simd_cross(along, abs(along.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0))
        }
        toward = simd_normalize(toward)
        return (toward, simd_normalize(simd_cross(along, toward)))
    }

    /// The way the strings face, for this rig's face turn.
    static func faceWay(_ face: Float, along: SIMD3<Float>, depth: SIMD3<Float>) -> SIMD3<Float> {
        let a = axes(along: along, depth: depth)
        return simd_normalize(a.toward * cos(face) + a.across * sin(face))
    }

    /// The face turn that faces the strings `face`.
    static func faceTurn(_ face: SIMD3<Float>, along: SIMD3<Float>, depth: SIMD3<Float>) -> Float {
        let a = axes(along: along, depth: depth)
        return atan2(simd_dot(face, a.across), simd_dot(face, a.toward))
    }

    /// The edge of the head across the strings (where the face's handle is), in the picture.
    func faceHandle(_ fit: PictureFit, along: SIMD3<Float>, size: Float) -> SIMD2<Float> {
        let n = Self.faceWay(face, along: along, depth: fit.depth)
        return centre(fit, along: along, size: size) + fit.way(simd_normalize(simd_cross(n, along)) * Self.headAcross * size)
    }

    /// The head's rim in the picture (the frame its strings lie in, seen from the camera).
    func rim(_ fit: PictureFit, along: SIMD3<Float>, size: Float, count: Int = 40) -> [SIMD2<Float>] {
        let n = Self.faceWay(face, along: along, depth: fit.depth), across = simd_normalize(simd_cross(n, along))
        let head = centre(fit, along: along, size: size)
        return (0...count).map { k in
            let a = Float(k) / Float(count) * 2 * .pi
            return head + fit.way(along * (cos(a) * Self.headAlong * size) + across * (sin(a) * Self.headAcross * size))
        }
    }

    /// The face turn whose handle comes nearest `point` in the picture (the nearer to the turn it has, of
    /// two that look alike).
    func faceTurn(towards point: SIMD2<Float>, _ fit: PictureFit, along: SIMD3<Float>, size: Float) -> Float {
        var best = face, score = Float.infinity
        for k in 0..<360 {
            let f = Float(k) * .pi / 180
            var r = self
            r.face = f
            let miss = simd_distance(r.faceHandle(fit, along: along, size: size), point)
            let turn = abs(remainder(f - face, 2 * .pi))
            if miss + turn * 2 < score { score = miss + turn * 2; best = f }
        }
        return best
    }
}
