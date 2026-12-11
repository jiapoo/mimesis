#if os(macOS)
import AppKit
import AreteMedia
import AVFoundation
import Charts
import MotionCore
import MotionKit
import SwiftUI
import simd

// MARK: - Animate (inside the main window, over the 3D)
//
// Laid out as 3D tools are (Blender, Cascadeur): the outliner down the left, the viewport in the middle
// (the Fix stage itself, from the front, side, top or freely, with its handle on the racket; or through
// the video's own lens with the video behind), the inspector down the right, and under them the dope
// sheet (every key, by where it came from) and the graph. Shown by the stage pane in place of its
// stages (`AnimateHost` carries what it lends: its stage, camera, handle and Finish 3D). Phase 2: keys
// chosen, moved, deleted and added; phases 3–6: graph editing, eases and contact, posing, layer mix,
// checks, the phase ruler, onion skins, keying, zoom. How to use it, and the plan: docs/animate-plan.md.

/// What the Animate window shows: the clip, what's chosen, how it's looked at.
@MainActor @Observable
public final class AnimateDesk {
    public static let shared = AnimateDesk()

    /// The clip looked at (the one being fixed when the window was opened).
    weak var clip: Clip?
    /// The row chosen in the outliner (and so in the dope sheet); nil, none.
    var chosen: AnimateChannel?
    /// The key chosen in the dope sheet (the last clicked), and all the keys chosen.
    var chosenKey: AnimateKey?
    var selected: Set<AnimateKey> = []
    var view: AnimateView = .free
    /// What was last done, said in the toolbar.
    var status = ""
    /// The racket worked out again (Finish 3D) after its keys change.
    var autoRefit = true
    /// The AI's body alone beside yours; onion skins (how many either side, how many frames apart).
    var showsGhost = false
    var onion = 0
    var onionStep = 2
    /// How far the dope sheet and graph are zoomed in (round the frame shown).
    var zoom = 1.0
    /// What I keys with no row chosen (the keying set): the racket's 3D, and these body groups.
    var keyRacket = true
    var keyGroups: Set<AnimateBodyGroup> = [.rightArm]
    /// The graph's curve, and a point on it being dragged.
    var curve: AnimateCurve = .height
    var graphDrag: AnimateGraphDrag?
    /// Posing: the joint turned, how far (degrees about its own x, y, z), and its turn as the drag began.
    var poseJoint = "RightArm"
    var poseDelta = SIMD3<Double>.zero
    var poseBase: simd_quatf?
    /// A pose copied (⌥⌘C), to paste at another frame (⌥⌘V).
    var copied: AnimateCopy?
    /// Posing keys as you drag (on), or only shows the turn till I keys it (off: Blender's auto key).
    var autoKey = true
    /// A joint's turn shown but not keyed yet (Auto key off).
    var preview: AnimatePreview?
    /// The racket's own trail on the stage, coloured by speed.
    var speedTrail = true
    var tab: AnimateTab = .dope
    var range: AnimateRange = .swing
    /// What the viewport shows.
    var showsBody = true
    var showsRacket = true
    var showsBlur = true
    var showsDrawn = true
    var showsMisses = true

    func open(_ clip: Clip) {
        self.clip = clip
        chosenKey = nil
        selected = []
        status = ""
    }
}

/// What the stage pane lends Animate: its own stage (with Fix mode's figures, handle and trail), its
/// camera, the racket's 3D handle switch, Finish 3D, and closing.
struct AnimateHost {
    var viewport: AnyView
    var camera: Binding<StageCamera>
    var handle: Binding<Bool>
    var working: Bool
    var refit: () -> Void
    var close: () -> Void
    /// Make 3D + racket (the racket put in the hand, the arm turned to hold it), and undoing it.
    var join: () -> Void
    var unjoin: () -> Void
    /// The racket's trail on the stage.
    var trail: Binding<Bool>
}

struct AnimatePreview: Equatable {
    var joint: String
    var time: Double
    var turn: simd_quatf
}

struct AnimateGraphDrag: Equatable {
    var time: Double
    var value: Double
}

/// A pose copied: the body's turns by hand (by joint), and the racket's 3D, at a frame.
struct AnimateCopy {
    var edits: JointEdits
    var racket: RacketPath3D.Pose?
    var from: Double
}

/// The joints that can be turned by hand, by group (the character's names).
enum AnimateJoints {
    static let all = ["Hips", "Spine", "Spine1", "Spine2", "Neck", "Head",
                      "RightShoulder", "RightArm", "RightForeArm", "RightHand", "LeftShoulder", "LeftArm", "LeftForeArm", "LeftHand",
                      "RightUpLeg", "RightLeg", "RightFoot", "LeftUpLeg", "LeftLeg", "LeftFoot"]
}

/// A curve of the racket's 3D on the graph: read from a pose, and set on one.
enum AnimateCurve: String, CaseIterable, Identifiable {
    case speed = "Head speed (m/s)", height = "Grip height (cm)", across = "Grip across (cm)", depth = "Grip depth (cm)"
    case pitch = "Shaft pitch (°)", yaw = "Shaft yaw (°)", roll = "Face roll (°)"
    var id: Self { self }
    var editable: Bool { self != .speed }

    func value(_ p: RacketPath3D.Pose) -> Double {
        let deg = 180 / Double.pi
        switch self {
        case .speed: return 0
        case .height: return p.grip.y * 100
        case .across: return p.grip.x * 100
        case .depth: return p.grip.z * 100
        case .pitch: return asin(max(-1, min(1, p.along.y))) * deg
        case .yaw: return atan2(p.along.x, p.along.z) * deg
        case .roll:
            let h = Self.level(p.along)
            return atan2(simd_dot(simd_cross(h, p.across), p.along), simd_dot(h, p.across)) * deg
        }
    }

    /// Level and square to the shaft: where the face's roll is measured from.
    static func level(_ along: SIMD3<Double>) -> SIMD3<Double> {
        let h = simd_cross(SIMD3(0, 1, 0), along)
        return simd_length(h) > 1e-6 ? simd_normalize(h) : SIMD3(1, 0, 0)
    }

    /// The pose with this curve at `v`, the rest as it was.
    func applying(_ v: Double, to p: RacketPath3D.Pose) -> RacketPath3D.Pose {
        var out = p
        let rad = Double.pi / 180
        switch self {
        case .speed: break
        case .height: out.grip.y = v / 100
        case .across: out.grip.x = v / 100
        case .depth: out.grip.z = v / 100
        case .pitch, .yaw:
            let pitch = (self == .pitch ? v : Self.pitch.value(p)) * rad, yaw = (self == .yaw ? v : Self.yaw.value(p)) * rad
            let along = SIMD3(cos(pitch) * sin(yaw), sin(pitch), cos(pitch) * cos(yaw))
            let turn = simd_quatd(from: simd_normalize(p.along), to: along)
            let across = turn.act(p.across)
            out.along = along
            out.across = simd_normalize(across - along * simd_dot(across, along))
        case .roll:
            let by = (v - value(p)) * rad
            out.across = simd_normalize(simd_quatd(angle: by, axis: p.along).act(p.across))
        }
        return out
    }
}

enum AnimateView: String, CaseIterable, Identifiable {
    case camera = "Camera", front = "Front", side = "Side", top = "Top", free = "Free"
    var id: Self { self }
    /// Blender's numpad keys: 0 camera, 1 front, 3 side, 7 top; 5 free.
    var key: KeyEquivalent {
        switch self {
        case .camera: "0"
        case .front: "1"
        case .side: "3"
        case .top: "7"
        case .free: "5"
        }
    }
    var stage: StageCamera? {
        switch self {
        case .front: .front
        case .side: .side
        case .top: .top
        case .free, .camera: nil
        }
    }
}

enum AnimateTab: String, CaseIterable, Identifiable {
    case dope = "Dope sheet", graph = "Graph"
    var id: Self { self }
}

enum AnimateRange: String, CaseIterable, Identifiable {
    case swing = "Swing", clip = "Whole clip"
    var id: Self { self }
}

/// A row of the outliner and the dope sheet.
enum AnimateChannel: Hashable {
    case racket2D, racket3D, fitted, seen, checks
    case body(AnimateBodyGroup)
    case layer(UUID)
}

enum AnimateBodyGroup: String, CaseIterable, Identifiable {
    case spine = "Spine & hips", head = "Head", rightArm = "Right arm", leftArm = "Left arm", legs = "Legs", fingers = "Fingers"
    var id: Self { self }

    /// The group a joint of the character is in (by its whole name: `RightForeArm`, `LeftUpLeg`).
    static func of(_ name: String) -> AnimateBodyGroup {
        if name.contains("Leg") || name.contains("Foot") || name.contains("Toe") { return .legs }
        if name.contains("Head") || name.contains("Neck") { return .head }
        if ["Thumb", "Index", "Middle", "Ring", "Pinky"].contains(where: name.contains) { return .fingers }
        if name.hasPrefix("Right") { return .rightArm }
        if name.hasPrefix("Left") { return .leftArm }
        return .spine
    }
}

/// A key in the dope sheet: where it came from, and when.
struct AnimateKey: Hashable {
    enum Kind: String {
        case drawn = "Drawn on the video (2D key)"
        case drawnHidden = "2D key, hidden"
        case drawnOff = "No racket here (2D)"
        case set3D = "Set in 3D"
        case body = "Body turned by hand"
        case made = "Body made from 2D"
        case seen = "Seen by the AI"
        case check = "Check"
        /// The AI's and the checks: shown, never chosen, moved or deleted.
        var fixed: Bool { self == .seen || self == .check }
    }
    var kind: Kind
    var time: Double
    var channel: AnimateChannel
}

// MARK: - The workspace

/// Animate: outliner | viewport | inspector over the dope sheet and graph.
struct AnimateWorkspace: View {
    @Bindable var desk: AnimateDesk
    let clip: Clip
    let host: AnimateHost

    var body: some View {
        VStack(spacing: 0) {
            AnimateToolbar(desk: desk, clip: clip, host: host)
            Divider()
            VSplitView {
                HSplitView {
                    AnimateOutliner(desk: desk, clip: clip)
                        .frame(minWidth: 190, idealWidth: 220, maxWidth: 320)
                    AnimateViewport(desk: desk, clip: clip, host: host)
                        .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                    AnimateInspector(desk: desk, clip: clip, host: host)
                        .frame(minWidth: 230, idealWidth: 260, maxWidth: 360)
                }
                .frame(minHeight: 360, maxHeight: .infinity)
                AnimateTimeline(desk: desk, clip: clip, host: host)
                    .frame(minHeight: 170, idealHeight: 230, maxHeight: 420)
            }
        }
        .background(Color(white: 0.11))
        .environment(\.colorScheme, .dark)
        // (A loop set here ends with Animate: back to the clip's own stretch.)
        .onDisappear { clip.engine.setPlaybackBounds(clip.trimStart...max(clip.trimStart, clip.end)) }
    }
}

// MARK: - What's where, at a time (as the stage shows it)

