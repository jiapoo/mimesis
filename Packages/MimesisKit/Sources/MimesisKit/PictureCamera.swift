import AVFoundation
import Foundation
import os
import simd

/// The camera that filmed the clip, as a real one: a pinhole at a place and turned a way, its focal length
/// in the picture's pixels. Parts nearer it show bigger (which the straight, far-off `PictureFit` can't
/// show). Fitted to where the AI saw the body in the picture against the 3D body (`fit`).
struct PictureCamera: Equatable, Codable {
    /// The focal length, in the picture's pixels.
    var focal: Double
    /// Where the lens's axis meets the picture (its middle), in the picture's coordinates (y up from the
    /// top edge, so negative down it).
    var centre: SIMD2<Double>
    /// The stage's space to the camera's: x along the picture's x, y along its y, the camera looking down
    /// its -z.
    var turn: simd_double3x3
    var place: SIMD3<Double>

    init(focal: Double, centre: SIMD2<Double>, turn: simd_double3x3, place: SIMD3<Double>) {
        self.focal = focal
        self.centre = centre
        self.turn = turn
        self.place = place
    }

    // (Kept: the turn by its three columns.)
    private enum CodingKeys: String, CodingKey { case focal, centre, turn, place }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        focal = try c.decode(Double.self, forKey: .focal)
        centre = try c.decode(SIMD2<Double>.self, forKey: .centre)
        let columns = try c.decode([SIMD3<Double>].self, forKey: .turn)
        guard columns.count == 3 else { throw DecodingError.dataCorruptedError(forKey: .turn, in: c, debugDescription: "three columns") }
        turn = simd_double3x3(columns: (columns[0], columns[1], columns[2]))
        place = try c.decode(SIMD3<Double>.self, forKey: .place)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(focal, forKey: .focal)
        try c.encode(centre, forKey: .centre)
        try c.encode([turn.columns.0, turn.columns.1, turn.columns.2], forKey: .turn)
        try c.encode(place, forKey: .place)
    }

    /// A point of the stage's space in the picture (nil: behind the camera).
    func project(_ p: SIMD3<Double>) -> SIMD2<Double>? {
        let c = turn * p + place
        let depth = -c.z
        guard depth > 0.05 else { return nil }
        return centre + focal * SIMD2(c.x, c.y) / depth
    }

    /// How far a point is from the camera, along its axis (metres).
    func depth(_ p: SIMD3<Double>) -> Double { -(turn * p + place).z }

    /// The focal length in the picture's pixels for a lens of `mm35` millimetres (35 mm equivalent), the
    /// picture `size` pixels (the 35 mm frame's diagonal: 43.27 mm).
    static func focal(mm35: Double, size: CGSize) -> Double {
        mm35 / 43.27 * (Double(size.width * size.width + size.height * size.height)).squareRoot()
    }

    /// The camera fitted to `points` (each a 3D point, where it was seen, how much it counts), starting
    /// from the straight fit (`origin`, `rx`, `ry`): the camera's ways from it, its distance from the scale
    /// and the focal length, then put right step by step (Gauss-Newton on its turn and place) to land the
    /// points where they were seen. With the weighted mean miss in pixels.
    static func fit(_ points: [(p: SIMD3<Double>, q: SIMD2<Double>, w: Double)], focal: Double, size: CGSize,
                    straight: (origin: SIMD2<Double>, rx: SIMD3<Double>, ry: SIMD3<Double>)) -> (camera: PictureCamera, miss: Double)? {
        guard points.count >= 6 else { return nil }
        let scale = (simd_length(straight.rx) + simd_length(straight.ry)) / 2
        guard scale > 1e-6 else { return nil }
        let x = simd_normalize(straight.rx)
        var y = straight.ry - x * simd_dot(straight.ry, x)
        guard simd_length(y) > 1e-9 else { return nil }
        y = simd_normalize(y)
        let z = simd_cross(x, y)
        let turn = simd_double3x3(rows: [x, y, z])
        let centre = SIMD2(Double(size.width) / 2, -Double(size.height) / 2)
        // (Where the points are: at the distance the scale says, seen where the straight fit puts them.)
        let total = points.reduce(0) { $0 + $1.w }
        guard total > 0 else { return nil }
        let middle = points.reduce(SIMD3<Double>.zero) { $0 + $1.p * $1.w } / total
        let distance = focal / scale
        let seen = straight.origin + SIMD2(simd_dot(straight.rx, middle), simd_dot(straight.ry, middle))
        let c = SIMD3((seen.x - centre.x) * distance / focal, (seen.y - centre.y) * distance / focal, -distance)
        var camera = PictureCamera(focal: focal, centre: centre, turn: turn, place: c - turn * middle)
        func misses(_ cam: PictureCamera) -> [Double]? {
            var out: [Double] = []
            for point in points {
                guard let q = cam.project(point.p) else { return nil }
                let w = point.w.squareRoot()
                out.append((q.x - point.q.x) * w); out.append((q.y - point.q.y) * w)
            }
            return out
        }
        func moved(_ cam: PictureCamera, _ d: [Double]) -> PictureCamera {
            var out = cam
            let spin = SIMD3(d[0], d[1], d[2])
            let angle = simd_length(spin)
            if angle > 1e-12 { out.turn = simd_double3x3(simd_quatd(angle: angle, axis: spin / angle)) * cam.turn }
            out.place = (angle > 1e-12 ? simd_double3x3(simd_quatd(angle: angle, axis: spin / angle)) : matrix_identity_double3x3) * cam.place
                + SIMD3(d[3], d[4], d[5])
            return out
        }
        guard var r = misses(camera) else { return nil }
        var lambda = 1e-3
        for _ in 0..<30 {
            // (The misses' rates of change, a little each way.)
            var jacobian: [[Double]] = []
            for k in 0..<6 {
                var d = [Double](repeating: 0, count: 6)
                d[k] = k < 3 ? 1e-5 : 1e-4
                guard let r2 = misses(moved(camera, d)) else { return nil }
                jacobian.append(zip(r2, r).map { ($0 - $1) / d[k] })
            }
            var a = [[Double]](repeating: [Double](repeating: 0, count: 6), count: 6), b = [Double](repeating: 0, count: 6)
            for i in 0..<6 {
                for j in 0..<6 { a[i][j] = zip(jacobian[i], jacobian[j]).reduce(0) { $0 + $1.0 * $1.1 } }
                a[i][i] *= 1 + lambda
                b[i] = -zip(jacobian[i], r).reduce(0) { $0 + $1.0 * $1.1 }
            }
            guard let step = solve(a, b) else { break }
            let tried = moved(camera, step)
            if let r2 = misses(tried), r2.reduce(0, { $0 + $1 * $1 }) < r.reduce(0, { $0 + $1 * $1 }) {
                camera = tried; r = r2; lambda = max(1e-7, lambda / 3)
                if step.reduce(0, { $0 + $1 * $1 }) < 1e-14 { break }
            } else {
                lambda *= 4
            }
        }
        // (The mean miss in pixels, by weight.)
        var miss = 0.0
        for point in points { if let q = camera.project(point.p) { miss += simd_distance(q, point.q) * point.w } }
        return (camera, miss / total)
    }

    /// `a x = b` for a small square `a` (Gaussian elimination with pivoting).
    static func solve(_ a: [[Double]], _ b: [Double]) -> [Double]? {
        var m = a, v = b
        let n = v.count
        for col in 0..<n {
            guard let pivot = (col..<n).max(by: { abs(m[$0][col]) < abs(m[$1][col]) }), abs(m[pivot][col]) > 1e-15 else { return nil }
            m.swapAt(col, pivot); v.swapAt(col, pivot)
            for row in (col + 1)..<n {
                let f = m[row][col] / m[col][col]
                for k in col..<n { m[row][k] -= f * m[col][k] }
                v[row] -= f * v[col]
            }
        }
        var x = [Double](repeating: 0, count: n)
        for row in stride(from: n - 1, through: 0, by: -1) {
            x[row] = (v[row] - ((row + 1)..<n).reduce(0) { $0 + m[row][$1] * x[$1] }) / m[row][row]
        }
        return x
    }
}

