import AVFoundation
import Foundation
import Testing
import simd
@testable import MimesisKit

/// Your own project's racket, fitted as Finish 3D does, and measured: how close it lands on your 2D
/// keys, how smooth it is, how fast the head goes, whether its depth or its lean jumps. Runs only with
/// `MIMESIS_PROJECT=<a .mimesis folder>` (and `MIMESIS_VIDEO=<its video's name>`, else the first with a
/// racket file); writes the frames to `MIMESIS_OUT` (a CSV) if given.
@MainActor
struct ProjectTrajectoryTests {
    struct Report: CustomStringConvertible {
        var frames = 0, keys = 0
        var meanMiss = 0.0, worstMiss = 0.0, p95Miss = 0.0
        var jolt = 0.0, worstJolt = 0.0, worstJoltAt = 0.0
        var peakSpeed = 0.0, peakAt = 0.0
        var worstAccel = 0.0, worstAccelAt = 0.0
        var depthJump = 0.0, depthJumpAt = 0.0
        var flips = 0
        var turnRate = 0.0, turnAt = 0.0
        var description: String {
            String(format: "%d frames, %d keys | keys off by %.1f px mean, %.1f p95, %.1f worst | jolt %.1f cm mean, %.1f worst @%.3f | peak head %.1f m/s @%.3f | worst accel %.0f m/s² @%.3f | depth jump %.1f cm @%.3f | lean flips %d | fastest turn %.0f°/s @%.3f",
                   frames, keys, meanMiss, p95Miss, worstMiss, jolt * 100, worstJolt * 100, worstJoltAt, peakSpeed, peakAt, worstAccel, worstAccelAt, depthJump * 100, depthJumpAt, flips, turnRate, turnAt)
        }
    }

    static func measure(_ path: RacketPath3D, keys: [Double: RacketRig2D]) -> Report {
        var r = Report()
        let p = path.poses
        r.frames = p.count
        var misses: [Double] = []
        for pose in p {
            guard let rig = keys.first(where: { abs($0.key - pose.time) < 1e-6 })?.value,
                  let q = RacketPath3D.shown(pose.grip, pose.along, pose.across, path.camera) else { continue }
            misses.append(zip(q, RacketPath3D.drawn(rig)).map { simd_distance($0, $1) }.reduce(0, +) / 5)
        }
        r.keys = misses.count
        if !misses.isEmpty {
            r.meanMiss = misses.reduce(0, +) / Double(misses.count)
            r.worstMiss = misses.max()!
            r.p95Miss = misses.sorted()[Int(Double(misses.count - 1) * 0.95)]
        }
        guard p.count >= 3 else { return r }
        var turnRateMax = 0.0, turnAtMax = 0.0
        var jolts: [Double] = []
        for k in 1..<(p.count - 1) {
            let j = simd_length(p[k - 1].head - 2 * p[k].head + p[k + 1].head)
            jolts.append(j)
            if j > r.worstJolt { r.worstJolt = j; r.worstJoltAt = p[k].time }
        }
        r.jolt = jolts.reduce(0, +) / Double(jolts.count)
        let speeds = (1..<p.count).map { k in (time: (p[k].time + p[k - 1].time) / 2, v: simd_distance(p[k].head, p[k - 1].head) / max(1e-6, p[k].time - p[k - 1].time)) }
        if let top = speeds.max(by: { $0.v < $1.v }) { r.peakSpeed = top.v; r.peakAt = top.time }
        for k in 1..<speeds.count {
            let a = abs(speeds[k].v - speeds[k - 1].v) / max(1e-6, speeds[k].time - speeds[k - 1].time)
            if a > r.worstAccel { r.worstAccel = a; r.worstAccelAt = speeds[k].time }
        }
        for k in 1..<p.count {
            let d = abs(p[k].grip.z - p[k - 1].grip.z)
            if d > r.depthJump { r.depthJump = d; r.depthJumpAt = p[k].time }
        }
        for k in 1..<p.count {
            let r = acos(max(-1, min(1, simd_dot(p[k].along, p[k - 1].along)))) * 180 / .pi / max(1e-6, p[k].time - p[k - 1].time)
            if r > (turnRateMax) { turnRateMax = r; turnAtMax = p[k].time }
        }
        r.turnRate = turnRateMax; r.turnAt = turnAtMax
        // A flip: the head swapping from pointing at the camera to away (or back) and back again within
        // three frames: a lean read the wrong way, not a real turn.
        let signs = p.map { $0.along.z > 0.25 ? 1 : $0.along.z < -0.25 ? -1 : 0 }
        for k in 1..<(signs.count - 1) where signs[k] != 0 && signs[k - 1] == -signs[k] && signs[k + 1] == -signs[k] { r.flips += 1 }
        return r
    }