@MainActor
enum AnimateLook {
    /// The time shown (the player's own, smooth while it plays).
    static func now(_ clip: Clip) -> Double {
        let asked = clip.engine.currentTime
        let shown = clip.engine.player?.currentTime().seconds ?? asked
        return shown.isFinite ? shown : asked
    }

    /// The way the body faces as its stretch starts, turned to the front (as the stage does).
    static func facing(_ clip: Clip) -> Double { -(clip.motion?.motion?.poses.compactMap { $0 }.first?.facing ?? 0) }

    static func pose(_ clip: Clip, at t: Double) -> Pose3D? { clip.motion?.pose(at: t)?.turned(by: facing(clip)) }

    static func travel(_ clip: Clip, at t: Double) -> Vec3 { (clip.motion?.travel(at: t) ?? .zero).turned(by: facing(clip)) }

    /// Half a frame (from the AI's racket frames, else the video's).
    static func half(_ clip: Clip) -> Double {
        let times = clip.racketSeen.map(\.time).sorted()
        let gaps = zip(times.dropFirst(), times).map { $0 - $1 }.filter { $0 > 0 }.sorted()
        return (gaps.isEmpty ? clip.frameLength : gaps[gaps.count / 2]) / 2
    }

    /// Every key of the clip, by row.
    static func keys(_ clip: Clip) -> [AnimateChannel: [AnimateKey]] {
        var rows: [AnimateChannel: [AnimateKey]] = [:]
        for (t, d) in clip.racketDrafts {
            let kind: AnimateKey.Kind = switch d { case .rig: .drawn; case .hidden: .drawnOff; case .detected: .drawn }
            rows[.racket2D, default: []].append(AnimateKey(kind: kind, time: t, channel: .racket2D))
        }
        for t in clip.racketDraftsHidden.keys { rows[.racket2D, default: []].append(AnimateKey(kind: .drawnHidden, time: t, channel: .racket2D)) }
        for t in clip.racket3DSet.keys { rows[.racket3D, default: []].append(AnimateKey(kind: .set3D, time: t, channel: .racket3D)) }
        for s in clip.racketSeen where !s.filled { rows[.seen, default: []].append(AnimateKey(kind: .seen, time: s.time, channel: .seen)) }
        rows[.checks] = Array(checks(clip).keys)
        for layer in clip.layers where layer.on {
            let made = layer.name == Clip.madeLayer
            var times: [AnimateBodyGroup: Set<Double>] = [:]
            for (name, keys) in layer.joints { for k in keys { times[AnimateBodyGroup.of(name), default: []].insert(k.time) } }
            for (_, keys) in layer.fingers { for k in keys { times[.fingers, default: []].insert(k.time) } }
            for span in layer.spans {
                for (name, keys) in span.joints { for k in keys { times[AnimateBodyGroup.of(name), default: []].insert(k.time) } }
            }
            for (group, set) in times {
                for t in set { rows[.body(group), default: []].append(AnimateKey(kind: made ? .made : .body, time: t, channel: .body(group))) }
                for t in set { rows[.layer(layer.id), default: []].append(AnimateKey(kind: made ? .made : .body, time: t, channel: .layer(layer.id))) }
            }
        }
        return rows.mapValues { $0.sorted { $0.time < $1.time } }
    }

    /// The span looked at: the swing (your first 2D key to your last, a little either side), else the clip.
    static func span(_ clip: Clip, _ range: AnimateRange) -> ClosedRange<Double> {
        let whole = clip.trimStart...max(clip.trimStart + 0.1, clip.end)
        guard range == .swing else { return whole }
        let times = clip.racketDrafts.keys.sorted() + (clip.racket3D?.poses.map(\.time) ?? [])
        guard let first = times.min(), let last = times.max(), last > first else { return whole }
        return max(whole.lowerBound, first - 0.25)...min(whole.upperBound, last + 0.25)
    }

    /// The racket head's speed at each fitted frame (m/s).
    static func speeds(_ path: RacketPath3D) -> [(time: Double, speed: Double)] {
        let p = path.poses
        guard p.count >= 3 else { return [] }
        return p.indices.map { k in
            let a = p[max(0, k - 1)], b = p[min(p.count - 1, k + 1)]
            return (p[k].time, simd_distance(a.head, b.head) / max(1e-6, b.time - a.time))
        }
    }

    /// The swing's phases: contact where set (else the head's fastest frame), the drop the head's lowest
    /// before it, the take-back the head furthest from contact before the drop, ready and finish the 3D's
    /// ends; any set by hand as set.
    static func phases(_ clip: Clip) -> [AnimatePhase: Double] {
        var out: [AnimatePhase: Double] = [:]
        if let path = clip.racket3D, path.poses.count >= 3 {
            let p = path.poses
            let contact = clip.animate.contact ?? speeds(path).max { $0.speed < $1.speed }?.time ?? p[p.count / 2].time
            out[.ready] = p.first!.time
            out[.finish] = p.last!.time
            out[.contact] = contact
            let before = p.filter { $0.time < contact }
            let drop = before.min { $0.head.y < $1.head.y }?.time ?? p.first!.time
            out[.drop] = drop
            if let at = p.first(where: { abs($0.time - contact) < 1e-6 }) ?? p.min(by: { abs($0.time - contact) < abs($1.time - contact) }) {
                out[.takeBack] = before.filter { $0.time < drop }.max { simd_distance($0.head, at.head) < simd_distance($1.head, at.head) }?.time ?? p.first!.time
            }
        }
        for phase in AnimatePhase.allCases { if let t = clip.animate.phases[phase.rawValue] { out[phase] = t } }
        if let c = clip.animate.contact { out[.contact] = c }
        return out
    }

    /// Frames that look wrong: the racket's head through the court or the body, a joint bent past what
    /// a body does. The body as shown: the AI's with your turns (and their mix), through the character,
    /// in the same space as the racket's own 3D. Worked out once for each racket, turns and settings.
    static func checks(_ clip: Clip) -> [AnimateKey: String] {
        guard let path = clip.racket3D, let character = BodyCharacter.mannequin else { return [:] }
        let key = "\(ObjectIdentifier(clip))|\(path.poses.count)|\(path.poses.map(\.grip.x).reduce(0, +))|\(clip.layers.hashValue)|\(clip.animate.hashValue)"
        if let kept = checksCache[key] { return kept }
        var out: [AnimateKey: String] = [:]
        let side = clip.racketHand ?? .right, hand = side == .right ? "Right" : "Left"
        for p in path.poses {
            guard let body = pose(clip, at: p.time) else { continue }
            let edits = clip.edits(at: p.time)
            func at(_ name: String) -> SIMD3<Double>? {
                character.place(of: name, body, grip: nil, hold: nil, edits: edits).map { SIMD3(Double($0.x), Double($0.y), Double($0.z)) }
            }
            let v = travel(clip, at: p.time), by = SIMD3<Double>(v.x, v.y, v.z)
            let centre = p.grip + p.along * RacketPath3D.reach - by
            var said: [String] = []
            let toes = ["LeftToeBase", "RightToeBase", "LeftFoot", "RightFoot"].compactMap(at)
            if let floor = toes.map(\.y).min().map({ $0 - 0.03 }) {
                let lowest = (0..<12).map { k -> Double in
                    let u = Double(k) / 12 * 2 * .pi
                    return (centre + p.along * (RacketPath3D.headAlong * cos(u)) + p.across * (RacketPath3D.headAcross * sin(u))).y
                }.min() ?? centre.y
                if lowest < floor - 0.01 { said.append(String(format: "head %.0f cm into the court", (floor - lowest) * 100)) }
            }
            if let a = at("Hips"), let b = at("Neck") {
                let ab = b - a, s = max(0, min(1, simd_dot(centre - a, ab) / max(1e-9, simd_dot(ab, ab))))
                let d = simd_distance(centre, a + ab * s)
                if d < 0.13 { said.append(String(format: "head through the body (%.0f cm from the spine)", d * 100)) }
            }
            if let h = at("Head"), simd_distance(centre, h) < 0.12 { said.append("head through the player's head") }
            func angle(_ a: String, _ b: String, _ c: String) -> Double? {
                guard let pa = at(a), let pb = at(b), let pc = at(c) else { return nil }
                let u = simd_normalize(pa - pb), w = simd_normalize(pc - pb)
                return acos(max(-1, min(1, simd_dot(u, w)))) * 180 / .pi
            }
            if let e = angle(hand + "Arm", hand + "ForeArm", hand + "Hand"), e < 25 { said.append(String(format: "elbow bent to %.0f°", e)) }
            for leg in ["Left", "Right"] { if let k = angle(leg + "UpLeg", leg + "Leg", leg + "Foot"), k < 35 { said.append(String(format: "%@ knee bent to %.0f°", leg.lowercased(), k)) } }
            if !said.isEmpty { out[AnimateKey(kind: .check, time: p.time, channel: .checks)] = said.joined(separator: "; ") }
        }
        if checksCache.count > 20 { checksCache.removeAll() }
        checksCache[key] = out
        return out
    }

    private static var checksCache: [String: [AnimateKey: String]] = [:]

    /// The span shown: the swing or clip, zoomed in round the frame shown.
    static func shown(_ clip: Clip, _ desk: AnimateDesk) -> ClosedRange<Double> {
        let base = span(clip, desk.range)
        guard desk.zoom > 1.01 else { return base }
        let width = (base.upperBound - base.lowerBound) / desk.zoom
        let mid = min(max(now(clip), base.lowerBound + width / 2), base.upperBound - width / 2)
        return (mid - width / 2)...(mid + width / 2)
    }

    static func seek(_ clip: Clip, to t: Double) {
        clip.engine.pause()
        let to = min(max(clip.trimStart, t), max(clip.trimStart, clip.end))
        clip.engine.seekFast(to)
    }

    static func settle(_ clip: Clip, at t: Double) {
        Task { await clip.engine.seekToTime(min(max(clip.trimStart, t), max(clip.trimStart, clip.end))) }
    }
}

// MARK: - Toolbar

private struct AnimateToolbar: View {
    @Bindable var desk: AnimateDesk
    let clip: Clip
    let host: AnimateHost

