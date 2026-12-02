import AreteMedia
import MotionCore
import MotionKit
import SwiftUI
import simd

/// The bodies in 3D (on trial), in place of the videos, as the layout chosen shows them: A | B, a stage
/// for each (side by side, or A above B), each with its clip in a corner; A or B, that one alone;
/// Overlay, one body standing in the other, the clips down the left. Looking round one stage looks
/// round all; they move with the same timeline.
struct StagePane: View {
    let comparison: Comparison

    @State private var camera = StageCamera.threeQuarter
    /// Both turned to face the front as their stretch starts, so clips filmed from different sides compare.
    @State private var faceSame = true
    /// Each body moves across the floor as it did in its video (roughly: from one camera); off, it
    /// stays on the spot, which compares shapes best.
    @State private var travels = true
    /// The videos the 3D was made from, shown beside or over the stage; off, the stage alone.
    @AppStorage("stageShowsVideo") private var showsVideo = true
    /// Which hand grips in each clip (holds the racket, the bat, the club): chosen by hand, since the
    /// tracking can't tell (on two serves the busier wrist was the tossing one).
    @State private var grips: [BodySide?] = [nil, nil]
    /// The clip being set by hand.
    @State private var adjusting: Int?
    /// What's being set by hand: the body (its fingers too), the racket, or how the racket looks.
    @State private var adjustTab = AdjustTab.body
    /// The point on the body being moved (its joint's whole name): dragging it turns the joint before it.
    @State private var bodyPoint: String?
    /// Whether what's in the panel can be changed: off, it's only looked at (joints chosen and shown,
    /// the timelines gone along), nothing set or deleted.
    @State private var editOn = false
    /// The stretch of the clip chosen to set the joints in (`JointSpan`), in the layer set into.
    @State private var spanID: UUID?
    /// A stretch being dragged out along the joints' timeline: from, to (the clip's seconds).
    @State private var spanDraft: (from: Double, to: Double)?
    /// A stretch's end being dragged in its close-up: where it was, and how long the close-up was, then.
    @State private var edgeFrom: (at: Double, length: Double)?
    /// The whole clip checked for the racket in the body: which clip, the frames where it goes in, how
    /// deep at worst (metres); while checking, how far through (0 to 1).
    @State private var intoBody: (clip: Int, times: [Double], worst: Float)?
    @State private var checking: Double?
    /// The handles over what's chosen (the racket, or a joint): arrows to move it, rings to turn it, or
    /// both; along the stage's axes, or its own.
    @AppStorage("stageShowsGizmo") private var showsGizmo = true
    @AppStorage("stageGizmoLocal") private var localAxes = false
    /// What was set when a drag on a handle began: the joints then, and the racket.
    @State private var gizmoFrom: (edits: JointEdits, placed: RacketPlacement?)?
    /// The joints shown on the body while setting it (dots, and the marks of what's set): all, or none.
    @AppStorage("stageShowsJoints") private var showsJoints = true
    /// Dragging the racket moves it by itself (else turns it in the hand); up and down only.
    @State private var movesRacket = false
    @AppStorage("stageRacketLiftOnly") private var liftOnly = true
    /// The racket being dragged: shown where it's put even if that's in the body, until let go.
    @State private var racketMoving = false
    /// Where a drag that moves the racket began: the point under the pointer, the move then, the flat
    /// it moves on, and where it was held.
    @State private var racketDrag: (point: SIMD3<Float>, lift: SIMD3<Float>, normal: SIMD3<Float>, butt: SIMD3<Float>)?
    /// A drag slides the view instead of turning round (a touch screen's Shift-drag).
    @State private var slides = false
    /// The videos float over the stage (dragged where wanted) instead of standing beside it.
    @AppStorage("stageVideoFloats") private var videoFloats = false
    /// Where each floating video has been dragged to, from its corner.
    /// Where each floating video's top left is on its stage (nil: the top right).
    @State private var videoOrigins: [CGPoint?] = [nil, nil]
    @State private var videoDragFrom: [CGSize?] = [nil, nil]
    /// Each floating video's width, how far it's zoomed in (1: the whole picture) and where it's slid to then.
    @State private var videoWidths: [CGFloat] = [240, 240]
    @State private var videoZooms: [CGFloat] = [1, 1]
    @State private var videoPans: [CGSize] = [.zero, .zero]
    @State private var videoSizeFrom: [CGFloat?] = [nil, nil]
    @State private var videoZoomFrom: [CGFloat?] = [nil, nil]
    @State private var videoPanFrom: [CGSize?] = [nil, nil]
    /// The dots on the joints while setting the body by hand: shown or not, their colour and size.
    @AppStorage("stageShowsDots") private var showsDots = true
    @AppStorage("stageDotColor") private var dotHex = "#33CCFF"
    @AppStorage("stageDotSize") private var dotSize = 9.0
    /// A joint set by hand: marked where it is now, and (on) where it was; the body as found, faint, behind.
    @AppStorage("stageEditedColor") private var editedHex = "#FF9F0A"
    @AppStorage("stageOriginalColor") private var originalHex = "#B0B0B0"
    @AppStorage("stageShowsOriginal") private var showsOriginal = true
    @AppStorage("stageShowsGhost") private var showsGhost = false

    private static let colors: [Color] = [Theme.accent, Color(red: 0.3, green: 0.85, blue: 1)]
    /// The clips the layout shows: A, B, or both.
    private var loaded: [(index: Int, clip: Clip)] {
        comparison.clips.enumerated().filter { item in
            item.element.isLoaded && (comparison.layout == .left ? item.offset == 0 : comparison.layout == .right ? item.offset == 1 : true)
        }.map { (index: $0.offset, clip: $0.element) }
    }
    /// One body standing in the other: the overlay's way.
    private var together: Bool { comparison.layout == .overlay }

