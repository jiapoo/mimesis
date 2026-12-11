import AVFoundation
import Foundation
import MotionCore
import MotionKit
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

    /// The racket worked out as Finish 3D does, saved into a copy of your project to look at in the app:
    /// `MIMESIS_PROJECT` copied to `MIMESIS_SAVE_AS` (a new .mimesis folder; never over one that's there),
    /// the camera fitted to the AI's body as the app does, so the racket stands where it was beside the
    /// body; `MIMESIS_CONTACT` saved as Animate's contact too. Your 2D keys are left as they are.
    @Test func saveTheRacketIntoACopy() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let from = env["MIMESIS_PROJECT"], let to = env["MIMESIS_SAVE_AS"] else { return }
        let source = URL(fileURLWithPath: from), target = URL(fileURLWithPath: to)
        // (Into a copy made now; or, with MIMESIS_REPLACE, over the racket of one made before.)
        let replace = env["MIMESIS_REPLACE"] != nil
        #expect(replace || !FileManager.default.fileExists(atPath: target.path), "\(to) is there already")
        guard replace || !FileManager.default.fileExists(atPath: target.path) else { return }
        if !FileManager.default.fileExists(atPath: target.path) { try FileManager.default.copyItem(at: source, to: target) }
        // (A list of recent projects of its own, so the app's isn't touched.)
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("mimesis-test-\(UUID().uuidString)")
        let store = ComparisonStore(folder: scratch), comparison = Comparison()
        #expect(await store.open(target, into: comparison))
        let video = env["MIMESIS_VIDEO"]
        let clip = try #require(comparison.clips.first { c in
            !c.racketDrafts.isEmpty && (video == nil || c.url?.lastPathComponent == video) })
        let url = try #require(clip.url)
        let asset = AVURLAsset(url: url)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let natural = try await track.load(.naturalSize), turn = try await track.load(.preferredTransform)
        let shown = natural.applying(turn), size = CGSize(width: abs(shown.width), height: abs(shown.height))
        await FixLens.load(url)

        // The body as the stage shows it (turned to face the front), and where it's moved to.
        let facing = clip.motion?.motion?.poses.compactMap { $0 }.first?.facing ?? 0
        func pose(_ t: Double) -> Pose3D? { clip.motion?.pose(at: t)?.turned(by: -facing) }
        func travel(_ t: Double) -> Vec3 { (clip.motion?.travel(at: t) ?? .zero).turned(by: -facing) }
        // The camera fitted to where the AI saw the body (as the app's fixCamera).
        let seenBody = clip.racketSeen.filter { $0.body != nil }
        let step = max(1, seenBody.count / 80)
        var points: [(p: SIMD3<Double>, q: SIMD2<Double>, w: Double)] = []
        for m in stride(from: 0, to: seenBody.count, by: step).map({ seenBody[$0] }) {
            guard let p = pose(m.time), let body = m.body else { continue }
            let v = travel(m.time)
            for (name, q) in body {
                guard let joint = BodyJoint(rawValue: name), let j = p.joints[joint] else { continue }
                points.append((SIMD3(j.x + v.x, j.y + v.y, j.z + v.z), SIMD2(Double(q.x), Double(q.y)), 1))
            }
        }
        let said = FixLens.mm35[url] ?? nil
        let (camera, how) = points.count >= 12 ? await StagePane.fitCamera(points, size: size, lens: said) : (nil, "too few body points")
        var mm = said ?? 26, lensFrom = said == nil ? "the usual phone lens (the video doesn't say)" : "the video's own lens"
        if said == nil, let camera {
            mm = camera.focal / Double(size.width * size.width + size.height * size.height).squareRoot() * 43.27
            lensFrom = "the lens that best fits the body"
        }
        print("camera: \(camera == nil ? "none" : "fitted to the body") — \(how); \(String(format: "%.0f", mm)) mm")

        // Your keys, Finish 2D's in-betweens as light guides, contact let go round.
        let half = clip.frameLength / 2
        let pairs: [(time: Double, rig: RacketRig2D)] = clip.racketDrafts.compactMap { if case let .rig(r, _) = $0.value { return ($0.key, r) } else { return nil } }.sorted { $0.time < $1.time }
        let first = try #require(pairs.first?.time), last = try #require(pairs.last?.time)
        var times = pairs.map(\.time)
        for m in clip.racketSeen where m.time > first && m.time < last && !times.contains(where: { abs($0 - m.time) < half }) { times.append(m.time) }
        let contact = env["MIMESIS_CONTACT"].flatMap(Double.init)
        var frames = times.sorted().map { t in
            pairs.first { abs($0.time - t) < 1e-6 }.map { RacketPath3D.Frame(time: t, rig: $0.rig, weight: 1, key: true) }
                ?? RacketPath3D.Frame(time: t, rig: RacketRig2D.between(pairs, at: t), weight: 0.08, key: false)
        }
        if let contact { for k in frames.indices where abs(frames[k].time - contact) < 3 * half { frames[k].jolt = 0.15 } }
        // (No camera fitted to the body: one made from how the body shows in the picture mid-swing, as
        // the app's Finish 3D does: its ways across and up the picture, the body as far off as its size says.)
        let hand: BodyJoint = clip.racketHand == .left ? .leftWrist : .rightWrist
        var stage = camera
        if stage == nil, let mid = pairs.map(\.time).dropFirst(pairs.count / 2).first, let w = pose(mid)?.joints[hand] {
            let near = clip.racketSeen.filter { $0.body != nil && abs($0.time - mid) <= 0.75 }
            let samples: [(pose: Pose3D, shift: SIMD3<Double>, body: [String: SIMD2<Float>], weight: Double)] = near.compactMap { m in
                guard let p = pose(m.time), let body = m.body else { return nil }
                let d = (m.time - mid) / 0.3, v = travel(m.time)
                return (p, SIMD3(v.x, v.y, v.z), body, exp(-d * d / 2))
            }
            if let raw = StagePane.fitPicture(samples, size: size, url: url) {
                let fit = PictureFit(raw)
                let focal = PictureCamera.focal(mm35: mm, size: size), centre = SIMD2(Double(size.width) / 2, -Double(size.height) / 2)
                let x = simd_normalize(fit.rx), y0 = fit.ry - x * simd_dot(fit.ry, x)
                if fit.usable, simd_length(y0) > 1e-9 {
                    let y = simd_normalize(y0), z = simd_cross(x, y)
                    let turn = simd_double3x3(rows: [x, y, z])
                    let v = travel(mid)
                    let at = SIMD3(Double(w.x) + v.x, Double(w.y) + v.y, Double(w.z) + v.z)
                    let q = fit(at), depth = focal / fit.perMetre
                    let c = SIMD3((q.x - centre.x) / focal, (q.y - centre.y) / focal, -1) * depth
                    stage = PictureCamera(focal: focal, centre: centre, turn: turn, place: c - turn * at)
                    print("camera: made from the body mid-swing")
                }
            }
        }
        // (Still none: held round where the racket hand is, on average.)
        var anchor: SIMD3<Double>?
        if stage == nil {
            let hand: BodyJoint = clip.racketHand == .left ? .leftWrist : .rightWrist
            let hands = pairs.compactMap { k -> SIMD3<Double>? in
                guard let w = pose(k.time)?.joints[hand] else { return nil }
                let v = travel(k.time)
                return SIMD3(w.x + v.x, w.y + v.y, w.z + v.z)
            }
            if !hands.isEmpty { anchor = hands.reduce(.zero, +) / Double(hands.count) }
        }
        let path = try #require(RacketPath3D.fit(frames, size: size, mm35: mm, lensFrom: lensFrom, stage: stage, anchor: anchor))
        print("saved path: \(Self.measure(path, keys: Dictionary(uniqueKeysWithValues: pairs.map { ($0.time, $0.rig) })))")
        clip.racket3D = path
        if let contact { clip.animate.contact = contact }
        #expect(store.save(comparison, to: target))
        print("saved to \(target.path)")
    }

    /// Match the hand, as the app's button does, on the racket already saved in a project
    /// (`MIMESIS_SAVE_INTO`): the handle brought near the mannequin's racket hand in every frame (within
    /// 10 cm, not held), each frame's posture kept; saved back into it (its racket file
    /// copied to the temporary folder first). The mannequin isn't changed.
    @Test func matchTheHandInto() async throws {
        guard let to = ProcessInfo.processInfo.environment["MIMESIS_SAVE_INTO"] else { return }
        let target = URL(fileURLWithPath: to)
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("mimesis-test-\(UUID().uuidString)")
        let store = ComparisonStore(folder: scratch), comparison = Comparison()
        #expect(await store.open(target, into: comparison))
        let clip = try #require(comparison.clips.first { $0.racket3D != nil })
        let path = try #require(clip.racket3D)
        let character = try #require(BodyCharacter.mannequin)
        let name = try #require(clip.url?.lastPathComponent) + ".racket.json"
        // (Kept outside the project: saving it clears files it doesn't know.)
        let file = target.appendingPathComponent(name)
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent("\(target.deletingPathExtension().lastPathComponent) \(name) before match \(Int(Date().timeIntervalSince1970))")
        try FileManager.default.copyItem(at: file, to: kept)

        let facing = clip.motion?.motion?.poses.compactMap { $0 }.first?.facing ?? 0
        let side = clip.racketHand ?? .right, p = side == .left ? "Left" : "Right"
        var hands: [Double: SIMD3<Double>] = [:]
        for pose in path.poses {
            guard let body = clip.motion?.pose(at: pose.time)?.turned(by: -facing) else { continue }
            let edits = clip.edits(at: pose.time)
            guard let wrist = character.place(of: p + "Hand", body, grip: nil, hold: nil, edits: edits),
                  let elbow = character.place(of: p + "ForeArm", body, grip: nil, hold: nil, edits: edits) else { continue }
            let w = SIMD3<Double>(Double(wrist.x), Double(wrist.y), Double(wrist.z)), e = SIMD3<Double>(Double(elbow.x), Double(elbow.y), Double(elbow.z))
            let v = (clip.motion?.travel(at: pose.time) ?? .zero).turned(by: -facing) + clip.plantOffset(at: pose.time)
            hands[pose.time] = w + simd_normalize(w - e) * 0.07 + SIMD3(v.x, v.y, v.z)
        }
        let held = try #require(path.held(by: hands))
        var out = held.path
        let keys: [Double: RacketRig2D] = Dictionary(uniqueKeysWithValues: clip.racketDrafts.compactMap { if case let .rig(r, _) = $0.value { return ($0.key, r) } else { return nil } })
        for k in out.poses.indices {
            guard let rig = keys.first(where: { abs($0.key - out.poses[k].time) < 1e-6 })?.value,
                  let q = RacketPath3D.shown(out.poses[k].grip, out.poses[k].along, out.poses[k].across, out.camera) else { continue }
            out.poses[k].miss = zip(q, RacketPath3D.drawn(rig)).reduce(0) { $0 + simd_distance($1.0, $1.1) } / 5
        }
        print(String(format: "near the hand: %d of %d frames, handle to hand %.0f cm on average before, %.1f after, %.1f at most", held.frames, path.poses.count, held.before * 100, held.after * 100, held.worst * 100))
        #expect(held.frames == path.poses.count)
        #expect(held.worst <= RacketPath3D.nearHand + 1e-9)
        print("before: \(Self.measure(path, keys: keys))")
        print("after:  \(Self.measure(out, keys: keys))")
        clip.racket3D = out
        #expect(store.save(comparison, to: target))
        print("saved to \(target.path) (the racket before: \(kept.path))")
    }
}