    var body: some View {
        HStack(spacing: 14) {
            Button { host.close() } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless).help("Close Animate, back to the stage and Fix mode (Esc with no keys chosen).")
            Text("Animate").font(.headline)
            Text(clip.url?.lastPathComponent ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Divider().frame(height: 18)
            Picker("View", selection: $desk.view) {
                ForEach(AnimateView.allCases) { v in Text(v.rawValue).tag(v) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 300)
            .help("How the viewport looks at it: through the video's own lens with the video behind (0), from the front (1), the side (3), above (7), or turned freely (5).")
            // The numpad keys, as in Blender.
            ForEach(AnimateView.allCases) { v in
                Button("") {
                    desk.view = v
                    if let c = v.stage { host.camera.wrappedValue = c }
                }
                .keyboardShortcut(v.key, modifiers: []).frame(width: 0).opacity(0).accessibilityHidden(true)
            }
            Menu {
                let phases = AnimateLook.phases(clip)
                ForEach(AnimatePhase.allCases.filter { phases[$0] != nil }) { phase in
                    Button("Go to \(phase.rawValue)") { AnimateLook.seek(clip, to: phases[phase]!); AnimateLook.settle(clip, at: phases[phase]!) }
                }
                Divider()
                let order = AnimatePhase.allCases.filter { phases[$0] != nil }
                ForEach(Array(zip(order, order.dropFirst())), id: \.0) { a, b in
                    Button("Loop \(a.rawValue) → \(b.rawValue)") { loop(phases[a]!, phases[b]!) }
                }
                Button("Loop the whole clip") { loop(clip.trimStart, clip.end) }
                Divider()
                Button("Phases worked out again (forget those moved)") {
                    clip.animate.phases = [:]
                    AnimateEdit.setContact(desk, clip, nil, host: host)
                }
            } label: { Label("Phases", systemImage: "flag") }
                .menuStyle(.borderlessButton).fixedSize()
                .help("The swing's phases (Ready, Take-back, Drop, Contact, Finish): go to one, or loop the playback between two. Move them by dragging their flags on the dope sheet's ruler.")
            Toggle(isOn: $desk.speedTrail) { Label("Speed", systemImage: "speedometer") }
                .toggleStyle(.button).controlSize(.small)
                .help("The racket head's own path over the swing on the stage, coloured by its speed: blue slow, yellow, red at its fastest. The frame shown is ringed.")
            Toggle(isOn: $desk.autoKey) { Label("Auto key", systemImage: "record.circle") }
                .toggleStyle(.button).controlSize(.small)
                .help("Auto key on: turning a joint keys it as you drag. Off: the turn's only shown, till I keys it (moving to another frame lets it go).")
            Toggle(isOn: host.trail) { Label("Trail", systemImage: "scribble") }
                .toggleStyle(.button).controlSize(.small)
                .help("The racket's trail on the stage (its head and grip over the swing, your keys marked).")
            Toggle(isOn: $desk.showsGhost) { Label("AI", systemImage: "person.fill.questionmark") }
                .toggleStyle(.button).controlSize(.small)
                .help("The AI's body alone, faint, beside yours: to see what your turns change.")
            Menu {
                Picker("Onion skins", selection: $desk.onion) { ForEach(0...4, id: \.self) { Text($0 == 0 ? "Off" : "\($0) either side").tag($0) } }
                Picker("Every", selection: $desk.onionStep) { ForEach([1, 2, 3, 5], id: \.self) { Text("\($0) frame\($0 == 1 ? "" : "s")").tag($0) } }
            } label: { Label(desk.onion == 0 ? "Onion" : "Onion \(desk.onion)", systemImage: "square.3.layers.3d") }
                .menuStyle(.borderlessButton).fixedSize()
                .help("Onion skins: the body and racket a few frames before (blue) and after (orange), faint.")
            Menu {
                Toggle("Racket (set in 3D)", isOn: $desk.keyRacket)
                Divider()
                ForEach(AnimateBodyGroup.allCases) { g in
                    Toggle(g.rawValue, isOn: Binding(get: { desk.keyGroups.contains(g) }, set: { on in if on { desk.keyGroups.insert(g) } else { desk.keyGroups.remove(g) } }))
                }
            } label: { Label("Keying", systemImage: "key") }
                .menuStyle(.borderlessButton).fixedSize()
                .help("What I keys when no row is chosen, and what ⌥⌘C copies: the racket's 3D, and these body groups.")
            Toggle(isOn: host.handle) { Label("Handle", systemImage: "move.3d") }
                .toggleStyle(.button).controlSize(.small)
                .help("The handle on the racket's own 3D at the frame shown (W-style arrows to move it, arcs to turn it). Let go: that frame's set in 3D (a ◆ key), your 2D key there not touched, and the swing worked out again.")
            Spacer()
            transport
            Spacer()
            if host.working { ProgressView().controlSize(.mini) }
            Text(desk.status).font(.caption).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: 320, alignment: .trailing)
                .help(desk.status)
            Toggle("Auto refit", isOn: $desk.autoRefit).toggleStyle(.checkbox).controlSize(.small)
                .help("After the racket's keys are moved, deleted or added here, work its 3D out again over the whole swing (Finish 3D).")
            Button { host.refit() } label: { Label("Finish 3D", systemImage: "cube") }
                .controlSize(.small).keyboardShortcut(.return, modifiers: [.option, .command]).disabled(host.working)
                .help("Finish 3D (⌥⌘↩): the racket's 3D over the whole swing again, from your 2D keys and the frames set in 3D.")
            TimelineView(.animation(minimumInterval: 1 / 15, paused: !clip.engine.isPlaying)) { _ in
                let t = AnimateLook.now(clip)
                Text(String(format: "f %d · %.3f s", Int((t / clip.frameLength).rounded()), t))
                    .monospacedDigit().font(.callout).foregroundStyle(.secondary).frame(width: 140, alignment: .trailing)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .onChange(of: desk.view) { _, v in if let c = v.stage { host.camera.wrappedValue = c } }
        .background { shortcuts }
    }

    /// The editing keys: ⌫ deletes the keys chosen, I adds one on the row chosen at the frame shown,
    /// ⌘A chooses all the row's keys, Esc lets go of them (or, with none chosen, closes Animate).
    private var shortcuts: some View {
        Group {
            Button("") { AnimateEdit.delete(desk, clip, host: host) }.keyboardShortcut(.delete, modifiers: [])
            Button("") { AnimateEdit.insert(desk, clip, at: AnimateLook.now(clip), host: host) }.keyboardShortcut("i", modifiers: [])
            Button("") {
                let all = AnimateLook.keys(clip)
                desk.selected = Set((desk.chosen.flatMap { all[$0] } ?? all.filter { $0.key != .seen && $0.key != .checks }.values.flatMap { $0 }).filter { !$0.kind.fixed })
            }.keyboardShortcut("a", modifiers: .command)
            Button("") {
                if desk.selected.isEmpty { host.close() } else { desk.selected = []; desk.chosenKey = nil }
            }.keyboardShortcut(.escape, modifiers: [])
            // Blender's: G the handle, ⌥I deletes a key, Tab back to Fix mode; ⌥⌘C / ⌥⌘V copy and paste a pose.
            Button("") { host.handle.wrappedValue.toggle() }.keyboardShortcut("g", modifiers: [])
            Button("") { AnimateEdit.delete(desk, clip, host: host) }.keyboardShortcut("i", modifiers: .option)
            Button("") { host.close() }.keyboardShortcut(.tab, modifiers: [])
            Button("") { AnimateEdit.copy(desk, clip, at: AnimateLook.now(clip)) }.keyboardShortcut("c", modifiers: [.option, .command])
            Button("") { AnimateEdit.paste(desk, clip, at: AnimateLook.now(clip), host: host) }.keyboardShortcut("v", modifiers: [.option, .command])
        }
        .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
    }

    private var transport: some View {
        HStack(spacing: 4) {
            Button { jumpKey(-1) } label: { Image(systemName: "backward.end.fill") }
                .keyboardShortcut(.downArrow, modifiers: []).help("Back to the key before (↓).")
            Button { step(-1) } label: { Image(systemName: "backward.frame.fill") }
                .keyboardShortcut(.leftArrow, modifiers: []).help("Back a frame (←).")
            Button { clip.engine.togglePlayPause() } label: { Image(systemName: clip.engine.isPlaying ? "pause.fill" : "play.fill").frame(width: 18) }
                .keyboardShortcut(.space, modifiers: []).help("Play or pause (Space).")
            Button { step(1) } label: { Image(systemName: "forward.frame.fill") }
                .keyboardShortcut(.rightArrow, modifiers: []).help("On a frame (→).")
            Button { jumpKey(1) } label: { Image(systemName: "forward.end.fill") }
                .keyboardShortcut(.upArrow, modifiers: []).help("On to the next key (↑).")
        }
        .buttonStyle(.borderless)
    }

    /// Plays round and round between two moments.
    private func loop(_ a: Double, _ b: Double) {
        guard b > a else { return }
        clip.engine.setPlaybackBounds(a...b)
        AnimateLook.seek(clip, to: a)
        Task {
            await clip.engine.seekToTime(a)
            clip.engine.play()
        }
        desk.status = String(format: "Looping %.2f–%.2f s", a, b)
    }

    private func step(_ by: Int) {
        let t = AnimateLook.now(clip) + Double(by) * clip.frameLength
        AnimateLook.seek(clip, to: t)
        AnimateLook.settle(clip, at: t)
    }

    /// The next (or last) key in the row chosen, else in any row.
    private func jumpKey(_ way: Int) {
        let all = AnimateLook.keys(clip)
        let keys = (desk.chosen.flatMap { all[$0] } ?? all.filter { $0.key != .seen && $0.key != .checks }.values.flatMap { $0 }).map(\.time).sorted()
        let t = AnimateLook.now(clip), eps = clip.frameLength / 2
        let to = way > 0 ? keys.first { $0 > t + eps } : keys.last { $0 < t - eps }
        guard let to else { return }
        AnimateLook.seek(clip, to: to)
        AnimateLook.settle(clip, at: to)
    }
}

// MARK: - Outliner

private struct AnimateOutliner: View {
    @Bindable var desk: AnimateDesk
    let clip: Clip

    var body: some View {
        let keys = AnimateLook.keys(clip)
        List {
            Section {
                row(.body(.spine), "Spine & hips", "figure.stand", keys)
                ForEach(AnimateBodyGroup.allCases.filter { $0 != .spine }) { g in row(.body(g), g.rawValue, "circle.dotted", keys, indent: true) }
            } header: {
                header("Player", on: nil, help: "")
            }
            Section {
                row(.racket2D, "2D keys (video)", "pencil.and.outline", keys)
                row(.racket3D, "Set in 3D", "cube", keys)
                row(.fitted, clip.racket3D == nil ? "3D movement (Finish 3D)" : "3D movement · \(clip.racket3D?.poses.count ?? 0) frames", "point.topleft.down.to.point.bottomright.curvepath", keys)
                row(.seen, "AI detected", "sparkles", keys)
            } header: {
                header("Racket", on: $desk.showsRacket, help: "Show the racket in the Camera view.")
            }
            Section("Camera") {
                Label(clip.racket3D.map { String(format: "Video lens · %.0f mm", $0.mm35) } ?? "Video lens (after Finish 3D)", systemImage: "video")
                    .font(.callout).foregroundStyle(.secondary)
                    .help(clip.racket3D.map { "The lens the racket's 3D is worked out through: \($0.lensFrom)." } ?? "Finish 3D works the lens out.")
            }
            Section("Layers") {
                Label("AI body", systemImage: "lock.fill").font(.callout)
                    .help("The AI's body: never changed here; the layers below turn it.")
                ForEach(clip.layers) { layer in
                    HStack {
                        Label(layer.name, systemImage: layer.name == Clip.madeLayer ? "wand.and.stars" : "square.stack.3d.up")
                        Spacer()
                        Text("\(keys[.layer(layer.id)]?.count ?? 0)").monospacedDigit().foregroundStyle(.secondary)
                        Image(systemName: layer.on ? "eye" : "eye.slash").foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    .contentShape(Rectangle())
                    .background(desk.chosen == .layer(layer.id) ? Theme.accent.opacity(0.25) : .clear)
                    .onTapGesture { desk.chosen = desk.chosen == .layer(layer.id) ? nil : .layer(layer.id) }
                    .help("A layer of turns by hand on top of the AI's body: \(keys[.layer(layer.id)]?.count ?? 0) keys. (Turned on and off in Fix mode.)")
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func header(_ title: String, on: Binding<Bool>?, help: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            if let on {
                Button { on.wrappedValue.toggle() } label: { Image(systemName: on.wrappedValue ? "eye" : "eye.slash") }
                    .buttonStyle(.borderless).help(help)
            }
        }
    }

    private func row(_ channel: AnimateChannel, _ title: String, _ icon: String, _ keys: [AnimateChannel: [AnimateKey]], indent: Bool = false) -> some View {
        HStack {
            Label(title, systemImage: icon).padding(.leading, indent ? 12 : 0)
            Spacer()
            if let n = keys[channel]?.count, n > 0 { Text("\(n)").monospacedDigit().foregroundStyle(.secondary) }
        }
        .font(.callout)
        .contentShape(Rectangle())
        .listRowBackground(desk.chosen == channel ? Theme.accent.opacity(0.25) : Color.clear)
        .onTapGesture { desk.chosen = desk.chosen == channel ? nil : channel }
        .help("Choose this row: its keys light up in the dope sheet, and ↑ ↓ jump between them.")
    }
}

// MARK: - Viewport

private struct AnimateViewport: View {
    @Bindable var desk: AnimateDesk
    let clip: Clip
    let host: AnimateHost

    var body: some View {
        ZStack(alignment: .topLeading) {
            if desk.view == .camera {
                AnimateCameraView(desk: desk, clip: clip)
            } else {
                // The Fix stage itself: the same figures, racket, blur, handle and trail.
                host.viewport
            }
            overlays.padding(8)
        }
        .background(Color.black)
    }

    private var overlays: some View {
        HStack(spacing: 6) {
            if desk.view == .camera {
                chip("Blur", on: $desk.showsBlur, help: "Motion blur: where the racket moves fast enough to blur the video, its 3D is blurred too.")
                chip("Drawn", on: $desk.showsDrawn, help: "Your 2D key at this frame, dashed, over the video.")
                chip("Misses", on: $desk.showsMisses, help: "Red ticks from each point you drew to where the 3D racket lands on the picture.")
            }
        }
    }

    private func chip(_ title: String, on: Binding<Bool>, help: String) -> some View {
        Toggle(title, isOn: on).toggleStyle(.button).controlSize(.small).help(help)
    }
}

/// Through the video's own lens: the video, the racket's 3D drawn over it through the camera it was
/// worked out with, your 2D key at the frame dashed, and red ticks for how far each drawn point is off.
private struct AnimateCameraView: View {
    @Bindable var desk: AnimateDesk
    let clip: Clip

    var body: some View {
        GeometryReader { space in
            let size = clip.engine.player?.currentItem?.presentationSize ?? .zero
            let fit = Self.fit(size, in: space.size)
            ZStack {
                if let player = clip.engine.player { AnimatePlayerLayer(player: player) }
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !clip.engine.isPlaying)) { _ in
                    let t = AnimateLook.now(clip)
                    Canvas { ctx, _ in draw(&ctx, at: t, fit: fit) }
                }
                if clip.racket3D == nil {
                    Text("Finish 3D first: the camera is the one the racket's 3D was worked out through.")
                        .font(.callout).padding(8).background(.black.opacity(0.6), in: .rect(cornerRadius: 6))
                }
            }
        }
    }

    /// Where the picture sits in the view: its scale and top-left corner.
    static func fit(_ size: CGSize, in view: CGSize) -> (scale: Double, origin: CGPoint) {
        guard size.width > 0, size.height > 0 else { return (1, .zero) }
        let s = min(view.width / size.width, view.height / size.height)
        return (s, CGPoint(x: (view.width - size.width * s) / 2, y: (view.height - size.height * s) / 2))
    }

    /// A picture point (pixels, y up from the top: the picture's own) on the view.
    private func at(_ p: SIMD2<Double>, _ fit: (scale: Double, origin: CGPoint)) -> CGPoint {
        CGPoint(x: fit.origin.x + p.x * fit.scale, y: fit.origin.y - p.y * fit.scale)
    }

    private func draw(_ ctx: inout GraphicsContext, at t: Double, fit: (scale: Double, origin: CGPoint)) {
        let half = AnimateLook.half(clip)
        guard let path = clip.racket3D else { return }
        let camera = path.camera
        // The 3D racket: the shaft, and the head's rim round its middle.
        if desk.showsRacket, let p = path.pose(at: t, half: half) {
            let smear = desk.showsBlur && (p.blur ?? 0) > 0
            let times = smear ? (0..<7).map { p.time + 2 * half * 0.75 * (p.blur ?? 0) * (Double($0) / 6 - 0.5) } : [p.time]
            for time in times {
                guard let q = smear ? path.interpolated(at: time) : p else { continue }
                outline(&ctx, q, camera, fit, opacity: smear ? 0.3 : 1)
            }
            // How far each point drawn there is from where the 3D lands.
            if desk.showsMisses, case .rig(let rig, _)? = clip.racketDrafts.first(where: { abs($0.key - t) < half })?.value,
               let shown = RacketPath3D.shown(p.grip, p.along, p.across, camera) {
                var ticks = Path()
                for (a, b) in zip(RacketPath3D.drawn(rig), shown) { ticks.move(to: at(a, fit)); ticks.addLine(to: at(b, fit)) }
                ctx.stroke(ticks, with: .color(.red), lineWidth: 2)
            }
        }
        // Your 2D key here, dashed.
        if desk.showsDrawn, case .rig(let rig, _)? = clip.racketDrafts.first(where: { abs($0.key - t) < half })?.value {
            let d = RacketPath3D.drawn(rig).map { at($0, fit) }
            var shape = Path()
            shape.move(to: d[0]); shape.addLine(to: d[2])
            let c = CGPoint(x: (d[1].x + d[2].x) / 2, y: (d[1].y + d[2].y) / 2)
            let a = CGPoint(x: d[1].x - c.x, y: d[1].y - c.y), b = CGPoint(x: d[3].x - c.x, y: d[3].y - c.y)
            for k in 0...40 {
                let u = Double(k) / 40 * 2 * .pi
                let p = CGPoint(x: c.x + a.x * cos(u) + b.x * sin(u), y: c.y + a.y * cos(u) + b.y * sin(u))
                if k == 0 { shape.move(to: p) } else { shape.addLine(to: p) }
            }
            ctx.stroke(shape, with: .color(.yellow), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        }
    }

    private func outline(_ ctx: inout GraphicsContext, _ p: RacketPath3D.Pose, _ camera: PictureCamera, _ fit: (scale: Double, origin: CGPoint), opacity: Double) {
        let centre = p.grip + p.along * RacketPath3D.reach
        var shape = Path()
        if let butt = camera.project(p.butt), let throat = camera.project(centre - p.along * RacketPath3D.headAlong) {
            shape.move(to: at(butt, fit)); shape.addLine(to: at(throat, fit))
        }
        var first = true
        for k in 0...48 {
            let u = Double(k) / 48 * 2 * .pi
            guard let q = camera.project(centre + p.along * (RacketPath3D.headAlong * cos(u)) + p.across * (RacketPath3D.headAcross * sin(u))) else { first = true; continue }
            if first { shape.move(to: at(q, fit)); first = false } else { shape.addLine(to: at(q, fit)) }
        }
        ctx.stroke(shape, with: .color(Theme.accent.opacity(opacity)), lineWidth: 2.5)
    }
}

/// The clip's own player shown here as well (the same player: it plays and seeks with the clip).
private struct AnimatePlayerLayer: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspect
        view.layer = layer
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        (view.layer as? AVPlayerLayer)?.player = player
    }
}

// MARK: - Inspector

private struct AnimateInspector: View {
    @Bindable var desk: AnimateDesk
    let clip: Clip
    let host: AnimateHost

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 10, paused: !clip.engine.isPlaying)) { _ in
            let t = AnimateLook.now(clip)
            Form {
                if let key = desk.chosenKey { keySection(key) }
                checksSection(at: t)
                racket(at: t)
                swingSection(at: t)
                poseSection(at: t)
                bodySection(at: t)
            }
            .formStyle(.grouped)
        }
    }

