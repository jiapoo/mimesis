import Foundation
import MotionCore
import MotionKit

/// What Animate keeps with a clip (saved in its racket file, undone with the rest): how each racket key
/// eases, the moment of contact, the swing's phases where set by hand, how much your layers count, and
/// the stretch the racket's held in the hand.
struct AnimateData: Codable, Hashable {
    /// How the racket's movement passes through a key (by its time): smooth (the default), sharp (a
    /// corner: smoothing let go there, as at contact), or held (a 3D key kept still till the next key).
    var ease: [Double: AnimateEase] = [:]
    /// The moment the ball's hit: smoothing eased round it, the head's speed read there. Nil: the fastest frame.
    var contact: Double?
    /// The swing's phases set by hand (by `AnimatePhase.rawValue`); the rest worked out from the racket.
    var phases: [String: Double] = [:]
    /// How much your own layers of turns count (0: the AI's body alone, 1: as you set them).
    var mix: Double = 1
    /// The racket in the hand only over this stretch (once Make 3D + racket has joined them); its own 3D
    /// outside it. Nil: held all through.
    var held: ClosedRange<Double>?
    /// How long the racket takes to go into the hand and out of it at the held stretch's ends (seconds).
    var heldEase: Double = 0.1
    /// The feet kept planted: while a foot's still on the court, the body's slide across the floor
    /// put right so it stays where it landed.
    var plant = false

    var isEmpty: Bool { self == AnimateData() }

    /// How far the racket's in the hand at `t` (0 its own, 1 held): eased in and out over `heldEase`
    /// at the held stretch's ends (smoothstep). Held all through with no stretch.
    func holdWeight(at t: Double) -> Double {
        guard let held else { return 1 }
        let e = max(1e-3, heldEase)
        let into = min(max((t - (held.lowerBound - e)) / e, 0), 1), out = min(max(((held.upperBound + e) - t) / e, 0), 1)
        let u = min(into, out)
        return u * u * (3 - 2 * u)
    }
}

// MARK: Feet planted

extension Clip {
    /// How far the body's moved across the floor (x, z) at `t` to keep a planted foot where it landed:
    /// zero unless Animate's Feet planted is on. A foot's planted while it's low and nearly still (the
    /// slower of the two, under 0.5 m/s, within 6 cm of the lowest it gets); through each stretch the
    /// body's slid so that ankle stays put, and between stretches the shift goes smoothly from one to the
    /// next. Worked out once for the clip's movement (`plantCache`).
    func plantOffset(at t: Double) -> Vec3 {
        guard animate.plant, let motion else { return .zero }
        let key = "\(trimStart)|\(end)|\(motion.motion?.poses.count ?? 0)"
        if plantCache.key != key { plantCache = (key, plantShifts(motion)) }
        let shifts = plantCache.shifts
        guard let first = shifts.first, let last = shifts.last else { return .zero }
        if t <= first.time { return first.by }
        if t >= last.time { return last.by }
        let i = shifts.firstIndex { $0.time >= t } ?? shifts.count - 1
        let a = shifts[max(0, i - 1)], b = shifts[i], s = (t - a.time) / max(1e-9, b.time - a.time)
        return a.by * (1 - s) + b.by * s
    }

    private func plantShifts(_ motion: MotionTrack) -> [(time: Double, by: Vec3)] {
        let facing = -(motion.motion?.poses.compactMap { $0 }.first?.facing ?? 0)
        let step = frameLength
        var frames: [(t: Double, l: Vec3, r: Vec3)] = []
        var t = trimStart
        while t <= end {
            if let p = motion.pose(at: t)?.turned(by: facing), let l = p.joints[.leftAnkle], let r = p.joints[.rightAnkle] {
                let v = motion.travel(at: t).turned(by: facing)
                frames.append((t, l + v, r + v))
            }
            t += step
        }
        guard frames.count >= 3 else { return [] }
        let low = frames.map { min($0.l.y, $0.r.y) }.min() ?? 0
        func flat(_ a: Vec3, _ b: Vec3) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)).squareRoot() }
        // Which foot's planted at each frame (0 none, 1 left, 2 right).
        var planted = [Int](repeating: 0, count: frames.count)
        for k in frames.indices {
            let a = frames[max(0, k - 1)], b = frames[min(frames.count - 1, k + 1)], dt = max(1e-6, b.t - a.t)
            let vl = flat(b.l, a.l) / dt, vr = flat(b.r, a.r) / dt
            let lOK = vl < 0.5 && frames[k].l.y < low + 0.06, rOK = vr < 0.5 && frames[k].r.y < low + 0.06
            if lOK && (!rOK || vl <= vr) { planted[k] = 1 } else if rOK { planted[k] = 2 }
        }
        // Each stretch of 3 frames or more: the ankle held where it was at the stretch's start.
        var by = [Vec3?](repeating: nil, count: frames.count)
        var k = 0, carried = Vec3.zero
        while k < frames.count {
            let foot = planted[k]
            var j = k
            while j + 1 < frames.count, planted[j + 1] == foot { j += 1 }
            if foot != 0, j - k >= 2 {
                func at(_ i: Int) -> Vec3 { foot == 1 ? frames[i].l : frames[i].r }
                let anchor = at(k)
                for i in k...j {
                    let d = anchor - at(i)
                    by[i] = carried + Vec3(d.x, 0, d.z)
                }
                carried = by[j]!
            }
            k = j + 1
        }
        // Between stretches: from one stretch's shift to the next's.
        let known = by.indices.filter { by[$0] != nil }
        guard !known.isEmpty else { return [] }
        return frames.indices.map { i in
            if let v = by[i] { return (frames[i].t, v) }
            let before = known.last { $0 < i }, after = known.first { $0 > i }
            switch (before, after) {
            case let (a?, b?):
                let s = Double(i - a) / Double(b - a)
                return (frames[i].t, by[a]! * (1 - s) + by[b]! * s)
            case let (a?, nil): return (frames[i].t, by[a]!)
            case let (nil, b?): return (frames[i].t, by[b]!)
            default: return (frames[i].t, .zero)
            }
        }
    }
}

enum AnimateEase: String, Codable, CaseIterable, Identifiable {
    case smooth = "Smooth", sharp = "Sharp", hold = "Hold"
    var id: Self { self }
}

/// The swing's phases, in order.
enum AnimatePhase: String, CaseIterable, Identifiable, Codable {
    case ready = "Ready", takeBack = "Take-back", drop = "Drop", contact = "Contact", finish = "Finish"
    var id: Self { self }
}