    var body: some View {
        GeometryReader { outer in
            // While setting by hand, its panel: down the right side, or under the stage where it's narrow.
            let wide = outer.size.width >= 760
            let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                stages
                if adjustedBody != nil {
                    adjustPanel
                        .frame(width: wide ? 340 : nil, height: wide ? nil : outer.size.height * 0.45)
                }
            }
        }
        .background(Color.black)
        .onAppear(perform: track)
        .onChange(of: stretches) { _, _ in track() }
        // The hand that grips keeps its speed; the other arm is steadied more.
        .onChange(of: grips) { _, _ in steadyForGrips() }
        // A movement that says which hand holds the racket: that hand grips, with the racket, unchosen.
        .onChange(of: loaded.map { $0.clip.racketHand }, initial: true) { _, _ in
            for item in loaded where grips[item.index] == nil { grips[item.index] = item.clip.racketHand }
        }
        .onChange(of: loaded.map { $0.clip.motion?.state == .ready }) { _, _ in steadyForGrips() }
    }

    /// The stage or stages, with the videos and what's over them.
    private var stages: some View {
        GeometryReader { space in
            let items = loaded
            Group {
                if items.count > 1 && !together {
                    let layout = comparison.stacksPanes(wide: space.size.width >= space.size.height)
                        ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 1))
                    layout {
                        ForEach(items, id: \.index) { item in
                            stage([item])
                                // Its clip, small, floating over its stage: drag it where it's wanted.
                                .overlay {
                                    if showsVideo { GeometryReader { g in floating(item, in: g.size, slot: 0) } }
                                }
                        }
                    }
                    .overlay(alignment: .top) { controls.padding(10) }
                    .overlay(alignment: .bottomLeading) { readings.padding(.leading, 12).padding(.bottom, 150) }
                    .overlay { status }
                } else {
                    HStack(spacing: 1) {
                        // The videos themselves, small: what the 3D was made from.
                        if showsVideo && !videoFloats {
                            VStack(spacing: 1) {
                                ForEach(items, id: \.index) { item in
                                    video(item)
                                        .allowsHitTesting(false)
                                        // Pressed and held: it floats over the 3D, to be dragged anywhere.
                                        .overlay {
                                            Color.clear
                                                .contentShape(Rectangle())
                                                .onLongPressGesture(minimumDuration: 0.3) { float() }
                                                .help("Press and hold the video to float it over the 3D: then drag it anywhere, make it bigger or smaller by its corner, and zoom into it.")
                                        }
                                        .overlay(alignment: .topTrailing) {
                                            Button { float() } label: { Image(systemName: "pip.exit") }
                                                .buttonStyle(ChipStyle(active: false))
                                                .padding(6)
                                                .help("Float the video over the 3D, to drag it where you want it (or press and hold the video).")
                                        }
                                }
                            }
                            .frame(maxWidth: 260)
                        }
                        stage(items)
                            .overlay {
                                if showsVideo && videoFloats {
                                    GeometryReader { g in
                                        ForEach(Array(items.enumerated()), id: \.element.index) { slot, item in floating(item, in: g.size, slot: slot) }
                                    }
                                }
                            }
                            .overlay(alignment: .top) { controls.padding(10) }
                            .overlay(alignment: .bottomLeading) { readings.padding(.leading, 12).padding(.bottom, 150) }
                            .overlay { status }
                    }
                }
            }
        }
    }

    /// Each clip's body steadied for the hand chosen to grip (nil: the busier hand).
    private func steadyForGrips() {
        for item in loaded { item.clip.motion?.steady(gripping: grips[item.index]) }
    }

    /// Each clip's body found again from its video, not from what was found or loaded before.
    private func trackAgain() {
        #if os(macOS)
        for item in loaded {
            let clip = item.clip
            guard let url = clip.url else { continue }
            clip.motion?.cancel()
            clip.motion = MotionTrack(url: url, range: clip.trimStart...max(clip.trimStart + 0.01, clip.end),
                                      fps: Double(clip.engine.fps > 0 ? clip.engine.fps : 30),
                                      mirrored: clip.engine.mirroredHorizontally, fresh: true)
        }
        #endif
    }

    // MARK: Set by hand

    /// What's being set by hand.
    enum AdjustTab: Int { case body, racket, look }

    /// How close the camera comes for each: the whole body, the hand, the racket.
    private static func distance(_ tab: AdjustTab) -> Double {
        switch tab {
        case .body: 1.9
        case .racket: 1.3
        case .look: 1.0
        }
    }

    /// Into setting a clip by hand (the camera close), or out of it.
    private func adjust(_ index: Int) {
        if adjusting == index {
            adjusting = nil
            camera = StageCamera()
        } else {
            adjusting = index
            camera = StageCamera(yaw: camera.yaw, pitch: 0.3, distance: Self.distance(adjustTab), closeUp: true)
        }
    }

    private static let fingerNames: [(key: String, name: String)] = [
        ("Thumb", "Thumb"), ("Index", "First"), ("Middle", "Middle"), ("Ring", "Ring"), ("Pinky", "Little"),
    ]

    /// The clip being set by hand, its gripping hand (nil: none chosen) and its pose now.
    private var adjustedBody: (index: Int, clip: Clip, side: BodySide?, pose: Pose3D)? {
        guard let index = adjusting, let item = loaded.first(where: { $0.index == index }), let pose = pose(item.clip) else { return nil }
        return (index, item.clip, grips[index], pose)
    }

    /// The clip being set by hand with a racket in its gripping hand.
    private var adjusted: (index: Int, clip: Clip, side: BodySide, pose: Pose3D)? {
        guard let (index, clip, side, pose) = adjustedBody, let side else { return nil }
        return (index, clip, side, pose)
    }

    /// The moment a clip shows now (its player's), in its own seconds.
    private func now(_ clip: Clip) -> Double {
        let asked = clip.engine.currentTime
        let shown = clip.engine.player?.currentTime().seconds ?? asked
        return shown.isFinite ? shown : asked
    }

    /// How the gripping hand holds on at the time shown: the grip, its finger joints as set for the
    /// whole clip, then as the layers set them at this moment.
    private func held(_ clip: Clip) -> HandGrip {
        var hold = clip.hold
        hold.fingers = clip.layers.fingers(at: now(clip), base: clip.hold.fingers)
        return hold
    }

    /// Half a frame: a moment set within it is the one here.
    private static let near = 0.5 / 30

    /// The layer what's set goes into: made when there's none.
    @discardableResult private func layer(_ clip: Clip) -> Int {
        if clip.layers.isEmpty { clip.layers = [EditLayer(name: "Layer 1")] }
        clip.layer = min(max(0, clip.layer), clip.layers.count - 1)
        return clip.layer
    }

    /// The racket's moment set at the time shown (within half a frame) in the layer set into, if there is one.
    private func keyHere(_ clip: Clip) -> Int? {
        guard clip.layers.indices.contains(clip.layer) else { return nil }
        let t = now(clip)
        return clip.layers[clip.layer].racket.firstIndex { abs($0.time - t) < Self.near }
    }

    /// The racket as it is at the time shown: from the moments set by hand, else as the video or the
    /// grip has it.
    private func placement(_ clip: Clip, side: BodySide, pose: Pose3D) -> RacketPlacement? {
        let t = now(clip)
        if let placed = clip.layers.racket(at: t) { return placed }
        let hold = held(clip)
        guard let character = BodyCharacter.mannequin, let shown = character.racket(pose, side: side, hold: hold, edits: clip.edits(at: t)),
              let turn = character.racketTurn(pose, side: side, hold: hold, along: shown.along, face: shown.face, edits: clip.edits(at: t))
        else { return nil }
        return RacketPlacement(turn: turn, size: shown.size)
    }

    /// The racket set by hand at the time shown, in the layer set into: that moment changed, or a new one made.
    private func setRacket(_ clip: Clip, _ placed: RacketPlacement) {
        let at = layer(clip)
        if let here = keyHere(clip) {
            clip.layers[at].racket[here] = RacketKey(time: clip.layers[at].racket[here].time, turn: placed.turn, size: placed.size, lift: placed.lift)
        } else {
            clip.layers[at].racket.append(RacketKey(time: now(clip), turn: placed.turn, size: placed.size, lift: placed.lift))
            clip.layers[at].racket.sort { $0.time < $1.time }
        }
    }

    /// A joint's turn by hand at the time shown, all layers stacked, set in the stretch here (`spanHere`)
    /// of the layer set into.
    private func setJoint(_ clip: Clip, _ joint: String, total: simd_quatf) {
        let at = layer(clip), span = spanHere(clip)
        clip.layers = clip.layers.setting(joint, total: total, at: now(clip), in: at, span: span, near: Self.near)
    }

    /// The stretch chosen to set the joints in, in the layer set into: where it is there, and it.
    private func chosenSpan(_ clip: Clip) -> (layer: Int, index: Int, span: JointSpan)? {
        guard let spanID, clip.layers.indices.contains(clip.layer),
              let i = clip.layers[clip.layer].spans.firstIndex(where: { $0.id == spanID }) else { return nil }
        return (clip.layer, i, clip.layers[clip.layer].spans[i])
    }

    /// Whether the joints can be set now: Edit on, a stretch chosen, and the time shown in it.
    private func canSetJoints(_ clip: Clip) -> Bool {
        editOn && (chosenSpan(clip)?.span.contains(now(clip), near: Self.near) ?? false)
    }

    /// The stretch to set joints in at the time shown: the chosen one if the time's in it, else one of
    /// the layer's that has it, else a new one of this frame alone (eased in and out); it's chosen.
    private func spanHere(_ clip: Clip) -> UUID {
        let at = layer(clip), t = now(clip)
        if let c = chosenSpan(clip), c.span.contains(t, near: Self.near) { return c.span.id }
        if let s = clip.layers[at].spans.first(where: { $0.contains(t, near: Self.near) }) { spanID = s.id; return s.id }
        let s = JointSpan(start: t, end: t)
        clip.layers[at].spans.append(s)
        spanID = s.id
        return s.id
    }

    /// The frames a joint (or the gripping hand's finger joint) is set at in a stretch.
    private func keyTimes(_ span: JointSpan, _ joint: String, side: BodySide?) -> [Double] {
        if let finger = fingerName(joint, side: side) { return span.fingers[finger]?.map(\.time) ?? [] }
        return span.joints[joint]?.map(\.time) ?? []
    }

    /// The finger joint (`Index2`) of the gripping hand a joint is, if it is one (its moments are the
    /// layer's `fingers`).
    private func fingerName(_ joint: String, side: BodySide?) -> String? {
        guard let side else { return nil }
        let prefix = (side == .left ? "Left" : "Right") + "Hand"
        return joint.hasPrefix(prefix) && joint.count > prefix.count ? String(joint.dropFirst(prefix.count)) : nil
    }

    /// Whether a joint is set at any frame of the chosen stretch.
    private func hasMoments(_ clip: Clip, _ joint: String, side: BodySide?) -> Bool {
        guard let c = chosenSpan(clip) else { return false }
        return !keyTimes(c.span, joint, side: side).isEmpty
    }

    /// Whether a joint is set at this frame (within half a frame) of the chosen stretch.
    private func hasMomentHere(_ clip: Clip, _ joint: String, side: BodySide?) -> Bool {
        guard let c = chosenSpan(clip) else { return false }
        let t = now(clip)
        return keyTimes(c.span, joint, side: side).contains { abs($0 - t) < Self.near }
    }

    /// A joint's frame here deleted (`here`), or all its frames, in the chosen stretch.
    private func deleteMoments(_ clip: Clip, _ joint: String, side: BodySide?, here: Bool) {
        guard let (at, i, _) = chosenSpan(clip) else { return }
        let t = now(clip)
        if let finger = fingerName(joint, side: side) {
            if here { clip.layers[at].spans[i].fingers[finger]?.removeAll { abs($0.time - t) < Self.near } } else { clip.layers[at].spans[i].fingers[finger] = nil }
            if clip.layers[at].spans[i].fingers[finger]?.isEmpty == true { clip.layers[at].spans[i].fingers[finger] = nil }
        } else {
            if here { clip.layers[at].spans[i].joints[joint]?.removeAll { abs($0.time - t) < Self.near } } else { clip.layers[at].spans[i].joints[joint] = nil }
            if clip.layers[at].spans[i].joints[joint]?.isEmpty == true { clip.layers[at].spans[i].joints[joint] = nil }
        }
    }

    /// The finger joint (`Index2`) a point on the gripping hand turns, if it's one: the fingers' bends
    /// go with the grip, so they never go into the handle.
    private func fingerJoint(turnedBy point: String, side: BodySide?) -> String? {
        guard let side, let joint = BodyCharacter.mannequin?.parent(of: point) else { return nil }
        let prefix = (side == .left ? "Left" : "Right") + "Hand"
        guard joint.hasPrefix(prefix), joint.count > prefix.count else { return nil }
        return String(joint.dropFirst(prefix.count))
    }

    /// A point on the body dragged to the line under the pointer: the joint before it turned (a finger
    /// of the gripping hand bent), at this moment, in the layer set into.
    private func drag(_ clip: Clip, point: String, side: BodySide?, pose: Pose3D, to ray: StageRay) {
        guard let character = BodyCharacter.mannequin, let joint = character.parent(of: point) else { return }
        let t = now(clip), edits = clip.edits(at: t)
        if let side, let finger = fingerJoint(turnedBy: point, side: side) {
            guard let total = character.aimFinger(pose, side: side, hold: held(clip), joint: finger, at: ray, edits: edits) else { return }
            setFinger(clip, finger, total: total)
        } else if let total = character.aimJoint(joint, end: point, pose, grip: side, hold: side == nil ? nil : held(clip), edits: edits, at: ray) {
            setJoint(clip, joint, total: total)
        }
    }

    /// A finger joint's bend at the time shown, the whole clip's and every layer's added up, set in the layer set into.
    private func setFinger(_ clip: Clip, _ finger: String, total: FingerBend) {
        let at = layer(clip)
        let span = spanHere(clip)
        clip.layers = clip.layers.setting(finger: finger, total: total, at: now(clip), in: at, span: span, base: clip.hold.fingers, near: Self.near)
    }

    /// What can be picked and dragged on the stage while a clip is set by hand: the body's points
    /// (fingers too) as dots, and the racket's head.
    private var editing: StageEditing? {
        guard let (index, clip, side, _) = adjustedBody, let character = BodyCharacter.mannequin else { return nil }
        // A joint chosen: only it (and the racket); none: every joint, to choose one.
        var pickable: [String] = adjustTab == .body ? (bodyPoint.map { [$0] } ?? character.draggableJoints) : []
        if side != nil { pickable.append(StageEditing.racket) }
        return StageEditing(
            figure: index == 0 ? "A" : "B",
            pickable: pickable,
            pick: { name in
                if name == StageEditing.racket {
                    if adjustTab != .look { adjustTab = .racket }
                } else {
                    choose(name)
                }
            },
            drag: { name, ray, ended in
                guard editOn else { return }
                guard let (_, _, side, pose) = adjustedBody, let character = BodyCharacter.mannequin else { return }
                let edits = clip.edits(at: now(clip))
                if name == StageEditing.racket {
                    guard let side, let placed = placement(clip, side: side, pose: pose) else { return }
                    racketMoving = !ended
                    if movesRacket {
                        // Moved by itself, on the flat facing the camera through where it's held (or up
                        // and down only): the hand stays.
                        guard let shown = character.racket(pose, side: side, hold: held(clip), placed: placed, edits: edits, clear: false) else { return }
                        let start = racketDrag ?? (point: ray.meeting(planeThrough: shown.butt, normal: -ray.direction) ?? shown.butt,
                                                    lift: placed.lift, normal: -ray.direction, butt: shown.butt)
                        racketDrag = start
                        guard let at = ray.meeting(planeThrough: start.butt, normal: start.normal) else { return }
                        var moved = at - start.point
                        if liftOnly { moved = SIMD3(0, moved.y, 0) }
                        var now = placed
                        now.lift = start.lift + moved
                        setRacket(clip, now)
                    } else if let now = character.aimRacket(pose, side: side, hold: held(clip), placed: placed, at: ray, edits: edits) {
                        setRacket(clip, now)
                    }
                    if ended { racketDrag = nil }
                } else if canSetJoints(clip) {
                    drag(clip, point: name, side: side, pose: pose, to: ray)
                }
            },
            dotColor: Self.color(dotHex), dotSize: CGFloat(dotSize), showsDots: showsJoints && (showsDots || bodyPoint != nil),
            edited: adjustTab == .body && showsJoints ? editedJoints(clip, side: side).compactMap { Self.pointOf[$0] } : [],
            editedColor: Self.color(editedHex), originalColor: Self.color(originalHex), showsOriginal: showsOriginal,
            gizmo: gizmo(clip, side: side), racketChosen: adjustTab == .racket, chosenColor: Self.color(editedHex))
    }

    /// The handles over what's chosen, while Edit is on: the racket (in the Racket tab) to move and
    /// turn about where it's held; a joint (chosen, in a stretch) to turn, everything beyond going with it.
    private func gizmo(_ clip: Clip, side: BodySide?) -> StageGizmo? {
        guard editOn, showsGizmo, let (_, _, _, pose) = adjustedBody, let character = BodyCharacter.mannequin else { return nil }
        let t = now(clip)
        if adjustTab == .racket, let side {
            let hold = held(clip)
            guard let placed = placement(clip, side: side, pose: pose),
                  let pivot = character.racketPivot(pose, side: side, hold: hold, placed: placed, edits: clip.edits(at: t), clear: !racketMoving)
            else { return nil }
            return StageGizmo(origin: pivot.grip, axes: localAxes ? [pivot.across, pivot.along, pivot.face] : [[1, 0, 0], [0, 1, 0], [0, 0, 1]],
                              moves: true, turns: true, scales: .uniform, size: 90) { change, ended in
                let from = gizmoFrom ?? (clip.edits(at: now(clip)), placement(clip, side: side, pose: pose))
                gizmoFrom = ended ? nil : from
                racketMoving = !ended
                guard var start = from.placed else { return }
                switch change {
                case .move(let by):
                    start.lift += by
                    setRacket(clip, start)
                case .turn(let axis, let by):
                    if let turned = character.racketTurned(start, pose, side: side, hold: held(clip), edits: from.edits, about: axis, by: by) {
                        setRacket(clip, turned)
                    }
                case .scale(_, let by):
                    start.size = min(1.6, max(0.5, (start.size * by * 100).rounded() / 100))
                    setRacket(clip, start)
                }
            }
        }
        if adjustTab == .body, let point = bodyPoint, let joint = character.parent(of: point), fingerJoint(turnedBy: point, side: side) == nil,
           canSetJoints(clip) {
            let hold = side == nil ? nil : held(clip), edits = clip.edits(at: t)
            guard let at = character.place(of: joint, pose, grip: side, hold: hold, edits: edits) else { return nil }
            var axes: [SIMD3<Float>] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
            if localAxes, let own = character.jointAxes(joint, end: point, pose, grip: side, hold: hold, edits: edits) {
                axes = [own.bend, own.twist, own.side]
            }
            return StageGizmo(origin: at, axes: axes, moves: false, turns: true, scales: .none, size: 70) { change, ended in
                let from = gizmoFrom ?? (clip.edits(at: now(clip)), nil)
                gizmoFrom = ended ? nil : from
                guard case .turn(let axis, let by) = change,
                      let total = character.turnJoint(joint, about: axis, pose, grip: side, hold: side == nil ? nil : held(clip), edits: from.edits, by: by)
                else { return }
                setJoint(clip, joint, total: total)
            }
        }
        return nil
    }

    /// The panel for the clip being set by hand, down the side of the stage: its layers, then the body
    /// (every joint, the fingers too), the racket, or how the racket looks.
    @ViewBuilder private var adjustPanel: some View {
        if let (index, clip, side, pose) = adjustedBody {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Clip \(index == 0 ? "A" : "B")").font(.headline)
                    Spacer()
                    Button { showsJoints.toggle() } label: { Image(systemName: showsJoints ? "circle.grid.cross" : "circle.grid.cross.fill") }
                        .buttonStyle(.borderless)
                        .keyboardShortcut("j", modifiers: [])
                        .help(showsJoints ? "Hide every joint's dot and mark on the body (J)." : "Show the joints' dots and marks on the body again (J).")
                    Toggle(isOn: $editOn) { Label("Edit", systemImage: editOn ? "pencil" : "pencil.slash") }
                        .toggleStyle(.button)
                        .tint(editOn ? Theme.accent : nil)
                        .controlSize(.small)
                        .help(editOn ? "Stop changing: what's set can still be looked at (joints chosen, the timelines gone along), but nothing is set or deleted."
                                     : "Change what's in this panel: the joints, the racket, its look and the layers. Off, it's only looked at.")
                    Button("Done") { adjust(index) }
                        .keyboardShortcut(.defaultAction)
                        .controlSize(.small)
                        .help("Stop setting by hand, and step back. What you set is kept in the project (apart from the movement found from the video) when it's saved.")
                }
                .padding(12)
                Picker("Set", selection: $adjustTab) {
                    Text("Body").tag(AdjustTab.body)
                    if side != nil {
                        Text("Racket").tag(AdjustTab.racket)
                        Text("Look").tag(AdjustTab.look)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 12)
                .help("Set the body's joints (the fingers too), the racket, or how the racket looks.")
                if adjustTab != .look { gizmoControls.padding(.horizontal, 12).padding(.top, 8) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if adjustTab != .look { layerControls(clip) }
                        switch adjustTab {
                        case .body: bodyControls(clip, side: side, pose: pose)
                        case .racket: if let side { racketControls(clip, side: side, pose: pose) }
                        case .look: lookControls(clip).disabled(!editOn)
                        }
                    }
                    .padding(12)
                }
            }
            .background(Color(white: 0.09))
            .foregroundStyle(.white)
            .onChange(of: adjustTab) { _, tab in camera.distance = Self.distance(tab) }
        }
    }

    /// The handle over what's chosen (the racket: slid, turned and sized; a joint: turned), shown or
    /// not (G); along the stage's axes or its own.
    private var gizmoControls: some View {
        HStack(spacing: 8) {
            Toggle(isOn: $showsGizmo) { Label("Handle", systemImage: "move.3d") }
                .toggleStyle(.button)
                .keyboardShortcut("g", modifiers: [])
                .help("The handle over what's chosen (G): drag a coloured arrow to slide it along that axis (red X, green Y, blue Z), a square to slide it over that plane, the white dot to slide it across the view; an arc to turn it about that axis; the white box to size it (the racket). Hold Shift to snap. Joints only turn.")
            Picker("Axes", selection: $localAxes) {
                Text("World").tag(false)
                Text("Own").tag(true)
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .help("The handle along the stage's axes (World: X across, Y up, Z towards the front), or the chosen thing's own (a joint: bend, along the part, side; the racket: across its face, along it, the way its strings face).")
            Spacer(minLength: 0)
        }
        .controlSize(.small)
        .disabled(!editOn)
    }

    // MARK: Layers

    /// The layers of what's set by hand: which one is set into, each on or off, and its moments along the clip.
    @ViewBuilder private func layerControls(_ clip: Clip) -> some View {
        let layers = clip.layers
        HStack(spacing: 6) {
            Menu {
                ForEach(Array(layers.enumerated()), id: \.element.id) { i, l in
                    Button { clip.layer = i } label: {
                        if i == clip.layer { Label(l.name, systemImage: "checkmark") } else { Text(l.name) }
                    }
                }
                Divider()
                Button("New layer") {
                    clip.layers.append(EditLayer(name: "Layer \(clip.layers.count + 1)"))
                    clip.layer = clip.layers.count - 1
                }
                Button("Duplicate layer") {
                    guard layers.indices.contains(clip.layer) else { return }
                    var copy = layers[clip.layer]
                    copy.id = UUID()
                    copy.name += " copy"
                    clip.layers.append(copy)
                    clip.layer = clip.layers.count - 1
                }
                .disabled(layers.isEmpty)
                Button("Delete layer", role: .destructive) {
                    guard clip.layers.indices.contains(clip.layer) else { return }
                    clip.layers.remove(at: clip.layer)
                    clip.layer = max(0, clip.layers.count - 1)
                }
                .disabled(layers.isEmpty)
            } label: {
                Label(layers.indices.contains(clip.layer) ? layers[clip.layer].name : "Layer 1", systemImage: "square.3.layers.3d")
            }
            .menuIndicator(.visible)
            .fixedSize()
            .disabled(!editOn)
            .help("The layer what you set goes into. Layers stack, each on top of the one before; make a new one to try something without losing what you had.")
            if layers.indices.contains(clip.layer) {
                Button { clip.layers[clip.layer].on.toggle() } label: {
                    Image(systemName: layers[clip.layer].on ? "eye" : "eye.slash")
                }
                .help(layers[clip.layer].on ? "Hide this layer, to see the body without what it sets." : "Show this layer again.")
                TextField("Name", text: Binding(get: { clip.layers.indices.contains(clip.layer) ? clip.layers[clip.layer].name : "" },
                                                set: { if clip.layers.indices.contains(clip.layer) { clip.layers[clip.layer].name = $0 } }))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 110)
                    .disabled(!editOn)
                    .help("The layer's name.")
            }
            Spacer(minLength: 0)
            Button { clip.layers = clip.layers.map { var l = $0; l.on = true; return l } } label: { Image(systemName: "square.stack.3d.up") }
                .disabled(clip.layers.allSatisfy(\.on))
                .help("Show every layer.")
        }
        .controlSize(.small)
    }

    /// The joints' timeline, the whole clip: each stretch set in this layer as a bar (the chosen one
    /// bright) with a tick at each frame set in it, what's set for the whole clip as grey ticks, the
    /// time shown as a line. Click (or drag along it, Edit off) to go to a frame, choosing the stretch
    /// it's in; with Edit on, drag along it to make a new stretch.
    private func jointTimeline(_ clip: Clip) -> some View {
        let start = clip.trimStart, end = max(clip.trimStart + 0.01, clip.end)
        let current = clip.layers.indices.contains(clip.layer) ? clip.layers[clip.layer] : nil
        let spans = current?.spans ?? []
        let whole = Array(Set(current?.joints.values.flatMap { $0.map(\.time) } ?? [])).sorted()
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Joints' timeline").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.2f s", now(clip))).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            GeometryReader { space in
                let w = space.size.width
                let x = { (t: Double) -> CGFloat in CGFloat((t - start) / (end - start)) * w }
                let time = { (x: CGFloat) -> Double in start + Double(min(max(0, x), w) / max(1, w)) * (end - start) }
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12)).frame(height: 4)
                    ForEach(whole, id: \.self) { t in
                        Rectangle().fill(Color.gray).frame(width: 2, height: 10).offset(x: x(t) - 1)
                    }
                    ForEach(spans) { span in
                        let chosen = span.id == spanID
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Theme.accent.opacity(chosen ? 0.7 : 0.3))
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(chosen ? Color.white : .clear, lineWidth: 1))
                            .frame(width: max(4, x(span.end) - x(span.start)), height: 16)
                            .offset(x: x(span.start) - (span.end - span.start < 1e-6 ? 2 : 0))
                        ForEach(span.times, id: \.self) { t in
                            Rectangle().fill(Color.white).frame(width: 2, height: 10).offset(x: x(t) - 1)
                        }
                    }
                    if let d = spanDraft {
                        Rectangle().fill(Color.white.opacity(0.2))
                            .overlay(Rectangle().stroke(Color.white, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                            .frame(width: max(2, abs(x(d.to) - x(d.from))), height: 18)
                            .offset(x: min(x(d.from), x(d.to)))
                    }
                    Rectangle().fill(Color.yellow).frame(width: 2, height: 22).offset(x: x(now(clip)) - 1)
                        .allowsHitTesting(false)
                }
                .frame(height: 24)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if editOn && (spanDraft != nil || abs(drag.translation.width) > 5) {
                            spanDraft = (time(drag.startLocation.x), time(drag.location.x))
                        } else if !editOn {
                            go(clip, to: time(drag.location.x), choosing: spans)
                        }
                    }
                    .onEnded { drag in
                        if let d = spanDraft {
                            spanDraft = nil
                            let from = min(d.from, d.to), to = max(d.from, d.to)
                            guard to - from >= clip.frameLength else { return }
                            let at = layer(clip)
                            let made = JointSpan(start: from, end: to)
                            clip.layers[at].spans.append(made)
                            spanID = made.id
                            Task { await clip.engine.seekToTime(from) }
                        } else {
                            go(clip, to: time(drag.location.x), choosing: spans)
                        }
                    })
            }
            .frame(height: 24)
            .help(editOn ? "The joints' timeline: click to go to a frame (in a stretch, it's chosen). Drag along it to make a new stretch, then set the joints at its start, its end and frames between."
                         : "The joints' timeline: each bar a stretch with joints set in it, a tick at each frame set. Click or drag along it to go to a frame; the joints set there are marked.")
        }
    }

    /// The clip to a frame, choosing the stretch it's in (none: none chosen).
    private func go(_ clip: Clip, to t: Double, choosing spans: [JointSpan]) {
        if let s = spans.last(where: { $0.contains(t, near: Self.near) }) { spanID = s.id } else { spanID = nil }
        Task { await clip.engine.seekToTime(t) }
    }

    /// Every stretch with joints set in this layer, in order: click one to choose it (its close-up
    /// opens) and go to its start.
    @ViewBuilder private func spanList(_ clip: Clip) -> some View {
        let spans = clip.layers.indices.contains(clip.layer) ? clip.layers[clip.layer].spans.sorted { $0.start < $1.start } : []
        if !spans.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("Stretches").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(Array(spans.enumerated()), id: \.element.id) { n, span in
                    let chosen = span.id == spanID
                    let count = span.joints.count + span.fingers.count
                    HStack(spacing: 6) {
                        Button {
                            spanID = span.id
                            Task { await clip.engine.seekToTime(span.start) }
                        } label: {
                            HStack(spacing: 6) {
                                Text("\(n + 1)").font(.caption.weight(.bold)).frame(width: 18, height: 18)
                                    .background(Theme.accent.opacity(chosen ? 0.9 : 0.35), in: RoundedRectangle(cornerRadius: 4))
                                Text(String(format: "%.2f – %.2f s", span.start, span.end)).monospacedDigit()
                                Spacer()
                                Text("\(count) joint\(count == 1 ? "" : "s"), \(span.times.count) frame\(span.times.count == 1 ? "" : "s")")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.caption)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(chosen ? Theme.accent.opacity(0.25) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Stretch \(n + 1): click to open it and go to its start.")
                        if editOn {
                            Button(role: .destructive) {
                                clip.layers[clip.layer].spans.removeAll { $0.id == span.id }
                                if chosen { spanID = nil }
                            } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                                .help("Delete stretch \(n + 1) and everything set in it.")
                        }
                    }
                }
            }
        }
    }

    /// A time as the clip's frame number.
    private func frameNumber(_ t: Double, _ clip: Clip) -> Int { Int((t / clip.frameLength).rounded()) }

    /// The chosen stretch, close up: the stretch and a little either side (following the time shown
    /// beyond it), a tick each frame, the frames set (the chosen joint's in its colour); click or drag to
    /// go along, frame by frame on past its ends; its ends dragged, or set to the frame; how it eases
    /// back to the video; deleted.
    @ViewBuilder private func spanEditor(_ clip: Clip, side: BodySide?) -> some View {
        if let (at, i, span) = chosenSpan(clip) {
            let t = now(clip), inside = span.contains(t, near: Self.near), frame = clip.frameLength
            let joint = bodyPoint.flatMap { BodyCharacter.mannequin?.parent(of: $0) }
            let mine = joint.map { keyTimes(span, $0, side: side) } ?? []
            // Its start at the left end, its end at the right (a stretch of one frame: a frame either side).
            let one = span.end - span.start < frame / 2
            let from = one ? span.start - frame : span.start, to = one ? span.end + frame : span.end
            let length = max(1e-6, to - from)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "timeline.selection").foregroundStyle(Theme.accent)
                    Text("Stretch").font(.callout.weight(.semibold))
                    Text("frame \(frameNumber(t, clip))").font(.caption).monospacedDigit().foregroundStyle(inside ? Color.secondary : Color.orange)
                    Spacer()
                    Button { spanID = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                        .help("Close the stretch (it stays as it's set).")
                }
                GeometryReader { space in
                    let w = space.size.width
                    let x = { (s: Double) -> CGFloat in CGFloat((s - from) / length) * w }
                    let time = { (x: CGFloat) -> Double in from + Double(min(max(0, x), w) / max(1, w)) * length }
                    let frames = Int((length / frame).rounded())
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.white.opacity(0.05)).frame(height: 30)
                        Rectangle().fill(Theme.accent.opacity(0.28))
                            .frame(width: max(2, x(span.end) - x(span.start)), height: 30)
                            .offset(x: x(span.start))
                        if frames > 0 && frames <= 240 {
                            ForEach(0...frames, id: \.self) { k in
                                let at = (from / frame).rounded(.up) * frame + Double(k) * frame
                                if at <= to {
                                    let tenth = frameNumber(at, clip) % 10 == 0
                                    Rectangle().fill(Color.white.opacity(tenth ? 0.4 : 0.16)).frame(width: 1, height: tenth ? 12 : 7)
                                        .offset(x: x(at), y: 11)
                                }
                            }
                        }
                        ForEach(span.times, id: \.self) { k in
                            let on = mine.contains { abs($0 - k) < 1e-6 }
                            Rectangle().fill(on ? Self.color(editedHex) : Color.white)
                                .frame(width: on ? 4 : 2, height: on ? 20 : 14)
                                .offset(x: x(k) - (on ? 2 : 1))
                        }
                        // The ends, to drag.
                        ForEach([true, false], id: \.self) { isStart in
                            let edge = isStart ? span.start : span.end
                            // (At the close-up's very ends, just inside them.)
                            Capsule().fill(Color.white)
                                .frame(width: 7, height: 30)
                                .overlay(Capsule().stroke(Theme.accent, lineWidth: 1.5))
                                .overlay(Image(systemName: isStart ? "chevron.compact.left" : "chevron.compact.right")
                                    .font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.accent))
                                .offset(x: min(w - 7, max(0, x(edge) - 3.5)))
                                .gesture(DragGesture(minimumDistance: 1)
                                    .onChanged { drag in
                                        guard editOn else { return }
                                        // From where the end was as the drag began: dragged past the close-up's
                                        // edge it goes on (the close-up then grows to it).
                                        let start = edgeFrom ?? (edge, length)
                                        edgeFrom = start
                                        let moved = Double(drag.translation.width / max(1, w)) * start.length
                                        let limit = (clip.trimStart, max(clip.trimStart + 0.01, clip.end))
                                        let snapped = (min(limit.1, max(limit.0, start.at + moved)) / frame).rounded() * frame
                                        if isStart { reshape(clip, at, i, start: min(snapped, span.end)) } else { reshape(clip, at, i, end: max(snapped, span.start)) }
                                        Task { await clip.engine.seekToTime(snapped) }
                                    }
                                    .onEnded { _ in edgeFrom = nil })
                                .help(isStart ? "The stretch's start: drag it either way, past this edge too, to start earlier (Edit on)."
                                              : "The stretch's end: drag it either way, past this edge too, to end later (Edit on).")
                        }
                        if t >= from - 1e-6 && t <= to + 1e-6 {
                            Rectangle().fill(Color.yellow).frame(width: 2, height: 36).offset(x: x(t) - 1)
                                .allowsHitTesting(false)
                        } else {
                            // Outside the stretch: at its edge, how many frames beyond.
                            let before = t < from
                            let count = Int((abs(t - (before ? from : to)) / frame).rounded())
                            Text(before ? "◀ \(count) f" : "\(count) f ▶")
                                .font(.caption2.weight(.bold)).monospacedDigit()
                                .padding(.horizontal, 4).padding(.vertical, 1)
                                .background(Color.yellow, in: Capsule())
                                .foregroundStyle(.black)
                                .fixedSize()
                                .offset(x: before ? 10 : w - 50)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(height: 36)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("closeUp")).onChanged { drag in
                        let snapped = (time(drag.location.x) / frame).rounded() * frame
                        Task { await clip.engine.seekToTime(snapped) }
                    })
                }
                .coordinateSpace(name: "closeUp")
                .frame(height: 36)
                .help("The stretch close up, from its start (left end) to its end (right end), a tick each frame (longer every tenth): white, a frame with joints set; \(joint == nil ? "" : "in colour, the chosen joint's; ")click or drag to go to a frame; drag the white ends to move them.")
                HStack(spacing: 6) {
                    Button { Task { await clip.engine.seekToTime(span.start) } } label: { Image(systemName: "backward.end") }
                        .help("To the stretch's first frame.")
                    Button { Task { await clip.engine.seekToTime(max(clip.trimStart, t - frame)) } } label: { Image(systemName: "chevron.left") }
                        .keyboardShortcut(.leftArrow, modifiers: [.option])
                        .help("One frame back (⌥←), past the stretch's start too.")
                    Button { Task { await clip.engine.seekToTime(min(clip.end, t + frame)) } } label: { Image(systemName: "chevron.right") }
                        .keyboardShortcut(.rightArrow, modifiers: [.option])
                        .help("One frame on (⌥→), past the stretch's end too.")
                    Button { Task { await clip.engine.seekToTime(span.end) } } label: { Image(systemName: "forward.end") }
                        .help("To the stretch's last frame.")
                    Spacer()
                    let set = span.times
                    Button { if let k = set.filter({ $0 < t - Self.near }).max() { Task { await clip.engine.seekToTime(k) } } } label: { Image(systemName: "arrowtriangle.left.fill") }
                        .disabled(!set.contains { $0 < t - Self.near })
                        .help("To the frame set before this one.")
                    Button { if let k = set.filter({ $0 > t + Self.near }).min() { Task { await clip.engine.seekToTime(k) } } } label: { Image(systemName: "arrowtriangle.right.fill") }
                        .disabled(!set.contains { $0 > t + Self.near })
                        .help("To the next frame set.")
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                // Its ends, to the frame.
                Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 4) {
                    ForEach([true, false], id: \.self) { isStart in
                        let edge = isStart ? span.start : span.end
                        GridRow {
                            Text(isStart ? "Start" : "End").frame(width: 34, alignment: .leading)
                            Text("frame \(frameNumber(edge, clip))").monospacedDigit()
                            Text(String(format: "%.3f s", edge)).monospacedDigit().foregroundStyle(.secondary)
                            HStack(spacing: 2) {
                                Button { nudgeEdge(clip, at, i, start: isStart, by: -frame) } label: { Image(systemName: "minus") }
                                    .help("\(isStart ? "Start" : "End") one frame earlier.")
                                Button { nudgeEdge(clip, at, i, start: isStart, by: frame) } label: { Image(systemName: "plus") }
                                    .help("\(isStart ? "Start" : "End") one frame later.")
                                Button(isStart ? "Here" : "Here") {
                                    if isStart { reshape(clip, at, i, start: min(t, span.end)) } else { reshape(clip, at, i, end: max(t, span.start)) }
                                }
                                .help(isStart ? "Start the stretch at the frame shown." : "End the stretch at the frame shown.")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                .font(.caption)
                .controlSize(.small)
                .disabled(!editOn)
                HStack(spacing: 6) {
                    Picker("Beyond its ends", selection: Binding(get: { span.fade }, set: { clip.layers[at].spans[i].fade = $0 })) {
                        Text("Cut back").tag(0.0)
                        Text("Ease back 0.1 s").tag(0.1)
                        Text("Ease back ¼ s").tag(0.25)
                    }
                    .labelsHidden()
                    .fixedSize()
                    .help("Beyond its ends: straight back to the video, or eased back to it over a little time.")
                    Spacer()
                    Button(role: .destructive) {
                        clip.layers[at].spans.remove(at: i)
                        spanID = nil
                    } label: { Image(systemName: "trash") }
                        .help("Delete the stretch and everything set in it.")
                }
                .controlSize(.small)
                .disabled(!editOn)
                if !inside {
                    Text("This frame is outside the stretch: joints can be set only in it (or move its ends here).")
                        .font(.caption).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(8)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    /// A stretch's start (or end) a frame earlier or later, kept in the clip and before (after) the other end.
    private func nudgeEdge(_ clip: Clip, _ at: Int, _ i: Int, start: Bool, by step: Double) {
        let span = clip.layers[at].spans[i]
        if start {
            reshape(clip, at, i, start: min(span.end, max(clip.trimStart, span.start + step)))
        } else {
            reshape(clip, at, i, end: max(span.start, min(clip.end, span.end + step)))
        }
    }

    /// A stretch's ends set again: the frames set beyond them let go.
    private func reshape(_ clip: Clip, _ at: Int, _ i: Int, start: Double? = nil, end: Double? = nil) {
        var span = clip.layers[at].spans[i]
        if let start { span.start = start }
        if let end { span.end = end }
        let keep = { (t: Double) in t >= span.start - Self.near && t <= span.end + Self.near }
        span.joints = span.joints.mapValues { $0.filter { keep($0.time) } }.filter { !$0.value.isEmpty }
        span.fingers = span.fingers.mapValues { $0.filter { keep($0.time) } }.filter { !$0.value.isEmpty }
        clip.layers[at].spans[i] = span
    }

    /// The racket's timeline, the whole clip: a tick at each moment set in this layer, the time shown as
    /// a line. Click or drag along it to go to a frame.
    private func racketTimeline(_ clip: Clip) -> some View {
        let start = clip.trimStart, end = max(clip.trimStart + 0.01, clip.end)
        let times = clip.layers.indices.contains(clip.layer) ? clip.layers[clip.layer].racket.map(\.time) : []
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Racket's timeline").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.2f s", now(clip))).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            GeometryReader { space in
                let w = space.size.width
                let x = { (t: Double) -> CGFloat in CGFloat((t - start) / (end - start)) * w }
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12)).frame(height: 4)
                    ForEach(times, id: \.self) { t in
                        RoundedRectangle(cornerRadius: 1).fill(Color.yellow).frame(width: 4, height: 14).offset(x: x(t) - 2)
                    }
                    Rectangle().fill(Theme.accent).frame(width: 2, height: 22).offset(x: x(now(clip)) - 1)
                }
                .frame(height: 24)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    let t = start + Double(min(max(0, drag.location.x), w) / max(1, w)) * (end - start)
                    // (Near a moment set: onto it.)
                    let snapped = times.first { abs(x($0) - drag.location.x) < 6 } ?? t
                    Task { await clip.engine.seekToTime(snapped) }
                })
            }
            .frame(height: 24)
            .help("The racket's moments in this layer (yellow): click or drag along it to go to a frame; near a moment, onto it. Between moments it swings smoothly; before the first and after the last it stays.")
        }
    }

    /// To the moment set before or after the one shown, in the layer set into.
    private func step(_ clip: Clip, forward: Bool) {
        let t = now(clip)
        guard clip.layers.indices.contains(clip.layer) else { return }
        let times = clip.layers[clip.layer].racket.map(\.time)
        let to = forward ? times.filter { $0 > t + Self.near }.min() : times.filter { $0 < t - Self.near }.max()
        if let to { Task { await clip.engine.seekToTime(to) } }
    }

    private func steps(_ clip: Clip) -> some View {
        let times = clip.layers.indices.contains(clip.layer) ? clip.layers[clip.layer].racket.map(\.time) : []
        let t = now(clip)
        return HStack(spacing: 4) {
            Button { step(clip, forward: false) } label: { Image(systemName: "chevron.left") }
                .disabled(!times.contains { $0 < t - Self.near })
                .help("Go to the racket's moment set before this one, in this layer.")
            Button { step(clip, forward: true) } label: { Image(systemName: "chevron.right") }
                .disabled(!times.contains { $0 > t + Self.near })
                .help("Go to the racket's next moment set, in this layer.")
        }
    }

    // MARK: Body

    /// A joint's name as said: where it is on the body (`RightForeArm` turns at the right elbow).
    private static func label(_ joint: String) -> String {
        var name = joint, side = ""
        if name.hasPrefix("Left") { side = "Left "; name.removeFirst(4) } else if name.hasPrefix("Right") { side = "Right "; name.removeFirst(5) }
        if name.hasPrefix("Hand"), name.count > 4, let digit = name.last.flatMap({ Int(String($0)) }) {
            let finger = String(name.dropFirst(4).dropLast())
            let fingers = ["Thumb": "thumb", "Index": "first finger", "Middle": "middle finger", "Ring": "ring finger", "Pinky": "little finger"]
            let parts = [1: "knuckle", 2: "middle joint", 3: "end joint"]
            let said = (fingers[finger] ?? finger) + ", " + (parts[digit] ?? "")
            return side.isEmpty ? said.prefix(1).uppercased() + said.dropFirst() : side + said
        }
        let words = ["Hips": "Hips (the whole body)", "Spine": "Lower back", "Spine1": "Middle of the back", "Spine2": "Chest",
                     "Neck": "Neck", "Head": "Head", "Shoulder": "shoulder blade", "Arm": "shoulder", "ForeArm": "elbow",
                     "Hand": "wrist", "UpLeg": "hip", "Leg": "knee", "Foot": "ankle"]
        let said = words[name] ?? name
        return side.isEmpty ? said : side + said
    }

    /// A joint in the tree: the joint that turns, the point dragged to turn it (the end of its part:
    /// the wrist for the elbow), and its name within its group.
    struct JointItem: Hashable {
        var joint: String
        var point: String
        var name: String
    }

    /// The joints that can be turned by hand, down the body: each group a chain from the body out
    /// (a hand: a row for each finger, from the knuckle to the end).
    private static let jointTree: [(name: String, icon: String, rows: [[JointItem]])] = {
        guard let character = BodyCharacter.mannequin else { return [] }
        let point = pointOf
        func item(_ joint: String, _ name: String) -> JointItem? { point[joint].map { JointItem(joint: joint, point: $0, name: name) } }
        func rows(_ list: [(String, String)]) -> [[JointItem]] { list.compactMap { item($0.0, $0.1) }.map { [$0] } }
        _ = character
        var tree: [(String, String, [[JointItem]])] = [
            ("Body and head", "figure.stand", rows([("Hips", "Hips (the whole body)"), ("Spine", "Lower back"), ("Spine1", "Middle of the back"),
                                                    ("Spine2", "Chest"), ("Neck", "Neck"), ("Head", "Head")])),
        ]
        for side in ["Right", "Left"] {
            tree.append(("\(side) arm", "figure.arms.open", rows([(side + "Shoulder", "Shoulder blade"), (side + "Arm", "Shoulder"),
                                                                    (side + "ForeArm", "Elbow"), (side + "Hand", "Wrist")])))
            let fingers = [("Thumb", "Thumb"), ("Index", "First"), ("Middle", "Middle"), ("Ring", "Ring"), ("Pinky", "Little")]
            tree.append(("\(side) hand", "hand.raised", fingers.map { f, name in
                (1...3).compactMap { item(side + "Hand" + f + "\($0)", name) }
            }.filter { !$0.isEmpty }))
        }
        for side in ["Right", "Left"] {
            tree.append(("\(side) leg", "figure.walk", rows([(side + "UpLeg", "Hip"), (side + "Leg", "Knee"), (side + "Foot", "Ankle")])))
        }
        return tree.map { (name: $0.0, icon: $0.1, rows: $0.2) }
    }()

    /// The point dragged to turn each joint: the end of its part (a joint with more than one part
    /// beyond it by its main one: the chest by the neck, the hips by the lower back, the wrist by the
    /// middle finger's knuckle).
    private static let pointOf: [String: String] = {
        guard let character = BodyCharacter.mannequin else { return [:] }
        var points: [String: String] = [:]
        for point in character.draggableJoints {
            guard let joint = character.parent(of: point) else { continue }
            let side = point.hasSuffix("Shoulder") || point.hasSuffix("UpLeg")
            if points[joint] == nil || !side && (points[joint]!.hasSuffix("Shoulder") || points[joint]!.hasSuffix("UpLeg")) { points[joint] = point }
        }
        return points
    }()

    /// The joints turned by hand at the time shown (by any layer that's on, or the fingers for the whole clip).
    private func editedJoints(_ clip: Clip, side: BodySide?) -> Set<String> {
        var out = Set(clip.edits(at: now(clip)).filter { abs($0.value.angle) > 0.005 }.keys)
        if let side {
            let prefix = (side == .left ? "Left" : "Right") + "Hand"
            for (finger, bend) in held(clip).fingers where !bend.isZero { out.insert(prefix + finger) }
        }
        return out
    }

    @State private var openGroups: Set<String> = ["Body and head", "Right arm"]

    @ViewBuilder private func bodyControls(_ clip: Clip, side: BodySide?, pose: Pose3D) -> some View {
        let character = BodyCharacter.mannequin
        let turned = bodyPoint.flatMap { character?.parent(of: $0) }
        let finger = bodyPoint.flatMap { fingerJoint(turnedBy: $0, side: side) }
        let edited = editedJoints(clip, side: side)
        let settable = canSetJoints(clip)
        jointTimeline(clip)
        spanList(clip)
        spanEditor(clip, side: side)
        if chosenSpan(clip) == nil {
            Text(editOn ? "Drag along the timeline to choose a stretch of the clip (or click one). Set the joints at its start, its end and any frames between: they're worked out smoothly from those, and nothing outside it changes."
                        : "Click the timeline to go to a frame: the joints set there are marked. Turn on Edit (top of the panel) to change them.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        Divider().padding(.vertical, 2)
        if let turned, let point = bodyPoint {
            HStack(spacing: 6) {
                if edited.contains(turned) {
                    Rectangle().fill(Self.color(editedHex)).frame(width: 8, height: 8).rotationEffect(.degrees(45))
                        .help("This joint is set by hand here.")
                }
                Text(Self.label(turned)).font(.callout.weight(.semibold))
                Button { bodyPoint = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .help("Choose another joint: every joint shows as a dot again (Esc).")
                Spacer()
            }
            Text(!editOn ? "Turn on Edit (top of the panel) to change this joint."
                 : chosenSpan(clip) == nil ? "Choose a stretch on the timeline first."
                 : !settable ? "Go to a frame in the stretch to set it."
                 : "Drag the white dot on the body: only this joint turns, and everything beyond it goes with it. Set at this frame of the stretch.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Group {
            if let finger, let side {
                let now = held(clip).fingers[finger] ?? FingerBend()
                let bend = Binding<Float>(get: { now.bend }, set: { setFinger(clip, finger, total: FingerBend(bend: $0.rounded(), spread: now.spread)) })
                let spread = Binding<Float>(get: { now.spread }, set: { setFinger(clip, finger, total: FingerBend(bend: now.bend, spread: $0.rounded())) })
                HStack {
                    Text("Bend").frame(width: 50, alignment: .leading)
                    Slider(value: bend, in: -60...60)
                        .help("Close the joint towards the palm (right) or open it (left), on top of how the grip closes it. It stops at the handle.")
                    Text("\(Int(bend.wrappedValue))°").monospacedDigit().frame(width: 40, alignment: .trailing)
                }
                HStack {
                    Text("Spread").frame(width: 50, alignment: .leading)
                    Slider(value: spread, in: -30...30)
                        .help("Turn the joint sideways: towards the thumb (right) or away from it (left).")
                    Text("\(Int(spread.wrappedValue))°").monospacedDigit().frame(width: 40, alignment: .trailing)
                }
                Text("The \(side == .left ? "left" : "right") hand holds the racket: its fingers never go into the handle.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach([("Bend", BodyCharacter.TurnWay.bend, "forwards or back"), ("Side", .side, "to one side or the other"),
                         ("Twist", .twist, "about the part's own length")], id: \.0) { name, way, said in
                    HStack(spacing: 4) {
                        Text(name).frame(width: 50, alignment: .leading)
                        ForEach([-10, -2, 2, 10], id: \.self) { degrees in
                            Button("\(degrees > 0 ? "+" : "")\(degrees)°") {
                                guard let character, let total = character.turnJoint(turned, end: point, way, pose, grip: side,
                                                                                  hold: side == nil ? nil : held(clip), edits: clip.edits(at: now(clip)),
                                                                                  by: Float(degrees)) else { return }
                                setJoint(clip, turned, total: total)
                            }
                            .help("Turn the \(Self.label(turned).lowercased()) \(abs(degrees))° \(said).")
                        }
                    }
                    .controlSize(.small)
                }
            }
            HStack {
                Button { deleteMoments(clip, turned, side: side, here: true) } label: { Label("Delete here", systemImage: "trash") }
                    .disabled(!hasMomentHere(clip, turned, side: side))
                    .help("Delete what's set on this joint at this frame of the stretch: it's worked out from the frames set either side.")
                Button { deleteMoments(clip, turned, side: side, here: false) } label: { Label("Delete all", systemImage: "trash.slash") }
                    .disabled(!hasMoments(clip, turned, side: side))
                    .help("Delete every frame set on this joint in the stretch: through it, it's as the video (or the grip) has it.")
                Spacer()
                Button("Whole body") {
                    guard let (at, i, _) = chosenSpan(clip) else { return }
                    clip.layers[at].spans[i].joints = [:]
                    clip.layers[at].spans[i].fingers = [:]
                }
                .disabled(chosenSpan(clip)?.span.isEmpty ?? true)
                .help("Delete every joint and finger set in the stretch: through it, the body's as the video and the grip have it.")
            }
            .controlSize(.small)
            }
            .disabled(!settable)
        } else {
            Text("Choose a joint below, or \(Self.touch ? "tap" : "click") its dot on the body. Then only that joint shows, and you drag it to turn it.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        Divider().padding(.vertical, 2)
        jointTree(clip, side: side, edited: edited)
        if let current = clip.layers.indices.contains(clip.layer) ? clip.layers[clip.layer] : nil,
           !current.joints.isEmpty || !current.fingers.isEmpty {
            HStack {
                Text("Set for the whole clip before stretches: \(current.joints.count + current.fingers.count) joints.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Delete") {
                    clip.layers[clip.layer].joints = [:]
                    clip.layers[clip.layer].fingers = [:]
                }
                .controlSize(.small)
                .disabled(!editOn)
                .help("Delete the joints set for the whole clip in this layer (as it was before stretches), leaving the stretches.")
            }
        }
        if editOn {
            Text("A filled diamond: set at this frame. An outline: set at other frames of the stretch. The trash on a row deletes it.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        Divider().padding(.vertical, 2)
        markControls
    }

    /// Every joint that can be turned, in groups down the body: the one chosen highlighted, those set
    /// by hand here marked with a diamond (and counted on their group).
    private func jointTree(_ clip: Clip, side: BodySide?, edited: Set<String>) -> some View {
        let chosen = bodyPoint.flatMap { BodyCharacter.mannequin?.parent(of: $0) }
        let mark = Self.color(editedHex)
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Self.jointTree, id: \.name) { group in
                let count = group.rows.flatMap { $0 }.filter { edited.contains($0.joint) }.count
                let holdsRacket = side.map { group.name == ($0 == .left ? "Left hand" : "Right hand") } ?? false
                DisclosureGroup(isExpanded: Binding(get: { openGroups.contains(group.name) },
                                                    set: { if $0 { openGroups.insert(group.name) } else { openGroups.remove(group.name) } })) {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(group.rows, id: \.self) { row in
                            if row.count == 1, let item = row.first {
                                jointRow(clip, item, side: side, chosen: chosen == item.joint, edited: edited.contains(item.joint), mark: mark)
                            } else if let first = row.first {
                                // A finger: its knuckle, middle and end joints side by side.
                                HStack(spacing: 4) {
                                    Text(first.name).frame(width: 52, alignment: .leading).foregroundStyle(.secondary)
                                    ForEach(Array(row.enumerated()), id: \.element) { k, item in
                                        let on = chosen == item.joint
                                        Button { choose(item.point) } label: {
                                            HStack(spacing: 3) {
                                                Text(["Knuckle", "Middle", "End"][min(2, k)])
                                                if edited.contains(item.joint) {
                                                    Rectangle().fill(mark).frame(width: 6, height: 6).rotationEffect(.degrees(45))
                                                } else if hasMoments(clip, item.joint, side: side) {
                                                    Rectangle().stroke(mark, lineWidth: 1).frame(width: 5, height: 5).rotationEffect(.degrees(45))
                                                }
                                            }
                                            .font(.caption)
                                            .padding(.horizontal, 6).padding(.vertical, 3)
                                            .frame(maxWidth: .infinity)
                                            .background(on ? Theme.accent.opacity(0.45) : Color.white.opacity(0.07), in: Capsule())
                                            .contentShape(Capsule())
                                        }
                                        .buttonStyle(.plain)
                                        .contextMenu { deleteItems(clip, item.joint, side: side) }
                                        .help("The \(Self.label(item.joint).lowercased())\(edited.contains(item.joint) ? ": set by hand here" : "").\(editOn && hasMoments(clip, item.joint, side: side) ? " Right-click (or press and hold) to delete what's set." : "")")
                                    }
                                }
                                .padding(.leading, 14)
                            }
                        }
                    }
                    .padding(.top, 2)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: group.icon).frame(width: 18).foregroundStyle(.secondary)
                        Text(group.name).font(.callout.weight(.semibold))
                        if holdsRacket { Image(systemName: "tennis.racket").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        if count > 0 {
                            Text("\(count) set").font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(mark.opacity(0.85), in: Capsule())
                                .foregroundStyle(.black)
                                .help("\(count) joint\(count == 1 ? "" : "s") here set by hand at this moment.")
                        }
                    }
                }
            }
        }
        .font(.callout)
    }

    /// One joint of a chain: a line down the left joins it to the joints before and after it.
    private func jointRow(_ clip: Clip, _ item: JointItem, side: BodySide?, chosen: Bool, edited: Bool, mark: Color) -> some View {
        let has = hasMoments(clip, item.joint, side: side)
        return HStack(spacing: 4) {
            Button { choose(item.point) } label: {
                HStack(spacing: 8) {
                    Rectangle().fill(Color.white.opacity(0.18)).frame(width: 1.5)
                    Circle().fill(chosen ? Color.white : Color.white.opacity(0.35)).frame(width: 6, height: 6)
                    Text(item.name)
                    Spacer()
                    if edited {
                        Rectangle().fill(mark).frame(width: 7, height: 7).rotationEffect(.degrees(45))
                    } else if has {
                        Rectangle().stroke(mark, lineWidth: 1.2).frame(width: 6, height: 6).rotationEffect(.degrees(45))
                    }
                }
                .padding(.leading, 12).padding(.trailing, 6)
                .frame(height: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Choose the \(item.name.lowercased())\(editOn ? ", then drag its white dot on the body" : "")\(edited ? ". Set by hand at this frame (the filled diamond)." : has ? ". Set by hand at other frames (the outline)." : ".")")
            if editOn && has {
                Menu { deleteItems(clip, item.joint, side: side) } label: { Image(systemName: "trash") }
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .padding(.trailing, 6)
                    .help("Delete what's set on the \(item.name.lowercased()): its moment at this frame, or all its moments in this layer.")
            }
        }
        .background(chosen ? Theme.accent.opacity(0.4) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .contextMenu { deleteItems(clip, item.joint, side: side) }
    }

    /// Deleting what's set on a joint: its moment at this frame, or all its moments in this layer.
    @ViewBuilder private func deleteItems(_ clip: Clip, _ joint: String, side: BodySide?) -> some View {
        Button("Delete the moment at this frame", role: .destructive) { deleteMoments(clip, joint, side: side, here: true) }
            .disabled(!editOn || !hasMomentHere(clip, joint, side: side))
        Button("Delete all its moments in this layer", role: .destructive) { deleteMoments(clip, joint, side: side, here: false) }
            .disabled(!editOn || !hasMoments(clip, joint, side: side))
    }

    /// A joint chosen to set: only it shows on the body, and its group opens.
    private func choose(_ point: String) {
        bodyPoint = point
        if let joint = BodyCharacter.mannequin?.parent(of: point),
           let group = Self.jointTree.first(where: { $0.rows.flatMap { $0 }.contains { $0.joint == joint } }) {
            openGroups.insert(group.name)
        }
    }

    /// What shows on the body while setting it: the dots, where a joint set by hand is now and where it
    /// was, the body as it was found; their colours and size.
    private var markControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Show").font(.callout.weight(.semibold))
            HStack {
                Toggle("Dots", isOn: $showsDots)
                    .help("With no joint chosen, a dot on every joint you can choose.")
                Spacer()
                ColorPicker("", selection: hexColor($dotHex), supportsOpacity: false).labelsHidden()
                    .help("The dots' colour (the chosen one is white).")
            }
            HStack {
                Toggle("Set by hand", isOn: .constant(true)).disabled(true)
                    .help("A joint set by hand is marked with a diamond where it is now.")
                Spacer()
                ColorPicker("", selection: hexColor($editedHex), supportsOpacity: false).labelsHidden()
                    .help("The colour of a joint set by hand, where it is now.")
            }
            HStack {
                Toggle("Where it was", isOn: $showsOriginal)
                    .help("A ring where each joint set by hand was, joined to where it is now by a dotted line.")
                Spacer()
                ColorPicker("", selection: hexColor($originalHex), supportsOpacity: false).labelsHidden()
                    .help("The colour of where a joint was.")
            }
            Toggle("The body as found", isOn: $showsGhost)
                .help("The body as found in the video, faint, behind the one set by hand: to see all that's changed at once.")
            HStack {
                Text("Size")
                Slider(value: $dotSize, in: 5...20)
                    .help("How big the dots and marks are.")
            }
        }
        .controlSize(.small)
    }

    /// A touch screen: tap, not click.
    private static var touch: Bool {
        #if os(iOS)
        true
        #else
        false
        #endif
    }

    // MARK: Racket

    @ViewBuilder private func racketControls(_ clip: Clip, side: BodySide, pose: Pose3D) -> some View {
        racketTimeline(clip)
        Group { racketSetControls(clip, side: side, pose: pose) }
            .disabled(!editOn)
        Divider().padding(.vertical, 2)
        rulesControls(clip, side: side)
    }

    /// What holds on every frame of the clip, whatever's set: checked, and the hand brought to the
    /// racket wherever it was moved by itself.
    @ViewBuilder private func rulesControls(_ clip: Clip, side: BodySide) -> some View {
        let index = comparison.clips.firstIndex { $0 === clip } ?? 0
        let moved = clip.layers.indices.contains(clip.layer) ? clip.layers[clip.layer].racket.filter { simd_length($0.offset) > 0.002 }.count : 0
        Text("All through the clip").font(.callout.weight(.semibold))
        VStack(alignment: .leading, spacing: 4) {
            Label("The racket never goes into the body: where it would, it's turned in the hand the least way out.", systemImage: "checkmark.shield")
            Label("The fingers close on the handle, never into it.", systemImage: "hand.raised")
        }
        .font(.caption)
        .fixedSize(horizontal: false, vertical: true)
        Text("These are worked out on every frame by themselves (not while you drag the racket).")
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        HStack {
            Button { checkClip(clip, index: index, side: side) } label: { Label("Check every frame", systemImage: "checklist") }
                .disabled(checking != nil)
                .help("Go through every frame of the clip and find any where the racket still goes into the body (where no turn in the hand gets it out).")
            if let checking { ProgressView(value: checking).frame(width: 90) }
        }
        .controlSize(.small)
        if let found = intoBody, found.clip == index, checking == nil {
            if found.times.isEmpty {
                Label("Clear on every frame.", systemImage: "checkmark.circle").font(.caption).foregroundStyle(.green)
            } else {
                HStack {
                    Label("Into the body on \(found.times.count) frame\(found.times.count == 1 ? "" : "s"), \(Int((found.worst * 100).rounded())) cm at most.",
                          systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                    Spacer()
                    Button("Next") {
                        let t = now(clip)
                        let to = found.times.first { $0 > t + Self.near } ?? found.times[0]
                        Task { await clip.engine.seekToTime(to) }
                    }
                    .controlSize(.small)
                    .help("Go to the next frame where the racket goes into the body: turn or move the racket there.")
                }
            }
        }
        Button { bringHandAllThrough(clip, side: side) } label: {
            Label("Bring the hand to the racket, all through", systemImage: "hand.point.up.left.and.text")
        }
        .controlSize(.small)
        .disabled(!editOn || moved == 0)
        .help(moved == 0 ? "Where you've moved the racket by itself (Move), this brings the hand to it on every frame. Nothing's moved in this layer."
              : "On every frame where the racket was moved by itself (\(moved) moment\(moved == 1 ? "" : "s") in this layer), the arm and wrist turn so the hand reaches it, and the fingers close on the handle. Set as a stretch over the whole clip.")
    }

    /// Every frame of the clip gone through for the racket in the body.
    private func checkClip(_ clip: Clip, index: Int, side: BodySide) {
        guard let character = BodyCharacter.mannequin, let motion = clip.motion?.motion else { return }
        let times = motion.times.filter { $0 >= clip.trimStart - 1e-6 && $0 <= clip.end + 1e-6 }
        checking = 0
        Task { @MainActor in
            var found: [Double] = [], worst: Float = 0
            for (k, t) in times.enumerated() {
                if let pose = pose(clip, at: t) {
                    var hold = clip.hold
                    hold.fingers = clip.layers.fingers(at: t, base: clip.hold.fingers)
                    // (Within the body's skin, not only within the margin kept from it.)
                    if let d = character.racketInBody(pose, side: side, hold: hold, placed: clip.layers.racket(at: t), edits: clip.edits(at: t)),
                       d - 0.012 > 0.002 {
                        found.append(t)
                        worst = max(worst, d - 0.012)
                    }
                }
                if k % 4 == 0 {
                    checking = Double(k) / Double(max(1, times.count))
                    try? await Task.sleep(for: .milliseconds(1))
                }
            }
            intoBody = (index, found, worst)
            checking = nil
        }
    }

    /// The hand brought to the racket at every moment it was moved by itself, in the layer set into:
    /// the arm's turns set in a stretch over the whole clip (worked out smoothly between), the racket's
    /// own move taken back by as much as the hand came.
    private func bringHandAllThrough(_ clip: Clip, side: BodySide) {
        guard let character = BodyCharacter.mannequin else { return }
        let at = layer(clip)
        let keys = clip.layers[at].racket.filter { simd_length($0.offset) > 0.002 }
        guard !keys.isEmpty else { return }
        let span = JointSpan(start: clip.trimStart, end: clip.end, fade: 0)
        clip.layers[at].spans.append(span)
        for key in keys {
            let t = key.time
            guard let pose = pose(clip, at: t), let placed = clip.layers.racket(at: t) else { continue }
            var hold = clip.hold
            hold.fingers = clip.layers.fingers(at: t, base: clip.hold.fingers)
            let before = clip.edits(at: t)
            guard let (edits, now) = character.handToRacket(pose, side: side, hold: hold, placed: placed, edits: before) else { continue }
            for (joint, turn) in edits where before[joint] != turn {
                clip.layers = clip.layers.setting(joint, total: turn, at: t, in: at, span: span.id, near: Self.near)
            }
            if let i = clip.layers[at].racket.firstIndex(where: { $0.time == key.time }) {
                clip.layers[at].racket[i] = RacketKey(time: key.time, turn: now.turn, size: now.size, lift: now.lift)
            }
        }
        if let i = clip.layers[at].spans.firstIndex(where: { $0.id == span.id }) {
            if clip.layers[at].spans[i].isEmpty { clip.layers[at].spans.remove(at: i) } else { spanID = span.id }
        }
    }

    @ViewBuilder private func racketSetControls(_ clip: Clip, side: BodySide, pose: Pose3D) -> some View {
        let here = keyHere(clip)
        HStack {
            Text("Hand on the handle").frame(alignment: .leading)
            Spacer()
            Button { clip.hold.chokedUp = max(-0.03, clip.hold.chokedUp - 0.005) } label: { Image(systemName: "arrow.down") }
                .disabled(clip.hold.chokedUp <= -0.03 + 1e-4)
                .help("The hand half a centimetre nearer the butt: less of the handle below it.")
            Text(String(format: "%+.1f cm", clip.hold.chokedUp * 100)).monospacedDigit().frame(width: 58)
            Button { clip.hold.chokedUp = min(0.06, clip.hold.chokedUp + 0.005) } label: { Image(systemName: "arrow.up") }
                .disabled(clip.hold.chokedUp >= 0.06 - 1e-4)
                .help("The hand half a centimetre further up the handle (choked up): more of the handle below it.")
            Button("0") { clip.hold.chokedUp = 0 }
                .disabled(clip.hold.chokedUp == 0)
                .help("The hand where it usually is: the butt against the heel of the hand.")
        }
        .controlSize(.small)
        .help("Where the hand holds the handle, all through the clip.")
        let keys = clip.layers.indices.contains(clip.layer) ? clip.layers[clip.layer].racket : []
        let placed = placement(clip, side: side, pose: pose)
        let size = Binding<Float>(get: { placed?.size ?? 1 },
                                  set: { value in
                                      if var p = placement(clip, side: side, pose: pose) { p.size = (value * 100).rounded() / 100; setRacket(clip, p) }
                                  })
        Picker("Drag", selection: $movesRacket) {
            Text("Turn in the hand").tag(false)
            Text("Move").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .help("Dragging the racket's head turns it in the hand, or moves the whole racket by itself (the hand stays; bring the hand to it after).")
        Text(keys.isEmpty ? "Drag the racket's head. Each moment you set is kept in this layer, and it swings smoothly between them."
             : "\(keys.count) moment\(keys.count == 1 ? "" : "s") in this layer\(here != nil ? ", one here" : ""). While you drag it can go into the body; let go and it's put out.")
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        HStack {
            Text("Move").frame(width: 50, alignment: .leading)
            Button { nudge(clip, side: side, pose: pose, by: SIMD3(0, 0.01, 0)) } label: { Image(systemName: "arrow.up") }
                .help("Move the racket up 1 cm by itself, the hand left where it is.")
            Button { nudge(clip, side: side, pose: pose, by: SIMD3(0, -0.01, 0)) } label: { Image(systemName: "arrow.down") }
                .help("Move the racket down 1 cm by itself, the hand left where it is.")
            Toggle("Up and down only", isOn: $liftOnly)
                .disabled(!movesRacket)
                .help("Dragging in Move only takes the racket up or down, not sideways.")
            Text(String(format: "%+.0f cm", (placed?.lift.y ?? 0) * 100)).monospacedDigit().frame(width: 50, alignment: .trailing)
        }
        .controlSize(.small)
        HStack {
            Button {
                guard let character = BodyCharacter.mannequin, let p = placement(clip, side: side, pose: pose),
                      let (edits, now) = character.handToRacket(pose, side: side, hold: held(clip), placed: p, edits: clip.edits(at: self.now(clip)))
                else { return }
                let before = clip.edits(at: self.now(clip))
                for (joint, turn) in edits where before[joint] != turn { setJoint(clip, joint, total: turn) }
                setRacket(clip, now)
            } label: { Label("Bring the hand", systemImage: "hand.point.up.left.and.text") }
            .disabled((placed?.lift).map { simd_length($0) < 0.002 } ?? true)
            .help("Bring the hand to the racket where you moved it: the arm and wrist turn to reach it, and the fingers close on the handle (never into it). Set at this moment, in this layer.")
            Button {
                if var p = placement(clip, side: side, pose: pose) { p.lift = .zero; setRacket(clip, p) }
            } label: { Text("Back in the hand") }
            .disabled((placed?.lift).map { simd_length($0) < 0.002 } ?? true)
            .help("Put the racket back in the hand, where the hand is now.")
        }
        .controlSize(.small)
        HStack {
            Text("Twist").frame(width: 50, alignment: .leading)
            Button { if let p = placement(clip, side: side, pose: pose) { setRacket(clip, p.twisted(by: -5)) } } label: { Image(systemName: "rotate.left") }
                .help("Turn the strings' face 5° one way, about the racket's length.")
            Button { if let p = placement(clip, side: side, pose: pose) { setRacket(clip, p.twisted(by: 5)) } } label: { Image(systemName: "rotate.right") }
                .help("Turn the strings' face 5° the other way, about the racket's length.")
            Spacer()
            steps(clip)
        }
        HStack {
            Text("Size").frame(width: 50, alignment: .leading)
            Slider(value: size, in: 0.7...1.4)
                .help("Make the racket bigger or smaller at this moment, to match the body found here (from one camera it can be a little big or small). It changes smoothly between moments.")
            Text("\(Int((size.wrappedValue * 100).rounded()))%").monospacedDigit().frame(width: 44, alignment: .trailing)
        }
        HStack {
            Button("Same size") {
                let size = placement(clip, side: side, pose: pose)?.size ?? 1
                let at = layer(clip)
                for i in clip.layers[at].racket.indices { clip.layers[at].racket[i].size = size }
            }
            .disabled(keys.isEmpty)
            .help("Give every moment set in this layer this moment's size.")
            Button("Remove") { if let here { clip.layers[clip.layer].racket.remove(at: here) } }
                .disabled(here == nil)
                .help("Remove the racket's moment set here: it swings from the one before to the one after.")
            Button("All") { clip.layers[clip.layer].racket = [] }
                .disabled(keys.isEmpty)
                .help("Remove every racket moment in this layer: it goes back to how the video or the grip has it.")
        }
        .controlSize(.small)
    }

    /// The racket moved by itself at this moment.
    private func nudge(_ clip: Clip, side: BodySide, pose: Pose3D, by step: SIMD3<Float>) {
        guard var p = placement(clip, side: side, pose: pose) else { return }
        p.lift += step
        setRacket(clip, p)
    }

    // MARK: Look

    @ViewBuilder private func lookControls(_ clip: Clip) -> some View {
        let look = Bindable(clip)
        Text("How clip \(clip === comparison.clips.first ? "A" : "B")'s racket looks, all through the clip.")
            .font(.caption).foregroundStyle(.secondary)
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
            GridRow {
                Text("Frame")
                HStack {
                    Toggle("The body's colour", isOn: Binding(get: { clip.racketLook.frame == nil },
                                                             set: { clip.racketLook.frame = $0 ? nil : RacketLook.hex(SIMD3(0.12, 0.35, 0.85)) }))
                        .help("The frame in the same colour as the body, so the two clips' rackets tell apart.")
                    if clip.racketLook.frame != nil {
                        ColorPicker("", selection: hexColor(look.racketLook.frame, fallback: "#1F5AD9"), supportsOpacity: false)
                            .labelsHidden()
                            .help("The frame's colour.")
                    }
                }
            }
            GridRow {
                Text("Stripes")
                ColorPicker("", selection: hexColor(look.racketLook.accent), supportsOpacity: false).labelsHidden()
                    .help("The stripes on the head's sides and the butt cap (the throat is the frame's own).")
            }
            GridRow {
                Text("Bumper")
                ColorPicker("", selection: hexColor(look.racketLook.bumper), supportsOpacity: false).labelsHidden()
                    .help("The bumper over the top of the head, and the grommets the strings go through.")
            }
            GridRow {
                Text("Strings")
                ColorPicker("", selection: hexColor(look.racketLook.strings), supportsOpacity: false).labelsHidden()
                    .help("The strings' colour.")
            }
            GridRow {
                Text("Grip")
                ColorPicker("", selection: hexColor(look.racketLook.grip), supportsOpacity: false).labelsHidden()
                    .help("The grip's wrap.")
            }
            GridRow {
                Text("Stencil")
                HStack {
                    Toggle("On", isOn: look.racketLook.logo)
                        .help("Paint words on the strings, as a stencil.")
                    TextField("Mimesis", text: look.racketLook.logoText)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 120)
                        .disabled(!clip.racketLook.logo)
                        .help("What's painted on the strings: Mimesis, or your own.")
                    ColorPicker("", selection: hexColor(look.racketLook.logoColor), supportsOpacity: false).labelsHidden()
                        .disabled(!clip.racketLook.logo)
                        .help("The stencil's colour.")
                }
            }
        }
        .font(.callout)
        HStack {
            Spacer()
            Button("As new") { clip.racketLook = RacketLook() }
                .disabled(clip.racketLook == RacketLook())
                .help("Put the racket's colours and its stencil back as they were (Mimesis on the strings).")
        }
        .controlSize(.small)
    }

    /// A hex colour (`#RRGGBB`) as a colour to pick.
    private func hexColor(_ hex: Binding<String>) -> Binding<Color> {
        Binding(get: { Self.color(hex.wrappedValue) }, set: { hex.wrappedValue = Self.hex($0) ?? hex.wrappedValue })
    }

    private func hexColor(_ hex: Binding<String?>, fallback: String) -> Binding<Color> {
        Binding(get: { Self.color(hex.wrappedValue ?? fallback) }, set: { hex.wrappedValue = Self.hex($0) ?? hex.wrappedValue })
    }

    private static func color(_ hex: String) -> Color {
        let c = RacketLook.rgb(hex) ?? SIMD3(1, 1, 1)
        return Color(.sRGB, red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }

    private static func hex(_ color: Color) -> String? {
        #if os(macOS)
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        return RacketLook.hex(SIMD3(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent)))
        #else
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        return RacketLook.hex(SIMD3(Float(r), Float(g), Float(b)))
        #endif
    }

    // MARK: The figures

    /// Each clip's stretch and look, to follow the body again when one changes.
    private var stretches: [String] {
        loaded.map { "\($0.clip.url?.path ?? "")|\($0.clip.trimStart)|\($0.clip.end)|\($0.clip.engine.mirroredHorizontally)" }
    }

    /// Finds each clip's body in 3D, on the Mac: with GEM-X's models, about 40 seconds for each second of
    /// video (without them, Vision: about a minute for ten seconds), and what it finds is saved in the project. An iPhone or iPad shows what a project has,
    /// and doesn't look for the body itself.
    private func track() {
        #if os(macOS)
        for item in loaded {
            let clip = item.clip
            guard let url = clip.url else { continue }
            let range = clip.trimStart...max(clip.trimStart + 0.01, clip.end)
            let mirrored = clip.engine.mirroredHorizontally
            // A movement another tool made for this video, kept beside it (`<video's name>.motion.json`,
            // as a project keeps its own): shown in place of looking for the body here.
            if clip.motion == nil,
               let sealed = try? Data(contentsOf: url.deletingLastPathComponent().appendingPathComponent(StoredMotion.fileName(for: url.lastPathComponent))),
               let data = ProjectSeal.open(sealed),
               let stored = try? JSONDecoder().decode(StoredMotion.self, from: data), stored.mirrored == mirrored {
                clip.motion = MotionTrack(url: url, range: stored.start...max(stored.start + 0.01, stored.end), mirrored: mirrored, motion: stored.motion)
                clip.racketHand = stored.racketHand
            }
            if let have = clip.motion, have.url == url, have.range == range, have.mirrored == mirrored { continue }
            // (Kept in the project for the same stretch and way round: used as it is.)
            if let have = clip.motion, have.found != nil, abs(have.range.lowerBound - range.lowerBound) < 0.02,
               abs(have.range.upperBound - range.upperBound) < 0.02, have.mirrored == mirrored { continue }
            // (Covering the whole stretch, the way round it's shown, such as one loaded from another
            // tool: kept, not looked for again.)
            if let have = clip.motion, have.url == url, have.mirrored == mirrored, let found = have.found,
               let first = found.times.first, let last = found.times.last,
               first <= range.lowerBound + 0.05, last >= range.upperBound - 0.05 { continue }
            clip.motion?.cancel()
            clip.motion = MotionTrack(url: url, range: range, fps: Double(clip.engine.fps > 0 ? clip.engine.fps : 30), mirrored: mirrored)
        }
        #endif
    }

    /// The pose a clip shows now: at the time its player is really on.
    private func pose(_ clip: Clip) -> Pose3D? { pose(clip, at: now(clip)) }

    /// The pose a clip has at a time (its own seconds), turned as the stage shows it.
    private func pose(_ clip: Clip, at time: Double) -> Pose3D? {
        guard var pose = clip.motion?.pose(at: time) else { return nil }
        // Turned by the same amount all through: the way the body faces as its stretch starts goes to the
        // front, and how it turns after that is kept.
        if faceSame, let first = clip.motion?.motion?.poses.compactMap({ $0 }).first {
            pose = pose.turned(by: -first.facing)
        }
        return pose
    }

    /// How far a clip's body has moved across the floor since its stretch began, turned as its pose is.
    private func travel(_ clip: Clip) -> Vec3 {
        let asked = clip.engine.currentTime
        let shown = clip.engine.player?.currentTime().seconds ?? asked
        var moved = clip.motion?.travel(at: shown.isFinite ? shown : asked) ?? .zero
        if faceSame, let first = clip.motion?.motion?.poses.compactMap({ $0 }).first {
            moved = moved.turned(by: -first.facing)
        }
        return moved
    }

    /// A stage with these clips' bodies on it.
    private func stage(_ items: [(index: Int, clip: Clip)]) -> some View {
        MotionStage(figures: figures(items), camera: $camera, editing: editing, slides: slides)
            .background(Color(red: 0.02, green: 0.04, blue: 0.09))
    }

    /// The docked videos float over the 3D, each where it stood (the top left, one under the other).
    private func float() {
        videoOrigins = [CGPoint(x: 10, y: 52), CGPoint(x: 10, y: 52 + videoWidths[0] * 0.6 + 40)]
        withAnimation(.easeOut(duration: 0.2)) { videoFloats = true }
    }

    /// A clip's video floating over the stage (a space `size` big): dragged by its bar or by the picture
    /// to anywhere (it's kept on the stage), made bigger or smaller by its bottom-right corner, zoomed in
    /// (pinch, or the buttons) and slid about when zoomed; docked again beside the stage where there's
    /// one stage.
    private func floating(_ item: (index: Int, clip: Clip), in size: CGSize, slot: Int) -> some View {
        let i = item.index
        let w = min(videoWidths[i], max(140, size.width - 20)), h = w * 0.6, zoom = videoZooms[i]
        // Where it is: as dragged, else in the top right, one under the other.
        let origin = kept(videoOrigins[i] ?? CGPoint(x: size.width - w - 10, y: 52 + CGFloat(slot) * (h + 32)), width: w, height: h + 22, in: size)
        func zoomed(_ z: CGFloat) {
            let z = min(6, max(1, z))
            videoZooms[i] = z
            videoPans[i] = clampedPan(videoPans[i], zoom: z, width: w, height: h)
        }
        let move = DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { drag in
                let start = videoDragFrom[i].map { CGPoint(x: $0.width, y: $0.height) } ?? origin
                videoDragFrom[i] = CGSize(width: start.x, height: start.y)
                videoOrigins[i] = kept(CGPoint(x: start.x + drag.translation.width, y: start.y + drag.translation.height), width: w, height: h + 22, in: size)
            }
            .onEnded { _ in videoDragFrom[i] = nil }
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Capsule().fill(Color.white.opacity(0.5)).frame(width: 28, height: 4)
                Spacer()
                Button { zoomed(zoom / 1.5) } label: { Image(systemName: "minus.magnifyingglass") }
                    .disabled(zoom <= 1)
                    .help("Zoom out of the video.")
                Button { zoomed(zoom * 1.5) } label: { Image(systemName: "plus.magnifyingglass") }
                    .disabled(zoom >= 6)
                    .help("Zoom into the video (or pinch it). Zoomed in, drag the picture to look round it.")
                if zoom > 1 {
                    Button { videoZooms[i] = 1; videoPans[i] = .zero } label: { Text("1×").font(.caption.weight(.semibold)) }
                        .help("See the whole picture again.")
                }
                if !(loaded.count > 1 && !together) {
                    Button { withAnimation(.easeOut(duration: 0.2)) { videoFloats = false } } label: { Image(systemName: "pip.enter") }
                        .help("Put the video back beside the 3D.")
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)
            .frame(width: w, height: 22)
            .background(Color.black.opacity(0.75))
            .contentShape(Rectangle())
            .gesture(move)
            .help("Drag the video by this bar (or by the picture) to put it anywhere over the 3D.")
            ZStack {
                video(item)
                    .frame(width: w, height: h)
                    .scaleEffect(zoom)
                    .offset(videoPans[i])
                    .frame(width: w, height: h)
                    .clipped()
                    .allowsHitTesting(false)
                // Over the picture: drag to move it (zoomed in, to look round the picture), pinch to zoom.
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(videoZooms[i] > 1
                        ? DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { drag in
                                let start = videoPanFrom[i] ?? videoPans[i]
                                videoPanFrom[i] = start
                                videoPans[i] = clampedPan(CGSize(width: start.width + drag.translation.width, height: start.height + drag.translation.height),
                                                          zoom: videoZooms[i], width: w, height: h)
                            }
                            .onEnded { _ in videoPanFrom[i] = nil }
                        : move)
                    .simultaneousGesture(MagnifyGesture()
                        .onChanged { pinch in
                            let start = videoZoomFrom[i] ?? videoZooms[i]
                            videoZoomFrom[i] = start
                            zoomed(start * pinch.magnification)
                        }
                        .onEnded { _ in videoZoomFrom[i] = nil })
            }
            .frame(width: w, height: h)
            // The corner to make it bigger or smaller.
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 26, height: 26)
                    .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 5))
                    .padding(3)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { drag in
                            let start = videoSizeFrom[i] ?? w
                            videoSizeFrom[i] = start
                            // (Wider by the drag across or down, whichever is more.)
                            let grow = max(drag.translation.width, drag.translation.height / 0.6)
                            videoWidths[i] = min(max(140, size.width - origin.x - 4), max(140, start + grow))
                            videoPans[i] = clampedPan(videoPans[i], zoom: videoZooms[i], width: videoWidths[i], height: videoWidths[i] * 0.6)
                        }
                        .onEnded { _ in videoSizeFrom[i] = nil })
                    .help("Drag this corner to make the video bigger or smaller.")
            }
        }
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .shadow(radius: 6)
        .offset(x: origin.x, y: origin.y)
    }

    /// A floating video's top left kept so that it stays on the stage.
    private func kept(_ p: CGPoint, width: CGFloat, height: CGFloat, in size: CGSize) -> CGPoint {
        CGPoint(x: min(max(0, size.width - width), max(0, p.x)), y: min(max(0, size.height - height), max(0, p.y)))
    }

    /// A zoomed picture's slide kept so its edges never come inside the frame.
    private func clampedPan(_ pan: CGSize, zoom: CGFloat, width: CGFloat, height: CGFloat) -> CGSize {
        let x = (zoom - 1) * width / 2, y = (zoom - 1) * height / 2
        return CGSize(width: min(x, max(-x, pan.width)), height: min(y, max(-y, pan.height)))
    }

    private func video(_ item: (index: Int, clip: Clip)) -> some View {
        VideoPlayerRepresentable(player: item.clip.engine.player)
            .id(ObjectIdentifier(item.clip))
            .overlay(alignment: .topLeading) { letter(item.index).padding(8) }
            .background(Color.black)
    }

    private func figures(_ items: [(index: Int, clip: Clip)]) -> [StageFigure] {
        items.map { item in
            StageFigure(id: item.index == 0 ? "A" : "B", pose: pose(item.clip), color: Self.colors[item.index],
                               offset: 0, opacity: items.count > 1 && item.index == 1 ? 0.6 : 1,
                               shift: travels ? travel(item.clip) : .zero,
                               // The modelled mannequin (with hands and feet), posed from the tracking.
                               character: BodyCharacter.mannequin,
                               // The hand chosen for this clip grips (as round a handle) and holds a
                               // racket, the way its grip says; the other rests.
                               grip: grips[item.index],
                               racket: grips[item.index] == nil ? nil : held(item.clip))
        }.enumerated().map { at, figure in
            var figure = figure
            let clip = items[at].clip
            let t = now(clip)
            // The joints and the racket as set by hand at this moment, between the moments set.
            figure.edits = clip.edits(at: t)
            figure.placed = clip.layers.racket(at: t)
            figure.look = clip.racketLook
            // The point being set by hand: marked, and the close-up turns round it.
            if let index = adjusting, figure.id == (index == 0 ? "A" : "B") {
                let side = grips[index]
                switch adjustTab {
                case .body: figure.marked = bodyPoint
                case .racket, .look: figure.marked = side.map { $0 == .left ? "LeftHand" : "RightHand" }
                }
                figure.moving = racketMoving
                var unset = clip.hold
                unset.fingers = [:]
                figure.unsetHold = unset
            }
            return figure
        }
        .flatMap { figure -> [StageFigure] in
            // The body as found, faint, behind the one set by hand.
            guard showsGhost, adjustTab == .body, let index = adjusting, figure.id == (index == 0 ? "A" : "B") else { return [figure] }
            var ghost = figure
            ghost.id = figure.id + " as found"
            ghost.color = .gray
            ghost.opacity = 0.25
            ghost.edits = [:]
            ghost.racket = figure.unsetHold
            ghost.placed = nil
            ghost.marked = nil
            return [ghost, figure]
        }
    }

    // MARK: Over the stage

    /// The views on the left, the options on the right: with their names where there's room, as icons
    /// where there isn't.
    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            controlRow(named: true)
            controlRow(named: false)
        }
        .foregroundStyle(.white)
    }

    private func controlRow(named: Bool) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                view("Front", .front)
                view("Side", .side)
                view("Behind", .behind)
                view("Top", .top)
                view("¾", .threeQuarter)
            }
            .padding(2)
            .background(Color.black.opacity(0.45), in: Capsule())
            .fixedSize()
            Spacer(minLength: 0)
            ForEach(loaded, id: \.index) { item in
                let grip = grips[item.index]
                Button {
                    grips[item.index] = grip == nil ? .left : grip == .left ? .right : nil
                } label: {
                    Label("\(item.index == 0 ? "A" : "B")\(grip == nil ? "" : grip == .left ? " L" : " R")", systemImage: "hand.raised.fingers.spread")
                }
                .buttonStyle(ChipStyle(active: grip != nil))
                .fixedSize()
                .help("Which hand grips in clip \(item.index == 0 ? "A" : "B") (holds the racket): its fingers close round a handle. Click for left, right, or neither.")
                if grip != nil {
                    let hold = Bindable(item.clip)
                    let style = item.clip.hold.style
                    Menu {
                        ForEach(GripStyle.allCases, id: \.self) { choice in
                            Button { item.clip.hold.style = choice } label: {
                                if choice == style { Label(choice.name, systemImage: "checkmark") } else { Text(choice.name) }
                            }
                        }
                        #if DEBUG
                        // How the hand holds on (development builds, for now).
                        Divider()
                        Toggle("Trigger finger", isOn: hold.hold.triggerFinger)
                            .help("The first finger spread a little up the handle, apart from the others.")
                        Toggle("Thumb along the handle", isOn: hold.hold.thumbAlong)
                            .help("The thumb lies along the handle instead of wrapping round it.")
                        Toggle("Firm", isOn: hold.hold.firm)
                            .help("Holding tight, as at contact. Off: relaxed, as between strokes, the fingers a little open.")
                        Picker("Hand on the handle", selection: hold.hold.chokedUp) {
                            Text("At the butt").tag(Float(0))
                            Text("2 cm up").tag(Float(0.02))
                            Text("4 cm up").tag(Float(0.04))
                        }
                        .help("How far up the handle the hand sits: at the butt, or choked up.")
                        #endif
                    } label: {
                        Label(named ? style.name : "", systemImage: "tennis.racket")
                    }
                    .menuIndicator(.hidden)
                    .buttonStyle(ChipStyle(active: true))
                    .fixedSize()
                    .help("How clip \(item.index == 0 ? "A" : "B")'s racket is held: the grip turns the strings' face against the palm, and the hand round the handle. Continental is the most open, Western the most closed.")
                }
                #if DEBUG
                Button {
                    if grip == nil { adjustTab = .body }
                    adjust(item.index)
                } label: {
                    Label(named ? "Adjust" : "", systemImage: "hand.point.up.left")
                }
                .buttonStyle(ChipStyle(active: adjusting == item.index))
                .fixedSize()
                .help("Set clip \(item.index == 0 ? "A" : "B") by hand: its joints, fingers and racket, at moments, in layers. \(Self.touch ? "Tap" : "Click") a point or the racket's head and drag it.")
                #endif
            }
            #if os(iOS)
            Button { slides.toggle() } label: { Label(named ? "Slide" : "", systemImage: "arrow.up.and.down.and.arrow.left.and.right") }
                .buttonStyle(ChipStyle(active: slides))
                .fixedSize()
                .help("Dragging slides the view (to bring a body to the middle) instead of turning round it. On a Mac: Shift-drag.")
            #endif
            Button { showsVideo.toggle() } label: { Label(named ? "Video" : "", systemImage: "play.rectangle") }
                .buttonStyle(ChipStyle(active: showsVideo))
                .fixedSize()
                .help(showsVideo ? "Hide the videos, to give the 3D the whole space." : "Show the videos the 3D was made from, beside the stage.")
            Button { travels.toggle() } label: { Label(named ? "Travel" : "", systemImage: "figure.walk") }
                .buttonStyle(ChipStyle(active: travels))
                .fixedSize()
                .help("Each body moves across the floor as it did in its video (an estimate, from one camera). Off: it stays on the spot, which compares shapes best.")
            Button { faceSame.toggle() } label: { Label(named ? "Face front" : "", systemImage: "arrow.triangle.merge") }
                .buttonStyle(ChipStyle(active: faceSame))
                .fixedSize()
                .help("Turn each body to face the front as its stretch starts, so clips filmed from different sides compare. Off: as the camera saw them.")
            #if os(macOS)
            Button(action: trackAgain) { Label(named ? "Again" : "", systemImage: "arrow.clockwise") }
                .buttonStyle(ChipStyle(active: false))
                .fixedSize()
                .disabled(loaded.contains { if case .preparing = $0.clip.motion?.state { true } else { false } })
                .help("Make the bodies in 3D again from the videos, as from new (with GEM-X, a few minutes for a few seconds of video). What was there before is replaced when the project is saved.")
            #endif
        }
    }

    private func view(_ name: String, _ preset: StageCamera) -> some View {
        let on = abs(camera.yaw - preset.yaw) < 0.01 && abs(camera.pitch - preset.pitch) < 0.01
        return Button {
            withAnimation(.easeOut(duration: 0.25)) { camera = StageCamera(yaw: preset.yaw, pitch: preset.pitch, distance: camera.distance) }
        } label: {
            Text(name)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(on ? Theme.onAccent : Color.white.opacity(0.8))
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(on ? Theme.accent : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Look at the bodies from here (or drag the stage to look round, Shift-drag to slide it; pinch to come closer)")
    }

    /// The elbows' and knees' true angles (in space, not as flattened by the camera), each clip's.
    private var readings: some View {
        let angles: [BodyAngle] = [.rightElbow, .leftElbow, .rightKnee, .leftKnee]
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(angles) { angle in
                HStack(spacing: 8) {
                    Text(angle.title).frame(width: 84, alignment: .leading).foregroundStyle(Theme.secondary)
                    ForEach(loaded, id: \.index) { item in
                        Text(pose(item.clip)?.degrees(angle).map { "\(Int($0.rounded()))°" } ?? "–")
                            .frame(width: 38, alignment: .trailing)
                            .foregroundStyle(Self.colors[item.index])
                    }
                }
            }
        }
        .font(.system(size: 11, weight: .semibold).monospacedDigit())
        .padding(8)
        .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .help("Each joint's angle in space, whatever side the camera filmed from")
    }

    /// While a body is being followed, how far along; or why there's none.
    @ViewBuilder private var status: some View {
        let lines: [String] = loaded.compactMap { item in
            let name = item.index == 0 ? "A" : "B"
            #if !os(macOS)
            if item.clip.motion == nil {
                return "\(name): 3D is made on a Mac. Open this project in Mimesis there, look at it in 3D and save it; then it shows here."
            }
            #endif
            switch item.clip.motion?.state {
            case .preparing(let done)?: return "Finding \(name)'s body in 3D… \(Int(done * 100)) %"
            case .failed(let why)?: return "\(name): \(why)"
            default: return nil
            }
        }
        if !lines.isEmpty {
            VStack(spacing: 4) { ForEach(lines, id: \.self) { Text($0) } }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .allowsHitTesting(false)
        }
    }

    private func letter(_ index: Int) -> some View {
        Text(index == 0 ? "A" : "B")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(Self.colors[index].opacity(index == 0 ? 1 : 0.85), in: Circle())
    }
}