    @ViewBuilder private func racket(at t: Double) -> some View {
        let half = AnimateLook.half(clip)
        Section("Racket · f \(Int((t / clip.frameLength).rounded()))") {
            let source: String = {
                if clip.racket3DSet.keys.contains(where: { abs($0 - t) < half }) { return "Set in 3D" }
                if case .rig? = clip.racketDrafts.first(where: { abs($0.key - t) < half })?.value { return "Your 2D key" }
                if clip.racket3D?.pose(at: t, half: half) != nil { return "Fitted (Finish 3D)" }
                return "—"
            }()
            LabeledContent("Source", value: source)
            if let path = clip.racket3D, let p = path.pose(at: t, half: half) {
                let speed = AnimateLook.speeds(path).min { abs($0.time - t) < abs($1.time - t) }?.speed ?? 0
                LabeledContent("Head speed", value: String(format: "%.1f m/s · %.0f km/h", speed, speed * 3.6))
                LabeledContent("Shaft", value: String(format: "%.0f° from level", asin(max(-1, min(1, p.along.y))) * 180 / .pi))
                LabeledContent("Strings face", value: String(format: "%.0f° from upright", asin(max(-1, min(1, p.face.y))) * 180 / .pi))
                LabeledContent("Blur", value: (p.blur ?? 0) > 0 ? String(format: "%.0f%%", (p.blur ?? 0) * 100) : "sharp")
                LabeledContent("On the video", value: String(format: "%.1f px off the drawing", p.miss))
                LabeledContent("Grip at", value: String(format: "%.2f, %.2f, %.2f m", p.grip.x, p.grip.y, p.grip.z))
            } else {
                Text("No 3D here: press Finish 3D.").font(.caption).foregroundStyle(.secondary)
            }
            LabeledContent("In hand", value: clip.foundRacket.isEmpty ? "No: its own 3D" : "Yes (Make 3D + racket)")
        }
    }

