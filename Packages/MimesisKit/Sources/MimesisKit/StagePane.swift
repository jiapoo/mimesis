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
    /// The clip whose hand is being set by hand (its finger joints), and the joint chosen: a finger
    /// (`Index`) and its part, 1 the knuckle to 3 the end.
    @State private var adjusting: Int?
    @State private var finger = "Index"
    @State private var part = 1
    /// What's being set by hand: the body, the fingers, the racket, or how the racket looks.
    @State private var adjustTab = AdjustTab.racket
    /// The point on the body being moved (its joint's whole name): dragging it turns the joint before it.
    @State private var bodyPoint = "RightForeArm"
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
    @State private var videoOffsets: [CGSize] = [.zero, .zero]
    @State private var videoDragFrom: [CGSize?] = [nil, nil]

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
        GeometryReader { space in
            let items = loaded
            Group {
                if items.count > 1 && !together {
                    let layout = comparison.stacksPanes(wide: space.size.width >= space.size.height)
                        ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 1))
                    layout {
                        ForEach(items, id: \.index) { item in
                            stage([item])
                                // Its clip, small, in a corner under the options: drag it where it's wanted.
                                .overlay(alignment: .topTrailing) {
                                    if showsVideo { floating(item, width: 200)
                                        .padding(.top, 52).padding(.trailing, 10) }
                                }
                        }
                    }
                    .overlay(alignment: .top) { controls.padding(10) }
                    .overlay(alignment: .bottomLeading) { readings.padding(.leading, 12).padding(.bottom, 150) }
                    .overlay(alignment: .bottomTrailing) { adjustPanel.padding(.trailing, 12).padding(.bottom, 150) }
                    .overlay { status }
                } else {
                    HStack(spacing: 1) {
                        // The videos themselves, small: what the 3D was made from.
                        if showsVideo && !videoFloats {
                            VStack(spacing: 1) {
                                ForEach(items, id: \.index) { item in
                                    video(item)
                                        .overlay(alignment: .topTrailing) {
                                            Button { videoFloats = true } label: { Image(systemName: "pip.exit") }
                                                .buttonStyle(ChipStyle(active: false))
                                                .padding(6)
                                                .help("Float the video over the 3D, to drag it where you want it.")
                                        }
                                }
                            }
                            .frame(maxWidth: 260)
                        }
                        stage(items)
                            .overlay(alignment: .topTrailing) {
                                if showsVideo && videoFloats {
                                    VStack(alignment: .trailing, spacing: 8) { ForEach(items, id: \.index) { floating($0, width: 240) } }
                                        .padding(.top, 52).padding(.trailing, 10)
                                }
                            }
                            .overlay(alignment: .top) { controls.padding(10) }
                            .overlay(alignment: .bottomLeading) { readings.padding(.leading, 12).padding(.bottom, 150) }
                            .overlay(alignment: .bottomTrailing) { adjustPanel.padding(.trailing, 12).padding(.bottom, 150) }
                            .overlay { status }
                    }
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
    enum AdjustTab: Int { case body, fingers, racket, look }

    /// How close the camera comes for each: the whole body, the hand, the racket.
    private static func distance(_ tab: AdjustTab) -> Double {
        switch tab {
        case .body: 1.9
        case .fingers: 0.45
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
        guard let character = BodyCharacter.mannequin, let held = character.racket(pose, side: side, hold: clip.hold, edits: clip.edits(at: t)),
              let turn = character.racketTurn(pose, side: side, hold: clip.hold, along: held.along, face: held.face, edits: clip.edits(at: t))
        else { return nil }
        return RacketPlacement(turn: turn, size: held.size)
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
        clip.layers = clip.layers.setting(joint, total: total, at: now(clip), in: at, near: Self.near)
    }

    /// What can be picked and dragged on the stage while a clip is set by hand: the body's points,
    /// the gripping hand's finger joints, and the racket's head.
    private var editing: StageEditing? {
        guard let (index, clip, side, _) = adjustedBody, let character = BodyCharacter.mannequin else { return nil }
        let prefix = side == .left ? "LeftHand" : "RightHand"
        var pickable: [String] = []
        switch adjustTab {
        case .body: pickable = character.draggableJoints
        case .fingers: if side != nil { pickable = HandGrip.fingerJoints.map { prefix + $0 } }
        case .racket, .look: break
        }
        if side != nil { pickable.append(StageEditing.racket) }
        return StageEditing(
            figure: index == 0 ? "A" : "B",
            pickable: pickable,
            pick: { name in
                if name == StageEditing.racket {
                    if adjustTab != .look { adjustTab = .racket }
                } else if adjustTab == .body {
                    bodyPoint = name
                } else if let digit = name.last.flatMap({ Int(String($0)) }) {
                    finger = String(name.dropFirst(prefix.count).dropLast())
                    part = digit
                }
            },
            drag: { name, ray, ended in
                guard let (_, _, side, pose) = adjustedBody, let character = BodyCharacter.mannequin else { return }
                let t = now(clip), edits = clip.edits(at: t)
                if name == StageEditing.racket {
                    guard let side, let placed = placement(clip, side: side, pose: pose) else { return }
                    racketMoving = !ended
                    if movesRacket {
                        // Moved by itself, on the flat facing the camera through where it's held (or up
                        // and down only): the hand stays.
                        guard let held = character.racket(pose, side: side, hold: clip.hold, placed: placed, edits: edits, clear: false) else { return }
                        let start = racketDrag ?? (point: ray.meeting(planeThrough: held.butt, normal: -ray.direction) ?? held.butt,
                                                    lift: placed.lift, normal: -ray.direction, butt: held.butt)
                        racketDrag = start
                        guard let at = ray.meeting(planeThrough: start.butt, normal: start.normal) else { return }
                        var moved = at - start.point
                        if liftOnly { moved = SIMD3(0, moved.y, 0) }
                        var now = placed
                        now.lift = start.lift + moved
                        setRacket(clip, now)
                    } else if let now = character.aimRacket(pose, side: side, hold: clip.hold, placed: placed, at: ray, edits: edits) {
                        setRacket(clip, now)
                    }
                    if ended { racketDrag = nil }
                } else if adjustTab == .body {
                    guard let joint = character.parent(of: name),
                          let total = character.aimJoint(joint, end: name, pose, grip: side, hold: side == nil ? nil : clip.hold, edits: edits, at: ray)
                    else { return }
                    setJoint(clip, joint, total: total)
                } else if let side, let bend = character.aimFinger(pose, side: side, hold: clip.hold, joint: finger + "\(part)", at: ray, edits: edits) {
                    clip.hold.fingers[finger + "\(part)"] = bend
                }
            })
    }

    /// The panel for the clip being set by hand: its layers, then the body, its fingers, its racket, or
    /// how the racket looks.
    @ViewBuilder private var adjustPanel: some View {
        if let (index, clip, side, pose) = adjustedBody {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Clip \(index == 0 ? "A" : "B")").font(.headline)
                    Picker("Set", selection: $adjustTab) {
                        Text("Body").tag(AdjustTab.body)
                        if side != nil {
                            Text("Fingers").tag(AdjustTab.fingers)
                            Text("Racket").tag(AdjustTab.racket)
                            Text("Look").tag(AdjustTab.look)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .help("Set the body's joints, the gripping hand's fingers, the racket, or how the racket looks.")
                }
                if adjustTab != .look && adjustTab != .fingers { layerControls(clip) }
                switch adjustTab {
                case .body: bodyControls(clip, side: side, pose: pose)
                case .fingers: fingerControls(clip)
                case .racket: if let side { racketControls(clip, side: side, pose: pose) }
                case .look: lookControls(clip)
                }
                HStack {
                    Spacer()
                    Button("Done") { adjust(index) }
                        .keyboardShortcut(.defaultAction)
                        .help("Stop setting by hand, and step back. What you set is kept in the project (apart from the movement found from the video) when it's saved.")
                }
                .controlSize(.small)
            }
            .padding(12)
            .frame(width: 360)
            .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
        .help("This layer's moments along the clip: white, joints set; yellow, the racket. Click one to go to it. One moment holds for the whole clip; between two, it swings smoothly.")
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

    private static func spoken(_ joint: String) -> String {
        var name = joint.replacingOccurrences(of: "_End", with: "")
        let words: [(String, String)] = [("HeadTop", "Top of the head"), ("HandMiddle1", "Hand"), ("ForeArm", "Elbow to wrist"),
                                         ("UpLeg", "Hip"), ("ToeBase", "Toes"), ("Spine2", "Chest"), ("Spine1", "Middle of the back"),
                                         ("Spine", "Lower back"), ("Shoulder", "Shoulder blade"), ("Arm", "Elbow"), ("Leg", "Knee"),
                                         ("Foot", "Ankle"), ("Hand", "Wrist"), ("Neck", "Neck"), ("Head", "Head")]
        var side = ""
        if name.hasPrefix("Left") { side = "Left "; name.removeFirst(4) }
        if name.hasPrefix("Right") { side = "Right "; name.removeFirst(5) }
        for (key, said) in words where name == key { return side + (side.isEmpty ? said : said.lowercased()) }
        return side + name
    }

    @ViewBuilder private func bodyControls(_ clip: Clip, side: BodySide?, pose: Pose3D) -> some View {
        let character = BodyCharacter.mannequin
        let turned = character?.parent(of: bodyPoint)
        let hold = side == nil ? nil : clip.hold
        Text("Click a point on the body (\(Self.touch ? "tap" : "click")), then drag it: the joint before it turns, and everything beyond goes with it. Set at this moment, in this layer.")
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        HStack {
            Text(Self.spoken(bodyPoint)).font(.callout.weight(.semibold))
            Spacer()
            steps(clip)
        }
        HStack {
            Text("Twist").frame(width: 50, alignment: .leading)
            ForEach([-10, -2, 2, 10], id: \.self) { degrees in
                Button("\(degrees > 0 ? "+" : "")\(degrees)°") {
                    guard let character, let turned, let total = character.twistJoint(turned, end: bodyPoint, pose, grip: side, hold: hold,
                                                                                    edits: clip.edits(at: now(clip)), by: Float(degrees)) else { return }
                    setJoint(clip, turned, total: total)
                }
                .help("Turn the part that ends at this point about its own length, \(abs(degrees))° \(degrees > 0 ? "one way" : "the other way"): the point stays, what's beyond it turns.")
            }
        }
        .controlSize(.small)
        HStack {
            Button("Here") {
                guard let turned else { return }
                let at = layer(clip)
                clip.layers[at].set(turned, simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), at: now(clip), near: Self.near)
            }
            .disabled(turned == nil || !(clip.layers.indices.contains(clip.layer)
                                         && (clip.layers[clip.layer].joints[turned ?? ""] ?? []).contains { abs($0.time - now(clip)) < Self.near }))
            .help("Remove this joint's moment here, in this layer: it swings from the moment before to the one after.")
            Button("This joint") {
                guard let turned, clip.layers.indices.contains(clip.layer) else { return }
                clip.layers[clip.layer].joints[turned] = nil
            }
            .disabled(turned == nil || !(clip.layers.indices.contains(clip.layer) && clip.layers[clip.layer].joints[turned ?? ""] != nil))
            .help("Put this joint back as the video has it all through the clip, in this layer.")
            Button("Whole body") {
                guard clip.layers.indices.contains(clip.layer) else { return }
                clip.layers[clip.layer].joints = [:]
            }
            .disabled(!(clip.layers.indices.contains(clip.layer) && !clip.layers[clip.layer].joints.isEmpty))
            .help("Put every joint back as the video has it, in this layer (the racket set in it stays).")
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

    // MARK: Fingers

    @ViewBuilder private func fingerControls(_ clip: Clip) -> some View {
        let key = finger + "\(part)"
        let bend = Binding<Float>(get: { clip.hold.fingers[key]?.bend ?? 0 },
                                  set: { clip.hold.fingers[key, default: FingerBend()].bend = $0.rounded() })
        let spread = Binding<Float>(get: { clip.hold.fingers[key]?.spread ?? 0 },
                                    set: { clip.hold.fingers[key, default: FingerBend()].spread = $0.rounded() })
        Text("\(Self.touch ? "Tap" : "Click") a joint on the hand, then drag it; or choose it here. The fingers hold the same all through the clip.")
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        Picker("Finger", selection: $finger) {
            ForEach(Self.fingerNames, id: \.key) { Text($0.name).tag($0.key) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .help("The finger to set. Its joint has a yellow dot on the stage.")
        Picker("Joint", selection: $part) {
            Text("Knuckle").tag(1)
            Text("Middle").tag(2)
            Text("End").tag(3)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .help("Which joint of the finger: the knuckle, the middle one, or the one by the tip.")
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
        HStack {
            Button("This joint") { clip.hold.fingers[key] = nil }
                .help("Put this joint back as the grip closes it.")
            Button("Whole hand") { clip.hold.fingers = [:] }
                .help("Put every finger joint of this hand back as the grip closes it.")
        }
        .controlSize(.small)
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
                      let (edits, now) = character.handToRacket(pose, side: side, hold: clip.hold, placed: p, edits: clip.edits(at: self.now(clip)))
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

    /// A clip's video floating over the stage: dragged by its bar to where it's wanted; docked again
    /// beside the stage where there's one stage.
    private func floating(_ item: (index: Int, clip: Clip), width: CGFloat) -> some View {
        let i = item.index
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Capsule().fill(Color.white.opacity(0.5)).frame(width: 28, height: 4)
                Spacer()
                if !(loaded.count > 1 && !together) {
                    Button { videoFloats = false; videoOffsets = [.zero, .zero] } label: { Image(systemName: "pip.enter") }
                        .buttonStyle(.plain)
                        .help("Put the video back beside the 3D.")
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 18)
            .background(Color.black.opacity(0.7))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { drag in
                    let start = videoDragFrom[i] ?? videoOffsets[i]
                    videoDragFrom[i] = start
                    videoOffsets[i] = CGSize(width: start.width + drag.translation.width, height: start.height + drag.translation.height)
                }
                .onEnded { _ in videoDragFrom[i] = nil })
            .help("Drag the video by this bar to put it anywhere over the 3D.")
            video(item).frame(width: width, height: width * 0.6)
        }
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .shadow(radius: 6)
        .offset(videoOffsets[i])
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
                               racket: grips[item.index] == nil ? nil : item.clip.hold)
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
                case .fingers: figure.marked = side.map { ($0 == .left ? "LeftHand" : "RightHand") + finger + "\(part)" }
                case .racket, .look: figure.marked = side.map { $0 == .left ? "LeftHand" : "RightHand" }
                }
                figure.moving = racketMoving
            }
            return figure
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
