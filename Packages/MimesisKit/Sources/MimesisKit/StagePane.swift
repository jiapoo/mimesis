import AreteMedia
import MotionCore
import MotionKit
import SwiftUI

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
    /// Which hand grips in each clip (holds the racket, the bat, the club): chosen by hand, since the
    /// tracking can't tell (on two serves the busier wrist was the tossing one).
    @State private var grips: [BodySide?] = [nil, nil]
    /// How each clip's racket is held, in its gripping hand: the grip (which way the strings face against
    /// the palm) and how the hand holds on.
    @State private var holds: [HandGrip] = [HandGrip(), HandGrip()]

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
                                // Its clip, small, in a corner under the options.
                                .overlay(alignment: .topTrailing) {
                                    video(item)
                                        .frame(width: 200, height: 120)
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        .padding(.top, 52).padding(.trailing, 10)
                                }
                        }
                    }
                    .overlay(alignment: .top) { controls.padding(10) }
                    .overlay(alignment: .bottomLeading) { readings.padding(.leading, 12).padding(.bottom, 150) }
                    .overlay { status }
                } else {
                    HStack(spacing: 1) {
                        // The videos themselves, small: what the 3D was made from.
                        VStack(spacing: 1) { ForEach(items, id: \.index) { video($0) } }
                            .frame(maxWidth: 260)
                        stage(items)
                            .overlay(alignment: .top) { controls.padding(10) }
                            .overlay(alignment: .bottomLeading) { readings.padding(.leading, 12).padding(.bottom, 150) }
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
        MotionStage(figures: figures(items), camera: $camera)
            .background(Color(red: 0.02, green: 0.04, blue: 0.09))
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
                               racket: grips[item.index] == nil ? nil : holds[item.index])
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
                    let style = holds[item.index].style
                    Menu {
                        ForEach(GripStyle.allCases, id: \.self) { choice in
                            Button { holds[item.index].style = choice } label: {
                                if choice == style { Label(choice.name, systemImage: "checkmark") } else { Text(choice.name) }
                            }
                        }
                        #if DEBUG
                        // How the hand holds on (development builds, for now).
                        Divider()
                        Toggle("Trigger finger", isOn: $holds[item.index].triggerFinger)
                            .help("The first finger spread a little up the handle, apart from the others.")
                        Toggle("Thumb along the handle", isOn: $holds[item.index].thumbAlong)
                            .help("The thumb lies along the handle instead of wrapping round it.")
                        Toggle("Firm", isOn: $holds[item.index].firm)
                            .help("Holding tight, as at contact. Off: relaxed, as between strokes, the fingers a little open.")
                        Picker("Hand on the handle", selection: $holds[item.index].chokedUp) {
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
            }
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
        .help("Look at the bodies from here (or drag the stage to look round; pinch to come closer)")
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