    @ViewBuilder private func bodySection(at t: Double) -> some View {
        Section("Body") {
            if let pose = AnimateLook.pose(clip, at: t) {
                let side = clip.racketHand ?? .right
                let angles: [(String, BodyAngle)] = side == .right
                    ? [("Elbow", .rightElbow), ("Shoulder", .rightShoulder), ("Hip", .rightHip), ("Knee", .rightKnee), ("Other knee", .leftKnee)]
                    : [("Elbow", .leftElbow), ("Shoulder", .leftShoulder), ("Hip", .leftHip), ("Knee", .leftKnee), ("Other knee", .rightKnee)]
                ForEach(angles, id: \.0) { name, angle in
                    LabeledContent(name, value: pose.degrees(angle).map { String(format: "%.0f°", $0) } ?? "—")
                }
                Text("The AI's body (your turns on top aren't counted here).").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("No body at this frame.").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func checksSection(at t: Double) -> some View {
        let half = AnimateLook.half(clip)
        if let said = AnimateLook.checks(clip).first(where: { abs($0.key.time - t) < half })?.value {
            Section("Check") {
                Label(said, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.callout)
                    .help("Worked out from the racket's 3D and the body as shown at this frame (the AI's with your turns).")
            }
        }
    }

    /// The swing: contact, the stretch the racket's held in the hand, your layers' mix.
    @ViewBuilder private func swingSection(at t: Double) -> some View {
        let phases = AnimateLook.phases(clip)
        Section("Swing") {
            LabeledContent("Contact", value: phases[.contact].map { String(format: "f %d%@", Int(($0 / clip.frameLength).rounded()), clip.animate.contact == nil ? " (fastest)" : "") } ?? "—")
            HStack {
                Button("Contact here") { AnimateEdit.setContact(desk, clip, t, host: host) }
                    .help("The ball's hit at this frame: smoothing lets go round it, so the swing isn't rounded off there; the phases follow.")
                Button("Fastest") { AnimateEdit.setContact(desk, clip, nil, host: host) }.disabled(clip.animate.contact == nil)
                    .help("Contact back to the frame the racket's head is fastest.")
            }
            .controlSize(.small)
            LabeledContent("In hand", value: clip.foundRacket.isEmpty ? "No: its own 3D" : "Yes")
            HStack {
                Button("Join") { host.join() }
                    .help("Make 3D + racket: the racket put in the hand, the arm turned to hold it.")
                Button("Unjoin") { host.unjoin() }.disabled(clip.foundRacket.isEmpty)
                    .help("Clear what Make 3D + racket worked out: the body back as the AI had it with your own turns, the racket on its own.")
            }
            .controlSize(.small)
            Picker("Held", selection: Binding(get: { heldChoice(phases) }, set: { setHeld($0, phases) })) {
                Text("All through").tag(0)
                Text("Take-back → Finish").tag(1)
                Text("Drop → Finish").tag(2)
                Text("Round contact (±0.1 s)").tag(3)
            }
            .disabled(clip.foundRacket.isEmpty)
            .help("Once joined: where the racket's in the hand. Outside it, its own 3D, free of the body.")
            if clip.animate.held != nil {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(format: "Into the hand over %.2f s", clip.animate.heldEase)).font(.caption)
                    Slider(value: Binding(get: { clip.animate.heldEase }, set: { clip.animate.heldEase = $0 }), in: 0.01...0.4)
                }
                .help("How long the racket takes to go into the hand (and out of it) at the held stretch's ends: the racket and the arm eased between their own and held.")
            }
            Toggle("Feet planted", isOn: Binding(get: { clip.animate.plant }, set: { clip.animate.plant = $0 }))
                .help("While a foot's still on the court, the body's slide across the floor is put right so that foot stays where it landed (the racket's own 3D stays where it is).")
            VStack(alignment: .leading, spacing: 2) {
                Text(String(format: "Your turns count %.0f%%", clip.animate.mix * 100)).font(.caption)
                Slider(value: Binding(get: { clip.animate.mix }, set: { clip.animate.mix = $0 }), in: 0...1)
            }
            .help("How much your layers of turns count: 0 shows the AI's body alone, 1 as you set them. (Saved with the clip.)")
        }
    }

    private func heldChoice(_ phases: [AnimatePhase: Double]) -> Int {
        guard let held = clip.animate.held else { return 0 }
        for (k, from) in [(1, AnimatePhase.takeBack), (2, .drop)] where phases[from].map({ abs($0 - held.lowerBound) < 1e-6 }) == true { return k }
        return 3
    }

    private func setHeld(_ choice: Int, _ phases: [AnimatePhase: Double]) {
        let finish = phases[.finish] ?? clip.end, contact = phases[.contact] ?? AnimateLook.now(clip)
        switch choice {
        case 1: clip.animate.held = phases[.takeBack].map { $0...max($0, finish) }
        case 2: clip.animate.held = phases[.drop].map { $0...max($0, finish) }
        case 3: clip.animate.held = (contact - 0.1)...(contact + 0.1)
        default: clip.animate.held = nil
        }
    }

    /// Posing a joint: three turns about its own axes, keyed at the frame shown as they're dragged.
    @ViewBuilder private func poseSection(at t: Double) -> some View {
        Section("Pose") {
            Picker("Joint", selection: $desk.poseJoint) { ForEach(AnimateJoints.all, id: \.self) { Text($0).tag($0) } }
                .help("The joint turned by the sliders below.")
            ForEach([("Turn X", 0), ("Turn Y", 1), ("Turn Z", 2)], id: \.1) { name, axis in
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(format: "%@ %+.0f°", name, desk.poseDelta[axis])).font(.caption).monospacedDigit()
                    Slider(value: Binding(get: { desk.poseDelta[axis] }, set: { v in
                        if desk.poseBase == nil {
                            desk.poseBase = desk.preview.flatMap { $0.joint == desk.poseJoint && abs($0.time - t) < AnimateLook.half(clip) ? $0.turn : nil }
                                ?? AnimateEdit.ownTurn(clip, desk.poseJoint, at: t)
                        }
                        desk.poseDelta[axis] = v
                        if desk.autoKey {
                            AnimateEdit.pose(desk, clip, joint: desk.poseJoint, base: desk.poseBase!, delta: desk.poseDelta, at: t)
                        } else {
                            desk.preview = AnimatePreview(joint: desk.poseJoint, time: AnimateEdit.snap(clip, t),
                                                          turn: AnimateEdit.turned(desk.poseBase!, by: desk.poseDelta))
                            desk.status = "\(desk.poseJoint) turned, not keyed: press I to key it"
                        }
                    }), in: -120...120) { editing in
                        if !editing { desk.poseDelta = .zero; desk.poseBase = nil }
                    }
                }
                .help("Turn the joint about its own \(["x", "y", "z"][axis]) axis: keyed at this frame (in your own layer) as you drag; the slider goes back to 0 on letting go, the turn kept.")
            }
            Button("Take this joint's key out") { AnimateEdit.unpose(desk, clip, joint: desk.poseJoint, at: t) }
                .controlSize(.small)
                .help("Take the chosen joint's key at this frame out of your layers (the AI's body underneath stays).")
            Button("Mirror pose (left ↔ right)") { AnimateEdit.mirror(desk, clip, at: t) }
                .controlSize(.small)
                .help("Your turns at this frame mirrored: each left joint gets its right one's turn, mirrored, and the other way round; the spine's mirrored in place. Keyed at this frame.")
        }
        .onChange(of: desk.poseJoint) { _, _ in desk.poseDelta = .zero; desk.poseBase = nil; desk.preview = nil }
    }

    @ViewBuilder private func keySection(_ key: AnimateKey) -> some View {
        Section("Key chosen") {
            LabeledContent("Kind", value: key.kind.rawValue)
            LabeledContent("At", value: String(format: "f %d · %.3f s", Int((key.time / clip.frameLength).rounded()), key.time))
            if [.drawn, .set3D].contains(key.kind) {
                Picker("Ease", selection: Binding(get: { clip.animate.ease.first { abs($0.key - key.time) < 1e-6 }?.value ?? .smooth },
                                                  set: { AnimateEdit.setEase(desk, clip, $0, at: key.time, host: host) })) {
                    ForEach(AnimateEase.allCases.filter { key.kind == .set3D || $0 != .hold }) { Text($0.rawValue).tag($0) }
                }
                .help("How the racket passes through this key: Smooth, Sharp (a corner: smoothing lets go here) or Hold (a 3D key kept still till the next key). The swing's worked out again.")
            }
            if desk.selected.count > 1 { LabeledContent("Chosen", value: "\(desk.selected.count) keys") }
            Text(key.kind.fixed ? "Shown only: it can't be moved or deleted." : "Drag to move it (and the others chosen) · ⌫ deletes · I adds a key on the row chosen.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Dope sheet and graph

private struct AnimateTimeline: View {
    @Bindable var desk: AnimateDesk
    let clip: Clip
    let host: AnimateHost
    /// A drag in the dope sheet: what it does (decided where it starts), and how far it's gone.
    @State private var drag: DopeDrag?
    enum DopeDrag { case scrub, move(Double), box(CGRect), phase(AnimatePhase) }
    private let labelWidth: CGFloat = 170, rowHeight: CGFloat = 20

    private var rows: [(AnimateChannel, String)] {
        [(.racket2D, "Racket · 2D keys"), (.racket3D, "Racket · set in 3D"), (.fitted, "Racket · 3D movement"), (.seen, "Racket · AI detected"), (.checks, "Checks")]
            + AnimateBodyGroup.allCases.map { (.body($0), "Body · \($0.rawValue)") }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $desk.tab) { ForEach(AnimateTab.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 200)
                    .help("The dope sheet (every key, by where it came from) or the graph (how fast the racket's head goes, and how blurred).")
                Picker("", selection: $desk.range) { ForEach(AnimateRange.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 170)
                    .help("Look at the swing (your first 2D key to your last) or the whole clip.")
                Image(systemName: "minus.magnifyingglass").foregroundStyle(.secondary)
                Slider(value: $desk.zoom, in: 1...12).frame(width: 110).controlSize(.small)
                    .help("Zoom the dope sheet and graph in round the frame shown.")
                Image(systemName: "plus.magnifyingglass").foregroundStyle(.secondary)
                Spacer()
                legend
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            Divider()
            switch desk.tab {
            case .dope: dope
            case .graph: graph
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 10) {
            ForEach([AnimateKey.Kind.drawn, .set3D, .body, .made, .seen, .check], id: \.self) { kind in
                HStack(spacing: 3) {
                    AnimateKeyMark(kind: kind, chosen: false)
                    Text(Self.short(kind)).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .help("● drawn on the video · ◆ set in 3D · ◆ body turned by hand · ◇ body made from 2D · · seen by the AI · ⚠ a check. The bar: Finish 3D's movement, shaded where blurred. The flags on the ruler: the swing's phases (drag one to move it).")
    }

    static func short(_ kind: AnimateKey.Kind) -> String {
        switch kind {
        case .drawn, .drawnHidden, .drawnOff: "2D"
        case .set3D: "3D"
        case .body: "Body"
        case .made: "Made"
        case .seen: "AI"
        case .check: "Check"
        }
    }

    private var dope: some View {
        let keys = AnimateLook.keys(clip)
        let span = AnimateLook.shown(clip, desk)
        let phases = AnimateLook.phases(clip)
        return GeometryReader { space in
            let width = max(1, space.size.width - labelWidth - 12)
            let x = { (t: Double) -> CGFloat in labelWidth + CGFloat((t - span.lowerBound) / (span.upperBound - span.lowerBound)) * width }
            let time = { (px: CGFloat) -> Double in span.lowerBound + Double((px - labelWidth) / width) * (span.upperBound - span.lowerBound) }
            let perPoint = (span.upperBound - span.lowerBound) / Double(width)
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    ruler(span: span, x: x)
                        .overlay(alignment: .topLeading) {
                            ForEach(AnimatePhase.allCases.filter { phases[$0].map(span.contains) ?? false }) { phase in
                                Text(phase.rawValue).font(.system(size: 8, weight: .semibold))
                                    .padding(.horizontal, 3).background(phase == .contact ? Color.red.opacity(0.8) : Color.white.opacity(0.18), in: .rect(cornerRadius: 3))
                                    .offset(x: x(phases[phase]!) - 2, y: 1).allowsHitTesting(false)
                            }
                        }
                        .frame(height: 24)
                    ForEach(rows, id: \.1) { channel, title in
                        row(channel, title, keys[channel] ?? [], x: x)
                    }
                    Spacer(minLength: 0)
                }
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !clip.engine.isPlaying)) { _ in
                    let px = x(AnimateLook.now(clip))
                    Rectangle().fill(Theme.accent).frame(width: 1.5).offset(x: px).allowsHitTesting(false)
                        .opacity(px >= labelWidth ? 1 : 0)
                }
                if case .box(let r)? = drag {
                    Rectangle().fill(Color.white.opacity(0.08)).overlay(Rectangle().stroke(Color.white.opacity(0.6), lineWidth: 1))
                        .frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY).allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                if drag == nil { drag = begin(at: g.startLocation, keys: keys, phases: phases, x: x, time: time) }
                switch drag {
                case .phase(let phase)?: AnimateEdit.setPhase(desk, clip, phase, to: time(g.location.x))
                case .scrub?: AnimateLook.seek(clip, to: time(g.location.x))
                case .move?: drag = .move(Double(g.translation.width) * perPoint)
                case .box?:
                    drag = .box(CGRect(x: min(g.startLocation.x, g.location.x), y: min(g.startLocation.y, g.location.y),
                                       width: abs(g.translation.width), height: abs(g.translation.height)))
                case nil: break
                }
            }.onEnded { g in
                let was = drag
                drag = nil
                switch was {
                case .phase(let phase)?:
                    desk.status = "\(phase.rawValue) set at f \(Int((time(g.location.x) / clip.frameLength).rounded()))"
                    if phase == .contact { AnimateEdit.setContact(desk, clip, time(g.location.x), host: host) }
                case .scrub?: AnimateLook.settle(clip, at: time(g.location.x))
                case .move(let by)?:
                    if abs(by) >= AnimateLook.half(clip) { AnimateEdit.move(desk, clip, by: by, host: host) }
                    else if let key = desk.chosenKey {
                        AnimateLook.seek(clip, to: key.time)
                        AnimateLook.settle(clip, at: key.time)
                    }
                case .box(let r)?:
                    var chosen: Set<AnimateKey> = NSEvent.modifierFlags.contains(.shift) ? desk.selected : []
                    for (k, (channel, _)) in rows.enumerated() {
                        let y = 24 + CGFloat(k) * rowHeight + rowHeight / 2
                        guard y >= r.minY, y <= r.maxY else { continue }
                        for key in keys[channel] ?? [] where !key.kind.fixed && x(key.time) >= r.minX && x(key.time) <= r.maxX { chosen.insert(key) }
                    }
                    desk.selected = chosen
                case nil: break
                }
            })
        }
    }

    /// What a drag starting here does: on a key, chooses it (Shift or ⌘: adds or takes it away) and
    /// moves the keys chosen; on a row's name, chooses the row; with Shift on nothing, a box chooses the
    /// keys in it; elsewhere it scrubs.
    private func begin(at p: CGPoint, keys: [AnimateChannel: [AnimateKey]], phases: [AnimatePhase: Double], x: (Double) -> CGFloat, time: (CGFloat) -> Double) -> DopeDrag {
        let k = Int((p.y - 24) / rowHeight)
        let flags = NSEvent.modifierFlags
        // On the ruler, on a phase's flag: it's moved.
        if p.y < 24, let phase = phases.filter({ abs(x($0.value) - p.x) <= 7 }).min(by: { abs(x($0.value) - p.x) < abs(x($1.value) - p.x) })?.key {
            return .phase(phase)
        }
        if p.y >= 24, rows.indices.contains(k) {
            let channel = rows[k].0
            if p.x < labelWidth {
                desk.chosen = desk.chosen == channel ? nil : channel
                return .box(.zero)
            }
            if let key = (keys[channel] ?? []).filter({ !$0.kind.fixed }).min(by: { abs(x($0.time) - p.x) < abs(x($1.time) - p.x) }),
               abs(x(key.time) - p.x) <= 6 {
                if flags.contains(.shift) || flags.contains(.command) {
                    if desk.selected.contains(key) { desk.selected.remove(key) } else { desk.selected.insert(key) }
                } else if !desk.selected.contains(key) {
                    desk.selected = [key]
                }
                desk.chosenKey = key
                desk.chosen = channel
                return .move(0)
            }
        }
        if flags.contains(.shift) { return .box(CGRect(origin: p, size: .zero)) }
        if !flags.contains(.command) { desk.selected = [] }
        return .scrub
    }

    /// The seconds along the top, and the blur under them (darker, more blurred).
    private func ruler(span: ClosedRange<Double>, x: @escaping (Double) -> CGFloat) -> some View {
        Canvas { ctx, size in
            let length = span.upperBound - span.lowerBound
            let step = length > 4 ? 1.0 : length > 1.5 ? 0.25 : 0.1
            var t = (span.lowerBound / step).rounded(.up) * step
            while t <= span.upperBound {
                let px = x(t)
                ctx.stroke(Path { $0.move(to: CGPoint(x: px, y: 12)); $0.addLine(to: CGPoint(x: px, y: 24)) }, with: .color(.secondary), lineWidth: 1)
                ctx.draw(Text(String(format: step < 0.25 ? "%.1f" : "%.2f", t)).font(.system(size: 9)).foregroundStyle(.secondary), at: CGPoint(x: px + 2, y: 6), anchor: .leading)
                t += step
            }
            if let path = clip.racket3D {
                for p in path.poses where (p.blur ?? 0) > 0 {
                    let w = max(2, x(p.time + AnimateLook.half(clip)) - x(p.time - AnimateLook.half(clip)))
                    ctx.fill(Path(CGRect(x: x(p.time) - w / 2, y: 19, width: w, height: 5)), with: .color(.orange.opacity(0.25 + 0.75 * (p.blur ?? 0))))
                }
            }
            ctx.draw(Text("Blur").font(.system(size: 9)).foregroundStyle(.orange), at: CGPoint(x: 8, y: 21), anchor: .leading)
            _ = size
        }
        .help("Seconds; the orange strip under them is where the racket is blurred (darker, more).")
    }

    private func row(_ channel: AnimateChannel, _ title: String, _ keys: [AnimateKey], x: @escaping (Double) -> CGFloat) -> some View {
        let chosen = desk.chosen == channel
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(chosen ? Theme.accent.opacity(0.14) : Color.white.opacity(0.025))
            Text(title).font(.caption).foregroundStyle(chosen ? .primary : .secondary)
                .frame(width: labelWidth - 10, height: rowHeight, alignment: .leading).padding(.leading, 8)
            if channel == .fitted, let path = clip.racket3D, let first = path.poses.first?.time, let last = path.poses.last?.time {
                Capsule().fill(Theme.accent.opacity(0.35))
                    .frame(width: max(2, x(last) - x(first)), height: 6).offset(x: x(first), y: rowHeight / 2 - 3)
                ForEach(path.poses.indices.filter { (path.poses[$0].blur ?? 0) > 0 }, id: \.self) { k in
                    Rectangle().fill(Color.orange.opacity(0.3 + 0.6 * (path.poses[k].blur ?? 0)))
                        .frame(width: 2, height: 6).offset(x: x(path.poses[k].time) - 1, y: rowHeight / 2 - 3)
                }
            }
            ForEach(keys, id: \.self) { key in
                let picked = desk.selected.contains(key)
                let by: Double = if case .move(let d)? = drag, picked { d } else { 0 }
                let sharp = clip.animate.ease.contains { abs($0.key - key.time) < 1e-6 && $0.value == .sharp }
                let held = clip.animate.ease.contains { abs($0.key - key.time) < 1e-6 && $0.value == .hold }
                AnimateKeyMark(kind: key.kind, chosen: picked)
                    .overlay(alignment: .bottom) {
                        if sharp || held { Text(sharp ? "^" : "—").font(.system(size: 7, weight: .bold)).offset(y: 7) }
                    }
                    .offset(x: x(key.time + by) - 5, y: rowHeight / 2 - 5)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: rowHeight)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }
    }

    private var graph: some View {
        Group {
            if let path = clip.racket3D {
                let span = AnimateLook.shown(clip, desk)
                let curve = desk.curve
                let half = AnimateLook.half(clip)
                let points: [(time: Double, value: Double)] = curve == .speed
                    ? AnimateLook.speeds(path).filter { span.contains($0.time) }.map { ($0.time, $0.speed) }
                    : path.poses.filter { span.contains($0.time) }.map { ($0.time, curve.value($0)) }
                let set = path.poses.filter { p in span.contains(p.time) && clip.racket3DSet.keys.contains { abs($0 - p.time) < half } }
                let phases = AnimateLook.phases(clip)
                HStack(spacing: 0) {
                    List(AnimateCurve.allCases, selection: Binding(get: { desk.curve }, set: { desk.curve = $0 ?? .height })) { c in
                        Text(c.rawValue).font(.caption).tag(c)
                    }
                    .listStyle(.sidebar).frame(width: 160)
                    .help("The curve shown. Drag a point of it up or down to set that frame in 3D with only that value changed; the swing's worked out again round it. (Head speed only reads.)")
                    TimelineView(.animation(minimumInterval: 1 / 15, paused: !clip.engine.isPlaying)) { _ in
                        Chart {
                            ForEach(points, id: \.time) { p in
                                LineMark(x: .value("Time", p.time), y: .value(curve.rawValue, p.value)).foregroundStyle(Theme.accent)
                            }
                            ForEach(set, id: \.time) { p in
                                PointMark(x: .value("Time", p.time), y: .value(curve.rawValue, curve == .speed ? (points.first { $0.time == p.time }?.value ?? 0) : curve.value(p)))
                                    .symbol(.diamond).foregroundStyle(Theme.accent).symbolSize(70)
                            }
                            ForEach(path.poses.filter { span.contains($0.time) && ($0.blur ?? 0) > 0 }, id: \.time) { p in
                                RectangleMark(x: .value("Time", p.time), yStart: .value("", points.map(\.value).min() ?? 0), yEnd: .value("", points.map(\.value).max() ?? 1), width: 3)
                                    .foregroundStyle(Color.orange.opacity(0.1 + 0.25 * (p.blur ?? 0)))
                            }
                            ForEach(AnimatePhase.allCases.filter { phases[$0].map(span.contains) ?? false }) { phase in
                                RuleMark(x: .value("Phase", phases[phase]!))
                                    .foregroundStyle(phase == .contact ? Color.red.opacity(0.7) : Color.white.opacity(0.25))
                                    .annotation(position: .top, alignment: .leading) { Text(phase.rawValue).font(.system(size: 9)).foregroundStyle(.secondary) }
                            }
                            if let drag = desk.graphDrag {
                                PointMark(x: .value("Time", drag.time), y: .value(curve.rawValue, drag.value)).foregroundStyle(.white).symbolSize(90)
                            }
                            RuleMark(x: .value("Now", AnimateLook.now(clip))).foregroundStyle(Theme.accent)
                        }
                        .chartXScale(domain: span)
                        .chartYAxisLabel(curve.rawValue)
                        .chartOverlay { proxy in
                            Rectangle().fill(.clear).contentShape(Rectangle())
                                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                                    guard let t: Double = proxy.value(atX: g.startLocation.x) else { return }
                                    if curve.editable, abs(g.translation.height) > 3,
                                       let near = path.poses.min(by: { abs($0.time - t) < abs($1.time - t) }), let v: Double = proxy.value(atY: g.location.y) {
                                        desk.graphDrag = AnimateGraphDrag(time: near.time, value: v)
                                    } else if let now: Double = proxy.value(atX: g.location.x) {
                                        AnimateLook.seek(clip, to: now)
                                    }
                                }.onEnded { g in
                                    if let drag = desk.graphDrag {
                                        desk.graphDrag = nil
                                        AnimateEdit.setCurve(desk, clip, curve, at: drag.time, to: drag.value, host: host)
                                        AnimateLook.seek(clip, to: drag.time)
                                        AnimateLook.settle(clip, at: drag.time)
                                    } else if let t: Double = proxy.value(atX: g.location.x) {
                                        AnimateLook.settle(clip, at: t)
                                    }
                                })
                        }
                        .padding(10)
                    }
                }
            } else {
                ContentUnavailableView("No 3D movement yet", systemImage: "chart.xyaxis.line", description: Text("Press Finish 3D."))
            }
        }
    }
}