extension PictureFit {
    /// The straight fit that matches `fit` closely round `point` (a centimetre each way): how a real camera
    /// shows the parts there, nearer ones bigger.
    init(_ fit: (SIMD3<Double>) -> SIMD2<Double>, at point: SIMD3<Double>) {
        let h = 0.01
        let o = fit(point)
        let ex = (fit(point + SIMD3(h, 0, 0)) - o) / h, ey = (fit(point + SIMD3(0, h, 0)) - o) / h, ez = (fit(point + SIMD3(0, 0, h)) - o) / h
        self.init(origin: o - SIMD2(simd_dot(SIMD3(ex.x, ey.x, ez.x), point), simd_dot(SIMD3(ex.y, ey.y, ez.y), point)),
                  rx: SIMD3(ex.x, ey.x, ez.x), ry: SIMD3(ex.y, ey.y, ez.y))
    }
}

/// Each video's lens, as it says (35 mm equivalent; nil: it doesn't say), and the one chosen as fitting
/// best where it doesn't; and what the log's been told of each.
@MainActor
enum FixLens {
    static var mm35: [URL: Double?] = [:]
    static var chosen: [URL: Double] = [:]
    static var said: Set<URL> = []
    /// Each video's camera, fitted once (nil inside: the far-off fit's kept), and those being fitted.
    static var cameras: [URL: PictureCamera?] = [:]
    static var working: Set<URL> = []

    /// What the video says its lens was (an iPhone writes it), read once.
    static func load(_ url: URL) async {
        guard mm35[url] == nil else { return }
        let asset = AVURLAsset(url: url)
        var found: Double?
        for item in (try? await asset.loadMetadata(for: .quickTimeMetadata)) ?? [] {
            let key = item.identifier?.rawValue ?? ""
            guard key.contains("focal_length.35mm_equivalent") else { continue }
            if let n = try? await item.load(.numberValue) { found = n.doubleValue }
            else if let text = try? await item.load(.stringValue) { found = Double(text) }
        }
        mm35[url] = .some(found)
    }

    static func say(_ url: URL, _ text: String) {
        guard !said.contains(url) else { return }
        said.insert(url)
        Logger(subsystem: "com.ljworkshop.mimesis", category: "Fix").notice("Camera for \(url.lastPathComponent, privacy: .public): \(text, privacy: .public)")
    }
}