    static func load() async throws -> (keys: [Double: RacketRig2D], seen: [Double], size: CGSize, mm: Double)? {
        guard let folder = ProcessInfo.processInfo.environment["MIMESIS_PROJECT"] else { return nil }
        let dir = URL(fileURLWithPath: folder)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0.hasSuffix(".racket.json") }
        let name = ProcessInfo.processInfo.environment["MIMESIS_VIDEO"].map { $0 + ".racket.json" } ?? files.sorted().first
        guard let name else { return nil }
        let raw = try Data(contentsOf: dir.appendingPathComponent(name))
        let data = ProjectSeal.open(raw) ?? raw
        let stored = try JSONDecoder().decode(StoredRacket.self, from: data)
        var keys: [Double: RacketRig2D] = [:]
        for d in stored.drafts ?? [] { if case .rig(let r, _) = d.draft { keys[d.time] = r } }
        let video = dir.appendingPathComponent(String(name.dropLast(".racket.json".count)))
        let asset = AVURLAsset(url: video)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let natural = try await track.load(.naturalSize), turn = try await track.load(.preferredTransform)
        let shown = natural.applying(turn)
        let size = CGSize(width: abs(shown.width), height: abs(shown.height))
        await FixLens.load(video)
        let mm = (FixLens.mm35[video] ?? nil) ?? 26
        return (keys, (stored.seen ?? []).filter { !$0.filled }.map(\.time).sorted(), size, mm)
    }

    @Test func yourRacketsTrajectory() async throws {
        guard let (keys, seen, size, mm) = try await Self.load() else { return }
        let times = keys.keys.sorted()
        let first = times.first!, last = times.last!
        // (Every key, and the AI's frames between them: as Finish 3D takes them.)
        var all = times
        for t in seen where t > first && t < last && !times.contains(where: { abs($0 - t) < 0.004 }) { all.append(t) }
        // (Between keys, Finish 2D's in-betweens as light guides, as Finish 3D takes them.)
        let pairs = times.map { (time: $0, rig: keys[$0]!) }
        var frames = all.sorted().map { t in
            keys[t].map { RacketPath3D.Frame(time: t, rig: $0, weight: 1, key: true) }
                ?? RacketPath3D.Frame(time: t, rig: RacketRig2D.between(pairs, at: t), weight: 0.08, key: false)
        }
        // (With Animate's contact set, as you'd set it: smoothing let go round it.)
        if let c = ProcessInfo.processInfo.environment["MIMESIS_CONTACT"].flatMap(Double.init) {
            for k in frames.indices where abs(frames[k].time - c) < 3.0 / 120 { frames[k].jolt = 0.15 }
        }
        print("project: \(keys.count) keys over \(frames.count) frames, video \(Int(size.width))×\(Int(size.height)), \(mm) mm")
        let start = Date()
        let alone = try #require(RacketPath3D.make(times.map { ($0, keys[$0]!, true) }, size: size, mm35: mm, lensFrom: "test"))
        let fitted = try #require(RacketPath3D.fit(frames, size: size, mm35: mm, lensFrom: "test"))
        print(String(format: "fit took %.2f s", Date().timeIntervalSince(start)))
        print("each frame alone: \(Self.measure(alone, keys: keys))")
        print("whole swing:      \(Self.measure(fitted, keys: keys))")
        // Which lens fits your keys best (the video doesn't say): each tried, the misses and jolt.
        if ProcessInfo.processInfo.environment["MIMESIS_SMOOTH"] != nil {
            for smooth in [0.5, 1, 2, 4, 8] {
                if let p = RacketPath3D.fit(frames, size: size, mm35: mm, lensFrom: "test", smoothness: smooth) { print(String(format: "smooth %3.1f: ", smooth) + "\(Self.measure(p, keys: keys))") }
            }
        }
        if ProcessInfo.processInfo.environment["MIMESIS_LENS"] != nil {
            for lens in [26.0, 50, 80, 120, 180, 250, 400] {
                if let p = RacketPath3D.fit(frames, size: size, mm35: lens, lensFrom: "test") { print(String(format: "%4.0f mm: ", lens) + "\(Self.measure(p, keys: keys))") }
            }
        }
        if let out = ProcessInfo.processInfo.environment["MIMESIS_OUT"] {
            var csv = "time,key,gx,gy,gz,hx,hy,hz,ax,ay,az,blur,miss\n"
            for p in fitted.poses {
                csv += String(format: "%.4f,%d,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.3f,%.2f\n", p.time, keys[p.time] == nil ? 0 : 1,
                              p.grip.x, p.grip.y, p.grip.z, p.head.x, p.head.y, p.head.z, p.along.x, p.along.y, p.along.z, p.blur ?? 0, p.miss)
            }
            try csv.write(toFile: out, atomically: true, encoding: .utf8)
        }
    }
}