// MARK: - Editing keys (phase 2)

/// The dope sheet's edits on the clip: keys moved, deleted, added. Your 2D keys move as drawn (never
/// redrawn); a key isn't moved onto a frame that already has one of its kind. The racket's 3D is worked
/// out again afterwards (Auto refit). Undo (⌘Z) takes back each edit as one step, as in Fix mode.
@MainActor
enum AnimateEdit {
    /// The frame nearest `t`: one the AI looked at, else the video's.
    static func snap(_ clip: Clip, _ t: Double) -> Double {
        let half = AnimateLook.half(clip)
        if let seen = clip.racketSeen.map(\.time).min(by: { abs($0 - t) < abs($1 - t) }), abs(seen - t) < half { return seen }
        return (t / clip.frameLength).rounded() * clip.frameLength
    }

    private static func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-6 }

    /// Moves the keys chosen by `by` seconds (each to its nearest frame).
    static func move(_ desk: AnimateDesk, _ clip: Clip, by: Double, host: AnimateHost) {
        let keys = desk.selected.filter { !$0.kind.fixed }
        guard !keys.isEmpty else { return }
        let half = AnimateLook.half(clip)
        var moved: Set<AnimateKey> = [], skipped = 0, racket = false
        // 2D keys: taken out all together, then put back where they go.
        func shift<V>(_ table: inout [Double: V], _ kinds: Set<AnimateKey.Kind>, retime: (inout V, Double) -> Void = { _, _ in }) {
            let going = keys.filter { kinds.contains($0.kind) }
            guard !going.isEmpty else { return }
            var lifted: [(AnimateKey, Double, V)] = []
            for key in going { if let from = table.first(where: { near($0.key, key.time) }) { table.removeValue(forKey: from.key); lifted.append((key, from.key, from.value)) } }
            for (key, from, value) in lifted {
                let to = snap(clip, from + by)
                var value = value
                if table.keys.contains(where: { abs($0 - to) < half }) || to < clip.trimStart || to > clip.end {
                    table[from] = value
                    skipped += 1
                    continue
                }
                retime(&value, to)
                table[to] = value
                var k = key; k.time = to
                moved.insert(k)
                racket = true
                // (Follow detected and Smooth start at your key: they go with it.)
                if let i = clip.racket2DFollow.firstIndex(where: { abs($0 - from) < half }) { clip.racket2DFollow[i] = to }
                if let i = clip.racketSmoothFrom.firstIndex(where: { abs($0 - from) < half }) { clip.racketSmoothFrom[i] = to }
            }
        }
        shift(&clip.racketDrafts, [.drawn, .drawnOff])
        shift(&clip.racketDraftsHidden, [.drawnHidden])
        shift(&clip.racket3DSet, [.set3D]) { pose, to in pose.time = to }
        // Body keys: every joint of the group with a key at that time, in the layers of that kind.
        for key in keys where key.kind == .body || key.kind == .made {
            guard case .body(let group) = key.channel else { continue }
            let to = snap(clip, key.time + by)
            var did = false
            for l in clip.layers.indices where (clip.layers[l].name == Clip.madeLayer) == (key.kind == .made) {
                func retime(_ list: inout [TurnKey]) {
                    guard let i = list.firstIndex(where: { near($0.time, key.time) }), !list.contains(where: { abs($0.time - to) < half }) else { return }
                    list[i].time = to
                    list.sort { $0.time < $1.time }
                    did = true
                }
                for name in clip.layers[l].joints.keys where AnimateBodyGroup.of(name) == group { retime(&clip.layers[l].joints[name]!) }
                if group == .fingers {
                    for name in clip.layers[l].fingers.keys {
                        guard let i = clip.layers[l].fingers[name]!.firstIndex(where: { near($0.time, key.time) }),
                              !clip.layers[l].fingers[name]!.contains(where: { abs($0.time - to) < half }) else { continue }
                        clip.layers[l].fingers[name]![i].time = to
                        clip.layers[l].fingers[name]!.sort { $0.time < $1.time }
                        did = true
                    }
                }
                for si in clip.layers[l].spans.indices {
                    for name in clip.layers[l].spans[si].joints.keys where AnimateBodyGroup.of(name) == group {
                        retime(&clip.layers[l].spans[si].joints[name]!)
                    }
                    // (Its stretch grows to keep the key in it.)
                    if did {
                        clip.layers[l].spans[si].start = min(clip.layers[l].spans[si].start, to)
                        clip.layers[l].spans[si].end = max(clip.layers[l].spans[si].end, to)
                    }
                }
            }
            if did { var k = key; k.time = to; moved.insert(k) } else { skipped += 1 }
        }
        desk.selected = moved
        if let c = desk.chosenKey, let m = moved.first(where: { $0.channel == c.channel && $0.kind == c.kind && abs($0.time - (c.time + by)) < 2 * half }) { desk.chosenKey = m }
        desk.status = String(format: "Moved %d key%@ by %+.0f frames", moved.count, moved.count == 1 ? "" : "s", by / clip.frameLength)
            + (skipped > 0 ? " (\(skipped) kept: a key's already there)" : "")
        if racket { refit(desk, clip, host) }
    }

    /// Deletes the keys chosen (the AI's stay).
    static func delete(_ desk: AnimateDesk, _ clip: Clip, host: AnimateHost) {
        let keys = desk.selected.filter { !$0.kind.fixed }
        guard !keys.isEmpty else { desk.status = "Choose keys first (click, Shift-drag a box, ⌘A)"; return }
        let half = AnimateLook.half(clip)
        var racket = false
        for key in keys {
            switch key.kind {
            case .drawn, .drawnOff:
                if let t = clip.racketDrafts.keys.first(where: { near($0, key.time) }) { clip.racketDrafts.removeValue(forKey: t); racket = true }
                clip.racket2DFollow.removeAll { abs($0 - key.time) < half }
            case .drawnHidden:
                if let t = clip.racketDraftsHidden.keys.first(where: { near($0, key.time) }) { clip.racketDraftsHidden.removeValue(forKey: t) }
            case .set3D:
                if let t = clip.racket3DSet.keys.first(where: { near($0, key.time) }) { clip.racket3DSet.removeValue(forKey: t); racket = true }
            case .body, .made:
                guard case .body(let group) = key.channel else { continue }
                for l in clip.layers.indices where (clip.layers[l].name == Clip.madeLayer) == (key.kind == .made) {
                    for name in clip.layers[l].joints.keys where AnimateBodyGroup.of(name) == group { clip.layers[l].joints[name]!.removeAll { near($0.time, key.time) } }
                    clip.layers[l].joints = clip.layers[l].joints.filter { !$0.value.isEmpty }
                    if group == .fingers {
                        for name in clip.layers[l].fingers.keys { clip.layers[l].fingers[name]!.removeAll { near($0.time, key.time) } }
                        clip.layers[l].fingers = clip.layers[l].fingers.filter { !$0.value.isEmpty }
                    }
                    for si in clip.layers[l].spans.indices {
                        for name in clip.layers[l].spans[si].joints.keys where AnimateBodyGroup.of(name) == group {
                            clip.layers[l].spans[si].joints[name]!.removeAll { near($0.time, key.time) }
                        }
                        clip.layers[l].spans[si].joints = clip.layers[l].spans[si].joints.filter { !$0.value.isEmpty }
                    }
                }
            case .seen, .check: break
            }
        }
        desk.status = "Deleted \(keys.count) key\(keys.count == 1 ? "" : "s")"
        desk.selected = []
        desk.chosenKey = nil
        if racket { refit(desk, clip, host) }
    }

    /// A key on the row chosen at `t`, holding what's there now: the racket's 3D (set in 3D, ◆), or
    /// the body's turns by hand for the joints of that group that have any (in your first layer).
    static func insert(_ desk: AnimateDesk, _ clip: Clip, at t: Double, host: AnimateHost) {
        let half = AnimateLook.half(clip)
        // A turn shown but not keyed (Auto key off): keyed.
        if let preview = desk.preview, abs(preview.time - t) < half {
            pose(desk, clip, joint: preview.joint, base: preview.turn, delta: .zero, at: preview.time)
            desk.preview = nil
            return
        }
        switch desk.chosen {
        case .racket3D?, .fitted?:
            guard let pose = clip.racket3D?.pose(at: t, half: half) else { desk.status = "No 3D racket here: Finish 3D first"; return }
            clip.racket3DSet = clip.racket3DSet.filter { abs($0.key - pose.time) >= half }
            clip.racket3DSet[pose.time] = pose
            desk.selected = [AnimateKey(kind: .set3D, time: pose.time, channel: .racket3D)]
            desk.status = String(format: "Set in 3D at %.3f s, as it is now", pose.time)
        case .body(let group)?:
            guard let l = clip.layers.firstIndex(where: { $0.name != Clip.madeLayer && $0.on }) else {
                desk.status = "No layer of your own yet: turn a joint in Fix mode first"
                return
            }
            let at = snap(clip, t), edits = clip.edits(at: at)
            var n = 0
            for name in clip.layers[l].joints.keys where AnimateBodyGroup.of(name) == group {
                clip.layers[l].joints[name]!.removeAll { abs($0.time - at) < half }
                clip.layers[l].joints[name]!.append(TurnKey(time: at, turn: edits[name] ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)))
                clip.layers[l].joints[name]!.sort { $0.time < $1.time }
                n += 1
            }
            if n == 0 { desk.status = "No \(group.rawValue.lowercased()) joints turned in “\(clip.layers[l].name)” yet: turn one in Fix mode first"; return }
            desk.selected = [AnimateKey(kind: .body, time: at, channel: .body(group))]
            desk.status = "Key at f \(Int((at / clip.frameLength).rounded())) for \(n) joint\(n == 1 ? "" : "s") (\(group.rawValue))"
        case .racket2D?:
            desk.status = "2D keys are drawn on the video in Fix mode"
        default:
            // No row chosen: the keying set.
            let chosen = desk.chosen
            var said: [String] = []
            if desk.keyRacket, clip.racket3D != nil {
                desk.chosen = .racket3D
                insert(desk, clip, at: t, host: host)
                said.append(desk.status)
            }
            for group in AnimateBodyGroup.allCases where desk.keyGroups.contains(group) {
                desk.chosen = .body(group)
                insert(desk, clip, at: t, host: host)
                said.append(desk.status)
            }
            desk.chosen = chosen
            desk.status = said.isEmpty ? "Nothing to key: choose a row, or what I keys (Keying)" : said.joined(separator: " · ")
        }
    }

    /// A point of a curve on the graph set: that frame set in 3D with only that value changed.
    static func setCurve(_ desk: AnimateDesk, _ clip: Clip, _ curve: AnimateCurve, at t: Double, to v: Double, host: AnimateHost) {
        guard curve.editable, let pose = clip.racket3D?.pose(at: t, half: AnimateLook.half(clip)) else { return }
        let half = AnimateLook.half(clip)
        let set = curve.applying(v, to: clip.racket3DSet.first { abs($0.key - pose.time) < half }?.value ?? pose)
        clip.racket3DSet = clip.racket3DSet.filter { abs($0.key - pose.time) >= half }
        clip.racket3DSet[pose.time] = set
        desk.status = String(format: "%@ set to %.1f at f %d (set in 3D)", curve.rawValue, v, Int((pose.time / clip.frameLength).rounded()))
        refit(desk, clip, host, always: true)
    }

    /// How the racket passes through the key at `t`.
    static func setEase(_ desk: AnimateDesk, _ clip: Clip, _ ease: AnimateEase, at t: Double, host: AnimateHost) {
        let half = AnimateLook.half(clip)
        clip.animate.ease = clip.animate.ease.filter { abs($0.key - t) >= half }
        if ease != .smooth { clip.animate.ease[t] = ease }
        desk.status = "Key at f \(Int((t / clip.frameLength).rounded())): \(ease.rawValue.lowercased())"
        refit(desk, clip, host, always: true)
    }

    /// The moment of contact (nil: the fastest frame).
    static func setContact(_ desk: AnimateDesk, _ clip: Clip, _ t: Double?, host: AnimateHost) {
        clip.animate.contact = t.map { snap(clip, $0) }
        desk.status = t.map { String(format: "Contact at %.3f s", $0) } ?? "Contact: the fastest frame"
        refit(desk, clip, host, always: true)
    }

    /// A phase moved by hand (contact: the contact itself).
    static func setPhase(_ desk: AnimateDesk, _ clip: Clip, _ phase: AnimatePhase, to t: Double) {
        if phase == .contact { clip.animate.contact = snap(clip, t) } else { clip.animate.phases[phase.rawValue] = snap(clip, t) }
    }

    /// Your own layer for turns by hand: the first that's on (not Make 3D's), else one made.
    static func ownLayer(_ clip: Clip) -> Int {
        if let l = clip.layers.firstIndex(where: { $0.name != Clip.madeLayer && $0.on }) { return l }
        clip.layers.append(EditLayer(name: "Animate"))
        return clip.layers.count - 1
    }

    /// Posing: `joint` turned by `delta` (degrees about its own x, y, z) from `base`, keyed at `t`.
    static func pose(_ desk: AnimateDesk, _ clip: Clip, joint: String, base: simd_quatf, delta: SIMD3<Double>, at t: Double) {
        let at = snap(clip, t), half = AnimateLook.half(clip)
        let turn = turned(base, by: delta)
        let l = ownLayer(clip)
        var keys = clip.layers[l].joints[joint] ?? []
        keys.removeAll { abs($0.time - at) < half }
        keys.append(TurnKey(time: at, turn: turn))
        keys.sort { $0.time < $1.time }
        clip.layers[l].joints[joint] = keys
        desk.status = String(format: "%@ keyed at f %d (%+.0f°, %+.0f°, %+.0f°)", joint, Int((at / clip.frameLength).rounded()), delta.x, delta.y, delta.z)
    }

    /// `base` turned by `delta` (degrees about its own x, y, z).
    static func turned(_ base: simd_quatf, by delta: SIMD3<Double>) -> simd_quatf {
        let r = Float.pi / 180
        return base * simd_quatf(angle: Float(delta.x) * r, axis: SIMD3(1, 0, 0)) * simd_quatf(angle: Float(delta.y) * r, axis: SIMD3(0, 1, 0))
            * simd_quatf(angle: Float(delta.z) * r, axis: SIMD3(0, 0, 1))
    }

    /// A turn mirrored left to right (the character's joints mirror as (x, -y, -z)).
    static func mirrored(_ q: simd_quatf) -> simd_quatf { simd_quatf(ix: q.imag.x, iy: -q.imag.y, iz: -q.imag.z, r: q.real) }

    /// The other side's joint (`LeftArm` ↔ `RightArm`); the spine's own.
    static func partner(_ name: String) -> String {
        if name.hasPrefix("Left") { return "Right" + name.dropFirst(4) }
        if name.hasPrefix("Right") { return "Left" + name.dropFirst(5) }
        return name
    }

    /// Your turns at `t` mirrored, keyed there: each joint takes its partner's turn, mirrored.
    static func mirror(_ desk: AnimateDesk, _ clip: Clip, at t: Double) {
        let at = snap(clip, t), half = AnimateLook.half(clip)
        let l = ownLayer(clip)
        let names = Set(clip.layers[l].joints.keys).union(clip.layers[l].joints.keys.map(partner))
        let now = Dictionary(uniqueKeysWithValues: names.map { ($0, ownTurn(clip, $0, at: at)) })
        for name in names {
            var keys = clip.layers[l].joints[name] ?? []
            keys.removeAll { abs($0.time - at) < half }
            keys.append(TurnKey(time: at, turn: mirrored(now[partner(name)] ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1))))
            keys.sort { $0.time < $1.time }
            clip.layers[l].joints[name] = keys
        }
        desk.status = "Pose mirrored at f \(Int((at / clip.frameLength).rounded())) (\(names.count) joints)"
    }

    /// The turn `joint` has at `t` in your own layer (none: as the AI has it).
    static func ownTurn(_ clip: Clip, _ joint: String, at t: Double) -> simd_quatf {
        guard let l = clip.layers.firstIndex(where: { $0.name != Clip.madeLayer && $0.on }) else { return simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) }
        return [clip.layers[l]].edits(at: t)[joint] ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    }

    /// Takes `joint`'s key at `t` out of your layer.
    static func unpose(_ desk: AnimateDesk, _ clip: Clip, joint: String, at t: Double) {
        let half = AnimateLook.half(clip)
        for l in clip.layers.indices where clip.layers[l].name != Clip.madeLayer {
            clip.layers[l].joints[joint]?.removeAll { abs($0.time - t) < half }
            if clip.layers[l].joints[joint]?.isEmpty == true { clip.layers[l].joints[joint] = nil }
        }
        desk.status = "\(joint): key at this frame taken out"
    }

    /// Copies the pose at `t`: the keying set's joints (your turns) and the racket's 3D.
    static func copy(_ desk: AnimateDesk, _ clip: Clip, at t: Double) {
        let edits = clip.edits(at: t).filter { desk.keyGroups.contains(AnimateBodyGroup.of($0.key)) }
        let racket = desk.keyRacket ? clip.racket3D?.pose(at: t, half: AnimateLook.half(clip)) : nil
        desk.copied = AnimateCopy(edits: edits, racket: racket, from: t)
        desk.status = "Copied \(edits.count) joint\(edits.count == 1 ? "" : "s")\(racket == nil ? "" : " and the racket") at f \(Int((t / clip.frameLength).rounded()))"
    }

    /// Pastes the copied pose at `t`, as keys.
    static func paste(_ desk: AnimateDesk, _ clip: Clip, at t: Double, host: AnimateHost) {
        guard let copied = desk.copied else { desk.status = "Nothing copied yet (⌥⌘C)"; return }
        let at = snap(clip, t), half = AnimateLook.half(clip)
        if !copied.edits.isEmpty {
            let l = ownLayer(clip)
            for (joint, turn) in copied.edits {
                var keys = clip.layers[l].joints[joint] ?? []
                keys.removeAll { abs($0.time - at) < half }
                keys.append(TurnKey(time: at, turn: turn))
                keys.sort { $0.time < $1.time }
                clip.layers[l].joints[joint] = keys
            }
        }
        if var racket = copied.racket {
            racket.time = at
            clip.racket3DSet = clip.racket3DSet.filter { abs($0.key - at) >= half }
            clip.racket3DSet[at] = racket
        }
        desk.status = "Pasted at f \(Int((at / clip.frameLength).rounded()))"
        if copied.racket != nil { refit(desk, clip, host) }
    }

    private static func refit(_ desk: AnimateDesk, _ clip: Clip, _ host: AnimateHost, always: Bool) {
        guard always || desk.autoRefit, clip.racket3D != nil else { return }
        host.refit()
    }

    private static func refit(_ desk: AnimateDesk, _ clip: Clip, _ host: AnimateHost) {
        guard desk.autoRefit, clip.racket3D != nil else { return }
        host.refit()
    }
}

/// A key's mark: ● drawn on the video, ◆ set in 3D, ◆ body by hand, ◇ body made from 2D, · the AI's.
private struct AnimateKeyMark: View {
    let kind: AnimateKey.Kind
    let chosen: Bool

    var body: some View {
        ZStack {
            switch kind {
            case .drawn: Circle().fill(Color.yellow)
            case .drawnHidden: Circle().stroke(Color.yellow, lineWidth: 1.5)
            case .drawnOff: Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.yellow)
            case .set3D: Rectangle().fill(Theme.accent).rotationEffect(.degrees(45)).scaleEffect(0.75)
            case .body: Rectangle().fill(Color.cyan).rotationEffect(.degrees(45)).scaleEffect(0.75)
            case .made: Rectangle().stroke(Color.cyan, lineWidth: 1.5).rotationEffect(.degrees(45)).scaleEffect(0.7)
            case .seen: Circle().fill(Color.white.opacity(0.45)).scaleEffect(0.4)
            case .check: Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 8)).foregroundStyle(.red)
            }
            if chosen { Circle().stroke(Color.white, lineWidth: 1.5).scaleEffect(1.5) }
        }
        .frame(width: 10, height: 10)
    }
}
#endif
