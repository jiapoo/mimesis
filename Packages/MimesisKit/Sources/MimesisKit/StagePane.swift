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
    /// Whether the joints can be changed: off, they're only looked at (chosen, shown), not turned.
    @State private var editsJoints = false
    /// How far a new moment set on a joint reaches: 0, its own frame alone; less than 0, it holds on
    /// until the next; else seconds either side, faded (`MomentReach`).
    @AppStorage("stageMomentReach") private var reachChoice = 0.0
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

    /// A joint's turn by hand at the time shown, all layers stacked, set in the layer set into.
    private func setJoint(_ clip: Clip, _ joint: String, total: simd_quatf) {
        let at = layer(clip)
        clip.layers = clip.layers.setting(joint, total: total, at: now(clip), in: at, near: Self.near, reach: reach(clip))
    }

    /// The reach a new moment is given: its own frame alone, some seconds either side, or held on (nil).
    private func reach(_ clip: Clip) -> Double? {
        reachChoice < 0 ? nil : reachChoice == 0 ? clip.frameLength : reachChoice
    }

    /// The finger joint (`Index2`) of the gripping hand a joint is, if it is one (its moments are the
    /// layer's `fingers`).
    private func fingerName(_ joint: String, side: BodySide?) -> String? {
        guard let side else { return nil }
        let prefix = (side == .left ? "Left" : "Right") + "Hand"
        return joint.hasPrefix(prefix) && joint.count > prefix.count ? String(joint.dropFirst(prefix.count)) : nil
    }

    /// Whether a joint has moments set in the layer set into (anywhere along the clip).
    private func hasMoments(_ clip: Clip, _ joint: String, side: BodySide?) -> Bool {
        guard clip.layers.indices.contains(clip.layer) else { return false }
        let l = clip.layers[clip.layer]
        if let finger = fingerName(joint, side: side) { return !(l.fingers[finger] ?? []).isEmpty }
        return !(l.joints[joint] ?? []).isEmpty
    }

    /// Whether a joint has a moment set here (within half a frame), in the layer set into.
    private func hasMomentHere(_ clip: Clip, _ joint: String, side: BodySide?) -> Bool {
        guard clip.layers.indices.contains(clip.layer) else { return false }
        let finger = fingerName(joint, side: side)
        return clip.layers[clip.layer].reach(of: finger ?? joint, finger: finger != nil, at: now(clip), near: Self.near) != nil
    }

    /// A joint's moment here deleted (`here`), or all its moments, in the layer set into.
    private func deleteMoments(_ clip: Clip, _ joint: String, side: BodySide?, here: Bool) {
        guard clip.layers.indices.contains(clip.layer) else { return }
        let at = clip.layer, t = now(clip)
        if let finger = fingerName(joint, side: side) {
            if here { clip.layers[at].fingers[finger]?.removeAll { abs($0.time - t) < Self.near } } else { clip.layers[at].fingers[finger] = nil }
            if clip.layers[at].fingers[finger]?.isEmpty == true { clip.layers[at].fingers[finger] = nil }
        } else {
            if here { clip.layers[at].joints[joint]?.removeAll { abs($0.time - t) < Self.near } } else { clip.layers[at].joints[joint] = nil }
            if clip.layers[at].joints[joint]?.isEmpty == true { clip.layers[at].joints[joint] = nil }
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
        clip.layers = clip.layers.setting(finger: finger, total: total, at: now(clip), in: at, base: clip.hold.fingers, near: Self.near,
                                          reach: reach(clip))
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
                } else if editsJoints {
                    drag(clip, point: name, side: side, pose: pose, to: ray)
                }
            },
            dotColor: Self.color(dotHex), dotSize: CGFloat(dotSize), showsDots: showsDots || bodyPoint != nil,
            edited: adjustTab == .body ? editedJoints(clip, side: side).compactMap { Self.pointOf[$0] } : [],
            editedColor: Self.color(editedHex), originalColor: Self.color(originalHex), showsOriginal: showsOriginal)
    }

    /// The panel for the clip being set by hand, down the side of the stage: its layers, then the body
    /// (every joint, the fingers too), the racket, or how the racket looks.
    @ViewBuilder private var adjustPanel: some View {
        if let (index, clip, side, pose) = adjustedBody {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Clip \(index == 0 ? "A" : "B")").font(.headline)
                    Spacer()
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
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if adjustTab != .look { layerControls(clip) }
                        switch adjustTab {
                        case .body: bodyControls(clip, side: side, pose: pose)
                        case .racket: if let side { racketControls(clip, side: side, pose: pose) }
                        case .look: lookControls(clip)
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
                    .help("The layer's name.")
            }
            Spacer(minLength: 0)
            Button { clip.layers = clip.layers.map { var l = $0; l.on = true; return l } } label: { Image(systemName: "square.stack.3d.up") }
                .disabled(clip.layers.allSatisfy(\.on))
                .help("Show every layer.")
        }
        .controlSize(.small)
        timeline(clip)
    }

    /// The clip's stretch with the moments set in the layer set into: a tick for each (yellow, the
    /// racket's; white, joints'), the time shown as a line. Click a tick to go to it.
    private func timeline(_ clip: Clip) -> some View {
        let start = clip.trimStart, end = max(clip.trimStart + 0.01, clip.end)
        let layer = clip.layers.indices.contains(clip.layer) ? clip.layers[clip.layer] : nil
        let jointTimes = Array(Set(layer?.joints.values.flatMap { $0.map(\.time) } ?? [])).sorted()
        let racketTimes = layer?.racket.map(\.time) ?? []
        return GeometryReader { space in
            let w = space.size.width
            let x = { (t: Double) -> CGFloat in CGFloat((t - start) / (end - start)) * w }
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12)).frame(height: 4)
                ForEach(jointTimes, id: \.self) { t in
                    tick(Color.white, at: x(t)) { Task { await clip.engine.seekToTime(t) } }
                }
                ForEach(racketTimes, id: \.self) { t in
                    tick(Color.yellow, at: x(t)) { Task { await clip.engine.seekToTime(t) } }
                }
                Rectangle().fill(Theme.accent).frame(width: 2, height: 18).offset(x: x(now(clip)) - 1)
                    .allowsHitTesting(false)
            }
            .frame(height: 20)
        }
        .frame(height: 20)
        .help("This layer's moments along the clip: white, joints set; yellow, the racket. Click one to go to it. A joint's moment reaches as far as it was set to (its own frame alone, unless you chose more); between two that meet, it swings smoothly.")
    }

    private func tick(_ color: Color, at x: CGFloat, go: @escaping () -> Void) -> some View {
        Button(action: go) {
            RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 4, height: 14)
                .frame(width: 12, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: x - 6)
        .help("Go to this moment.")
    }

    /// To the moment set before or after the one shown, in the layer set into.
    private func step(_ clip: Clip, forward: Bool) {
        let t = now(clip)
        guard clip.layers.indices.contains(clip.layer) else { return }
        let times = clip.layers[clip.layer].times
        let to = forward ? times.filter { $0 > t + Self.near }.min() : times.filter { $0 < t - Self.near }.max()
        if let to { Task { await clip.engine.seekToTime(to) } }
    }

    private func steps(_ clip: Clip) -> some View {
        let times = clip.layers.indices.contains(clip.layer) ? clip.layers[clip.layer].times : []
        let t = now(clip)
        return HStack(spacing: 4) {
            Button { step(clip, forward: false) } label: { Image(systemName: "chevron.left") }
                .disabled(!times.contains { $0 < t - Self.near })
                .help("Go to the moment set before this one, in this layer.")
            Button { step(clip, forward: true) } label: { Image(systemName: "chevron.right") }
                .disabled(!times.contains { $0 > t + Self.near })
                .help("Go to the next moment set, in this layer.")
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
        HStack {
            Text("Joints").font(.callout.weight(.semibold))
            Spacer()
            Toggle(isOn: $editsJoints) { Label("Edit", systemImage: editsJoints ? "pencil" : "pencil.slash") }
                .toggleStyle(.button)
                .tint(editsJoints ? Theme.accent : nil)
                .controlSize(.small)
                .help(editsJoints ? "Stop changing the joints: they can still be chosen and looked at, but not turned or deleted."
                                  : "Change the joints: turn the one chosen by dragging it, and delete what's set. Off, they're only looked at.")
        }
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
                steps(clip)
            }
            Text(editsJoints ? "Drag the white dot on the body: only this joint turns, and everything beyond it goes with it. Set at this frame, in this layer."
                             : "Turn on Edit to change this joint.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Group {
            reachPicker(clip, joint: turned, side: side)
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
                    .help("Delete this joint's moment at this frame, in this layer: here it's as the video (or the moments either side) has it.")
                Button { deleteMoments(clip, turned, side: side, here: false) } label: { Label("Delete all", systemImage: "trash.slash") }
                    .disabled(!hasMoments(clip, turned, side: side))
                    .help("Delete every moment of this joint in this layer: it's as the video (or the grip) has it all through the clip.")
                Spacer()
                Button("Whole body") {
                    guard clip.layers.indices.contains(clip.layer) else { return }
                    clip.layers[clip.layer].joints = [:]
                    clip.layers[clip.layer].fingers = [:]
                }
                .help("Put every joint and finger back as the video and the grip have them, in this layer (the racket set in it stays).")
            }
            .controlSize(.small)
            }
            .disabled(!editsJoints)
        } else {
            Text("Choose a joint below, or \(Self.touch ? "tap" : "click") its dot on the body. Then only that joint shows, and you drag it to turn it.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        Divider().padding(.vertical, 2)
        jointTree(clip, side: side, edited: edited)
        if editsJoints {
            Text("A filled diamond: set at this frame. An outline: set at other frames in this layer. The trash on a row deletes it.")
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
                                        .help("The \(Self.label(item.joint).lowercased())\(edited.contains(item.joint) ? ": set by hand here" : "").\(editsJoints && hasMoments(clip, item.joint, side: side) ? " Right-click (or press and hold) to delete what's set." : "")")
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
            .help("Choose the \(item.name.lowercased())\(editsJoints ? ", then drag its white dot on the body" : "")\(edited ? ". Set by hand at this frame (the filled diamond)." : has ? ". Set by hand at other frames (the outline)." : ".")")
            if editsJoints && has {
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
            .disabled(!editsJoints || !hasMomentHere(clip, joint, side: side))
        Button("Delete all its moments in this layer", role: .destructive) { deleteMoments(clip, joint, side: side, here: false) }
            .disabled(!editsJoints || !hasMoments(clip, joint, side: side))
    }

    /// How far the moment set on a joint reaches: its own frame alone, eased over some frames either
    /// side, or held on until the next. Changes the moment here, if there is one, and the next ones set.
    private func reachPicker(_ clip: Clip, joint: String, side: BodySide?) -> some View {
        let finger = fingerName(joint, side: side)
        let here = clip.layers.indices.contains(clip.layer)
            ? clip.layers[clip.layer].reach(of: finger ?? joint, finger: finger != nil, at: now(clip), near: Self.near) : nil
        let options: [(Double, String)] = [(0, "This frame"), (0.1, "± 0.1 s"), (0.25, "± ¼ s"), (0.5, "± ½ s"), (-1, "Holds on")]
        let shown: Double = {
            guard let here else { return reachChoice }
            guard let r = here else { return -1 }
            if abs(r - clip.frameLength) < 1e-4 { return 0 }
            return options.map(\.0).filter { $0 > 0 }.min { abs($0 - r) < abs($1 - r) } ?? 0
        }()
        return HStack {
            Text("Reaches").frame(width: 60, alignment: .leading)
            Picker("Reaches", selection: Binding(get: { shown }, set: { value in
                reachChoice = value
                guard here != nil, clip.layers.indices.contains(clip.layer) else { return }
                clip.layers[clip.layer].setReach(value < 0 ? nil : value == 0 ? clip.frameLength : value, of: finger ?? joint,
                                                 finger: finger != nil, at: now(clip), near: Self.near)
            })) {
                ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
            }
            .labelsHidden()
            .help("How far a change reaches: this frame alone (the frames round it as the video has them), faded in and out over a little either side, or held on until the next moment set. \(here != nil ? "It changes the moment here, and the next ones you set." : "It's for the next moments you set.")")
        }
        .controlSize(.small)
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
        let here = keyHere(clip)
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
                Text("Throat")
                ColorPicker("", selection: hexColor(look.racketLook.accent), supportsOpacity: false).labelsHidden()
                    .help("The throat, the butt cap and the stripes on the head's sides.")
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
    private func pose(_ clip: Clip) -> Pose3D? {
        let asked = clip.engine.currentTime
        let shown = clip.engine.player?.currentTime().seconds ?? asked
        guard var pose = clip.motion?.pose(at: shown.isFinite ? shown : asked) else { return nil }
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
