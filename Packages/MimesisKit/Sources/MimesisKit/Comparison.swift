import AreteMedia
import MotionCore
import MotionKit
import Foundation
import Observation
import simd

/// One side of a comparison: a video, how it's trimmed, its sync points, its speed, and how it's shown.
@MainActor @Observable
public final class Clip {
    public let engine = VideoEngine()
    public private(set) var url: URL?
    /// Notes pinned to frames (the chosen segment's).
    public var notes: [FrameNote] = []
    /// The notes to show at the playhead.
    var visibleNotes: [FrameNote] {
        let now = engine.currentTime
        return notes.filter { abs($0.time - now) <= max(FrameNote.reach, frameLength) }
    }
    /// The body followed through the clip's stretch, once asked for (not saved: it's found again), and
    /// whether its skeleton shows over the video.
    var poseTrack: PoseTrack?
    /// The body followed in 3D through the clip's stretch (the 3D layout).
    var motion: MotionTrack?
    /// The hand that holds the racket, where the movement says (see `StoredMotion.racketHand`).
    var racketHand: BodySide?
    /// While its racket is being put right (Fix mode): its marks shown on the timeline, with the frames
    /// the solver's unsure of (not kept).
    var fixShown = false
    /// Where the swing being put right starts and ends (Fix mode), without cutting the video: nil, the segment.
    var fixSpan: ClosedRange<Double>?
    var fixUnsure: [Double] = []
    /// Frames whose racket's been put right on the video and not finished yet (Fix mode), kept with the
    /// racket's file.
    var racketDrafts: [Double: RigDraft] = [:]
    var fixDrafts: [Double] { racketDrafts.keys.sorted() }
    /// The 2D keys whose stretch to the next follows what was detected (bent through both keys); the rest
    /// go smoothly through the keys alone. Kept.
    var racket2DFollow: [Double] = []
    /// 2D keys hidden from the Keys list: kept as drawn, left out of the racket on the video. Kept.
    var racketDraftsHidden: [Double: RigDraft] = [:]
    /// The racket's own 3D movement worked out from the racket on the video alone (Fix's Finish 3D), not
    /// on the body: kept, to build on (the body joined to it later).
    var racket3D: RacketPath3D?
    /// Frames of that movement set in 3D by hand (the stage's space): kept as set, the 2D keys not touched.
    var racket3DSet: [Double: RacketPath3D.Pose] = [:]
    /// Animate's own: eases, contact, phases, layer mix, the stretch held (`AnimateData`).
    var animate = AnimateData()
    /// Feet planted's shifts, worked out once for the clip's movement (`plantOffset`).
    @ObservationIgnored var plantCache: (key: String, shifts: [(time: Double, by: Vec3)]) = ("", [])
    /// The 2D keys as they were when the racket's own 3D was last worked out (not kept).
    var fixPathDone: [Double: RigDraft]?
    /// The 2D keys as they were when the in-betweens were last worked out (Fix's Finish), and when the 3D
    /// was last made from them (Make 3D): those changed since are marked so (not kept).
    var fix2DDone: [Double: RigDraft] = [:]
    var fix3DDone: [Double: RigDraft] = [:]
    /// How far the 3D Make 3D made lands from each 2D key: the most any of its points (handle, top,
    /// bottom) is off on the picture, in its pixels, and how far the hand's left from the handle, in
    /// metres (where the arm couldn't reach it, or a joint you set kept it) (not kept).
    var fix3DError: [Double: (pixels: Float, gap: Float)] = [:]
    /// The layer Make 3D works out (the arm brought to the racket at each 2D key): made again each time,
    /// on top of the layers set by hand, never mixed with them.
    static let madeLayer = "Made from 2D"
    /// The layers set by hand (not Make 3D's).
    var userLayers: [EditLayer] { layers.filter { $0.name != Clip.madeLayer } }
    /// The frames with joints set by hand when the racket was last worked out with the body (Fix's
    /// Update): others are new since (not kept).
    var fixBodyDone: [Double] = []
    /// How the racket is held in 3D: the grip, how the hand holds on, and finger joints set by hand.
    /// Kept in the project apart from the movement (`StoredAdjustments`).
    var hold = HandGrip()
    /// What was set by hand in 3D at moments of the clip, in layers (`EditLayer`): joints turned, the
    /// racket turned, moved and sized. Between moments each swings smoothly from one to the next; layers
    /// can be turned off to compare. Kept with `hold`; the movement found is never changed.
    var layers: [EditLayer] = []
    /// The layer what's set by hand goes into.
    var layer = 0
    /// How the racket looks: its colours, and what's painted on its strings.
    var racketLook = RacketLook()
    /// How much more the body's movement is smoothed by hand, on top of how it's steadied (0: not).
    var bodySmooth = 0
    /// The reel made from this clip's 3D (`ReelPlan`): nil until one's begun. Kept in a file of its own (`StoredReel`).
    var reel: ReelPlan?

    /// The racket detected in the video (`RacketFinder`, put right by the marks), moment by moment:
    /// kept apart from what's set by hand (in a file of its own).
    var detectedRacket: [RacketKey] = [] { didSet { combineRacket() } }
    /// The racket's keys set by hand (Fix mode), as in an animation: the frames between computed from
    /// what was detected (`RacketKey.combined`).
    var racketKeys: [RacketKey] = [] {
        didSet {
            // (A new key's stretch to the next goes smoothly, unless it's set to follow what was detected.)
            let added = racketKeys.map(\.time).filter { t in !oldValue.contains { abs($0.time - t) < 1e-6 } && !racketSmoothFrom.contains { abs($0 - t) < 1e-6 } }
            if !added.isEmpty { racketSmoothFrom = (racketSmoothFrom + added).sorted() } else { combineRacket() }
        }
    }
    /// The keys made on the video (Fix's Edit on video), by their times: the rest were set in 3D.
    var racketVideoKeys: [Double] = []
    /// The keys whose stretch to the next goes smoothly through the keys alone (not following what was detected).
    var racketSmoothFrom: [Double] = [] { didSet { combineRacket() } }
    /// Keys hidden (Fix mode's Keys list): kept to show again, but the path goes from the key before to
    /// the key after as if they weren't there.
    var racketHiddenKeys: [RacketKey] = []
    /// Joints' keys hidden (Fix mode's Keys list): kept to show again, out of their stretches meanwhile.
    var hiddenJoints: [HiddenJoints] = []
    /// Where the other hand's on the racket (from when to when), its place and fingers set once for each.
    var supports: [SupportStretch] = []
    /// The racket as shown: what was detected, through the keys; shown under what's set in layers, and
    /// only while `showsFoundRacket`.
    private(set) var foundRacket: [RacketKey] = []
    private func combineRacket() {
        foundRacket = racketKeys.isEmpty ? detectedRacket : RacketKey.combined(detected: detectedRacket, keys: racketKeys, smoothFrom: racketSmoothFrom)
    }
    var showsFoundRacket = true
    /// What the finder saw, frame by frame: to work the racket out again round the marks set by hand.
    var racketSeen: [RacketFinder.Seen] = []
    /// Frames of the racket put right by hand (Fix mode, `docs/fix-mode.md`): labels to train on.
    var racketMarks: [RacketMark] = []

    /// The joints turned by hand at `time`, every layer that's on stacked.
    func edits(at time: Double) -> JointEdits {
        let edits = layers.edits(at: time)
        // (Your layers counted less in Animate: each turn eased back towards none, the AI's body.)
        guard animate.mix < 0.999 else { return edits }
        let w = Float(max(0, animate.mix))
        return edits.mapValues { simd_slerp(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), $0, w) }
    }

    /// The racket at `time`: as set by hand where a layer sets it, else as found in the video (while
    /// that shows), else nil (as the grip holds it).
    func racket(at time: Double) -> RacketPlacement? {
        var placed = layers.racket(at: time) ?? (showsFoundRacket && !foundRacket.isEmpty ? RacketPlacement.at(time, keys: foundRacket) : nil)
        placed?.keepsBody = keepsBody
        return placed
    }

    /// The body's been set by hand (joints set in 3D): a racket's put in its hand
    /// as the body has it, the arm moved no more than a touch to hold it (`RacketPlacement.keepsBody`).
    var keepsBody: Bool {
        userLayers.contains { !$0.joints.isEmpty || !$0.spans.isEmpty }
    }
    public var showsSkeleton = false
    /// The video this clip showed before it was edited (turned, cropped, trimmed), to go back to.
    public var beforeEdit: URL?

    /// The trim, in the clip's own seconds. `trimEnd` nil is the clip's end.
    public var trimStart: Double = 0 { didSet { applyBounds() } }
    public var trimEnd: Double? { didSet { applyBounds() } }
    /// Moments inside the segment that line up with the other clip's, in order (e.g. racket drop,
    /// contact): each phase between them is matched to the other clip's. Sorted.
    public var syncs: [Double] = []
    /// This clip's speed while linked, set by hand; nil plays at the speed that matches the other clip
    /// (see `Segment`).
    public var speed: Double?
    /// Zoom (1 is the whole frame) and pan, in points; only how it's shown.
    public var zoom: CGFloat = 1
    public var pan: CGSize = .zero
    /// Lines, arrows, circles and angles drawn on the clip.
    public var drawings: [Drawing] = []
    /// The player cut out of this clip for the overlay, once asked for (not saved: it's made again).
    public private(set) var cutout: Cutout?

    public init() {
        engine.isMuted = true
        watchPlaying()
    }

    public var isLoaded: Bool { url != nil }
    public var name: String { url?.deletingPathExtension().lastPathComponent ?? "" }
    public var end: Double { trimEnd ?? engine.duration }
    /// The sync point at the playhead (within half a frame), if any.
    public var syncHere: Int? {
        syncs.firstIndex { abs($0 - engine.currentTime) <= frameLength / 2 }
    }
    /// One frame, in the clip's own seconds.
    public var frameLength: Double { 1 / Double(engine.fps > 0 ? engine.fps : 30) }

    public func open(_ newURL: URL) async {
        url?.stopAccessingSecurityScopedResource()
        _ = newURL.startAccessingSecurityScopedResource()
        engine.cleanup()
        url = newURL
        poseTrack?.cancel()
        poseTrack = nil
        showsSkeleton = false
        beforeEdit = nil
        trimStart = 0
        trimEnd = nil
        syncs = []
        speed = nil
        zoom = 1
        pan = .zero
        drawings = []
        notes = []
        dropCutout()
        await engine.loadVideo(url: newURL)
    }

    public func close() {
        dropCutout()
        engine.cleanup()
        url?.stopAccessingSecurityScopedResource()
        url = nil
    }

    /// Trim start or end at the playhead.
    public func setTrimStart() {
        trimStart = min(engine.currentTime, end - frameLength)
        syncs.removeAll { $0 < trimStart }
    }

    public func setTrimEnd() {
        let at = max(engine.currentTime, trimStart + frameLength)
        trimEnd = at >= engine.duration - 0.01 ? nil : at
        syncs.removeAll { $0 > end }
    }

    public func clearTrim() {
        trimStart = 0
        trimEnd = nil
    }

    public func clearTrimStart() { trimStart = 0 }
    public func clearTrimEnd() { trimEnd = nil }

    /// Adds a sync point at the playhead, or removes the one that's there.
    public func toggleSync() {
        if let here = syncHere {
            syncs.remove(at: here)
        } else {
            syncs.append(min(max(engine.currentTime, trimStart), end))
            syncs.sort()
        }
    }

    public func toggleMirror() {
        Task { await engine.setMirror(horizontal: !engine.mirroredHorizontally, vertical: false) }
    }

    /// Starts cutting the player out of the trimmed clip, for the overlay: from the saved copy when
    /// there is one, unless `fresh`; then picks the player tapped at `pickAt`, if given.
    public func makeCutout(fresh: Bool = false, pickAt: (time: Double, point: CGPoint)? = nil) {
        dropCutout()
        cutout = Cutout(clip: self, fresh: fresh, pickAt: pickAt)
    }

    public func dropCutout() {
        cutout?.cancel()
        cutout = nil
    }

    public func resetView() {
        zoom = 1
        pan = .zero
    }

    /// The trim holds only while playing (from In to Out, looping). Paused, the playhead goes anywhere,
    /// so In and Out can be moved: the engine would otherwise keep every seek and step inside them.
    private func applyBounds() {
        guard engine.isPlaying else { return }
        engine.setPlaybackBounds(trimStart...max(trimStart, end))
    }

    private func watchPlaying() {
        withObservationTracking {
            _ = engine.isPlaying
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.playingChanged()
                self.watchPlaying()
            }
        }
    }

    private func playingChanged() {
        if engine.isPlaying {
            applyBounds()
            // Played from outside the trim: from In.
            if engine.currentTime < trimStart - 0.05 || engine.currentTime > end + 0.05 {
                Task { await engine.seekToTime(trimStart) }
            }
        } else {
            // Not straight away: a loop pauses for a moment at Out on its way back to In.
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                if !engine.isPlaying { engine.setPlaybackBounds(nil) }
            }
        }
    }
}

/// Two clips side by side: each played on its own, or linked so they play and step together,
/// lined up at their sync points and each at its own speed.
@MainActor @Observable
public final class Comparison {
    public enum Layout: String, CaseIterable, Identifiable {
        case both, left, right, overlay
        public var id: Self { self }
        public var title: String {
            switch self {
            case .both: String(localized: "Both")
            case .left: String(localized: "Left")
            case .right: String(localized: "Right")
            case .overlay: String(localized: "Overlay")
            }
        }
    }

    public private(set) var clips = [Clip(), Clip()]

    /// Swaps the two videos: A becomes B and B becomes A, each with everything that's its own (In/Out,
    /// sync points, speed, drawings, cutout) in every segment. The same video stays selected, and the
    /// same one stays on top in the overlay, so drawings made there are still right.
    public func swapClips() {
        let wasLinked = linked
        if wasLinked { pause() }
        storeSegment()
        clips.swapAt(0, 1)
        takes.swapAt(0, 1)
        takeIndex.swapAt(0, 1)
        for at in segments.indices {
            segments[at].parts.swapAt(0, 1)
            segments[at].placement.top = 1 - segments[at].placement.top
        }
        focus = 1 - focus
        if layout == .left { layout = .right } else if layout == .right { layout = .left }
        overlayTop = 1 - overlayTop
        if drawing == .clip(0) { drawing = .clip(1) } else if drawing == .clip(1) { drawing = .clip(0) }
        if wasLinked { Task { await seek(to: position) } }
    }
    /// Each clip's takes (see `Take`): empty until a second video is added to it; and the one showing.
    public internal(set) var takes: [[Take]] = [[], []]
    public internal(set) var takeIndex = [0, 0]
    /// The segments (see `Segment`); the clips show `segments[segmentIndex]`.
    public internal(set) var segments = [Segment(name: String(localized: "Segment 1"))]
    public internal(set) var segmentIndex = 0
    public var layout: Layout = .both {
        didSet {
            // Leaving the overlay: the cutouts let go of their players now, before the clips show side
            // by side, so an HDR clip isn't seen too bright for a moment (see `CutoutRenderer.detach`).
            if oldValue == .overlay, layout != .overlay {
                for clip in clips { clip.cutout?.renderer.detach() }
            }
        }
    }
    /// The bodies in 3D in place of the videos (on trial), as the layout shows them: A | B a stage
    /// each, A or B alone, the overlay one standing in the other.
    public var in3D = false
    /// A reel being made in the 3D (`ReelPlan`): it has its own timeline, so the comparison's steps aside.
    var inReel = false

    /// How A and B are laid out when both show (the videos, and the bodies in 3D apart): side by side,
    /// one above the other, or (nil, until chosen) by the window's shape.
    public enum Arrangement: String, Sendable { case sideBySide, stacked }
    public var arrangement: Arrangement?

    /// Whether A is above B, in a space this wide.
    func stacksPanes(wide: Bool) -> Bool {
        #if os(iOS)
        // (An iPhone or iPad arranges them itself, by which way it's held.)
        return !wide
        #else
        return arrangement.map { $0 == .stacked } ?? !wide
        #endif
    }

    /// Which pane the keys and the shared controls act on while not linked.
    public var focus = 0

    /// The clip picked out on screen (ringed, its own tools in the panel). None while linked ("A+B"):
    /// then both are one, nothing is dimmed, and the controls move both.
    public var selected: Clip? { linked ? nil : focused }

    // MARK: Drawing

    public enum DrawTarget: Equatable {
        case clip(Int)
        /// Both clips at once (linked, or both watched), from the one Draw button in the panel.
        case both
    }

    /// What's being drawn on, if anything.
    public var drawing: DrawTarget?
    /// Text is being typed (a name or a note in the sidebar): the keys type, they don't play or mark.
    var typing = false
    /// Undo and redo taken first by what's being edited apart from the history (Fix mode's edits on the
    /// video, before they're applied): true when it took it.
    @ObservationIgnored var localUndo: ((_ redo: Bool) -> Bool)?
    /// The playing keys (space, , . and the arrows) taken by what's being edited (Fix mode's edits on the video).
    var keysTaken = false

    /// Undo: what's being edited apart first, else the history's last step.
    func undo() { if localUndo?(false) != true { history.undo(self) } }
    /// Redo: what's being edited apart first, else the history's next step.
    func redo() { if localUndo?(true) != true { history.redo(self) } }
    let pen = Pen()
    /// The joint angles written on the skeletons.
    var skeletonAngles = JointAngle.usual
    /// The angle graphed in the sidebar.
    var graphAngle = JointAngle.rightElbow
    let history = EditHistory()
    let overlayUI = OverlayUI()

    public func isDrawing(on clip: Clip) -> Bool {
        switch drawing {
        case .both: true
        case .clip(let index): clips[index] === clip
        case nil: false
        }
    }

    /// One Draw button, in the bar, for every clip on screen: no clip has a Draw button of its own.
    public var drawsTogether: Bool { true }

    /// Plays round and round: at the end, back to the start and on. Off, play stops at the end.
    public var loops = UserDefaults.standard.object(forKey: "loops") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(loops, forKey: "loops")
            for clip in clips { clip.engine.loopPlayback = loops && !linked }
        }
    }

    public func toggleDrawingBoth() {
        if drawing == .both {
            drawing = nil
        } else {
            linked ? pause() : clips.forEach { $0.engine.pause() }
            drawing = .both
        }
    }

    // MARK: Overlay

    /// The clip drawn on top in the overlay (0 is A, 1 is B); the other is underneath.
    public var overlayTop = 1
    /// How see-through the top clip is (0 hidden, 1 solid).
    public var overlayOpacity = 0.5
    /// Where the top clip sits over the other, as a share of the picture underneath (0, 0 is centred).
    public var overlayOffset: CGSize = .zero
    /// The top clip's size against the picture underneath (1 fits it).
    public var overlayScale: CGFloat = 1
    /// The top clip turned about its centre, in degrees clockwise (for a camera that wasn't level).
    public var overlayRotation: Double = 0

    public func resetOverlay() {
        overlayOffset = .zero
        overlayScale = 1
        overlayRotation = 0
    }

    /// Linked: one play button, one timeline; both clips move together.
    public var linked = false {
        didSet {
            guard linked != oldValue else { return }
            for clip in clips {
                clip.engine.pause()
                // Linked play loops the shared span itself; on their own, each clip loops.
                clip.engine.loopPlayback = loops && !linked
            }
            stopTicker()
            isPlaying = false
            drawing = nil
            // Linking goes to the sync point: where the two line up, and where play starts.
            if linked { Task { await seek(to: loopStart) } }
        }
    }

    /// The speed both clips play at while linked, on top of each one's own speed (0.25× for slow motion).
    public var linkedSpeed: Double = 1 {
        didSet { if isPlaying { applyRates() } }
    }

    /// The linked speed up or down by `delta`, to the nearest 0.1×, within 0.1×–2× (as a single clip's
    /// speed keys do).
    public func nudgeLinkedSpeed(_ delta: Double) {
        linkedSpeed = min(2, max(0.1, ((linkedSpeed + delta) * 10).rounded() / 10))
    }

    public private(set) var isPlaying = false
    private var ticker: Task<Void, Never>?

    public init() {}

    /// The clips shown, and opened.
    public var shown: [Clip] {
        switch layout {
        case .both: clips.filter(\.isLoaded)
        case .left: clips[0].isLoaded ? [clips[0]] : []
        case .right: clips[1].isLoaded ? [clips[1]] : []
        case .overlay: clips.filter(\.isLoaded)
        }
    }

    public var canLink: Bool { clips.allSatisfy(\.isLoaded) }

    // MARK: - The linked timeline
    //
    // Time on it is seconds on screen (at 1×) from the segment's start. Each clip follows a warp
    // through the moments that line up: the starts, the sync points, and the ends (see `Segment`).

    var a: Clip { clips[0] }
    var b: Clip { clips[1] }

    private func side(_ clip: Clip) -> SegmentSide {
        // (With no Out set, the clip's own end: the two always end together.)
        SegmentSide(start: clip.trimStart, end: clip.trimEnd ?? (clip.engine.duration > 0 ? clip.engine.duration : nil), keys: clip.syncs,
                    speed: clip.speed)
    }

    func warp(_ clip: Clip) -> Warp {
        let pair = Warp.pair(side(a), side(b), base: SyncBase.chosen)
        return clip === a ? pair.a : pair.b
    }

    /// The clip's own time at `u`, never past its Out (or its end): the linked span runs as long as
    /// the longer clip, and the shorter one waits on its last frame.
    public func clipTime(_ clip: Clip, at u: Double) -> Double {
        min(max(warp(clip).time(at: u), clip.trimStart), clip.end)
    }

    /// The one clip shown, where the layout shows one (A or B alone, the videos or in 3D): the linked
    /// timeline is then its own span, so play stops at its end rather than running on for the other.
    private var alone: Clip? { layout == .left ? a : layout == .right ? b : nil }

    /// The clip that runs to the end of the linked span (the longer one, or the one shown alone): the
    /// timeline is read from it, and the other is kept in line with it.
    var lead: Clip {
        if let alone { return alone }
        return warp(b).u(at: b.end) > warp(a).u(at: a.end) + 0.0005 ? b : a
    }

    private var follower: Clip { lead === a ? b : a }

    /// The clip has reached its Out (or its end) at `u`: it waits there while the other plays on.
    private func waiting(_ clip: Clip, at u: Double) -> Bool {
        warp(clip).time(at: u) >= clip.end - clip.frameLength / 2
    }

    /// Where on the linked timeline `clip` shows its own time `t`: the inverse of `clipTime`.
    public func linkedTime(of clip: Clip, at t: Double) -> Double {
        warp(clip).u(at: t)
    }

    /// Where the linked timeline is, read from the clip that runs to its end.
    public var position: Double {
        let lead = lead
        return warp(lead).u(at: lead.engine.currentTime)
    }

    /// The linked span: from the two starts to the end of the longer clip's stretch (one clip shown
    /// alone: its own stretch).
    public var range: ClosedRange<Double> {
        guard a.isLoaded, b.isLoaded else { return 0...0 }
        let wa = warp(a), wb = warp(b)
        if let alone {
            let w = alone === a ? wa : wb
            let low = w.u(at: alone.trimStart)
            return low...max(low, w.u(at: alone.end))
        }
        let low = max(wa.u(at: a.trimStart), wb.u(at: b.trimStart))
        let high = max(wa.u(at: a.end), wb.u(at: b.end))
        return low...max(low, high)
    }

    /// Which phase the playhead is in (1-based) and how many there are, when sync points split the segment.
    public var section: (index: Int, count: Int)? {
        let w = [warp(a), warp(b)].max { $0.u.count < $1.u.count }!
        guard w.u.count > 2 else { return nil }
        let u = position
        guard u >= w.u[0], u <= w.u[w.u.count - 1] else { return nil }
        let index = (w.u.lastIndex { $0 <= u } ?? 0) + 1
        return (min(index, w.u.count - 1), w.u.count - 1)
    }

    /// How fast a clip is playing where the playhead is (before the playback speed).
    public func pace(of clip: Clip) -> Double {
        warp(clip).slope(at: position)
    }

    /// The smallest step that still moves a clip by a frame.
    private var frameStep: Double {
        let u = position
        return min(a.frameLength / max(0.01, warp(a).slope(at: u)), b.frameLength / max(0.01, warp(b).slope(at: u)))
    }

    public func seek(to u: Double) async {
        let u = min(max(u, range.lowerBound), range.upperBound)
        // Both seeks at once, then wait for both.
        let seeks = clips.map { clip in
            let time = clipTime(clip, at: u)
            return Task { await clip.engine.seekToTime(time) }
        }
        for seek in seeks { await seek.value }
    }

    /// While scrubbing: quick, roughly placed frames.
    public func scrub(to u: Double) {
        let u = min(max(u, range.lowerBound), range.upperBound)
        for clip in clips { clip.engine.seekFast(clipTime(clip, at: u)) }
    }

    /// The clip the shared controls act on while not linked.
    /// A only or B only on screen: that one. Both: the one last tapped (or the one that's open).
    public var focused: Clip? {
        switch layout {
        case .left: return clips[0].isLoaded ? clips[0] : nil
        case .right: return clips[1].isLoaded ? clips[1] : nil
        default:
            return clips.indices.contains(focus) && clips[focus].isLoaded ? clips[focus] : clips.first(where: \.isLoaded)
        }
    }

    /// Frame steps: both clips while linked, else the focused one.
    public func step(_ frames: Int) {
        guard linked else {
            guard let clip = focused else { return }
            clip.engine.pause()
            let target = clip.engine.currentTime + Double(frames) * clip.frameLength
            Task { await clip.engine.seekToTime(target) }
            return
        }
        pause()
        let target = position + Double(frames) * frameStep
        Task { await seek(to: target) }
    }

    // MARK: - Playing

    public func togglePlay() {
        if linked {
            isPlaying ? pause() : play()
        } else if let clip = focused {
            // The focused clip only: the other keeps doing what it was doing.
            clip.engine.loopPlayback = loops
            clip.engine.togglePlayPause()
        }
    }

    /// Playing: both while linked, else the focused clip (what the play button shows).
    public var anyPlaying: Bool {
        if linked { return isPlaying }
        return focused?.engine.isPlaying ?? false
    }

    public func play() {
        guard linked, canLink else { return }
        isPlaying = true
        Task {
            // From the start again when at the end; and always from lined-up frames.
            let from = position >= range.upperBound - frameStep ? loopStart : position
            await seek(to: from)
            guard isPlaying else { return }
            applyRates()
            for clip in clips {
                clip.engine.loopPlayback = false
                if !waiting(clip, at: from) { clip.engine.play() }
            }
            startTicker()
        }
    }

    /// Pauses, and puts the clips back on exactly matching frames.
    public func pause() {
        guard linked else { return }
        let wasPlaying = isPlaying
        isPlaying = false
        stopTicker()
        for clip in clips { clip.engine.pause() }
        if wasPlaying { Task { await seek(to: position) } }
    }

    /// Where a clip's player really is right now (the engine's own time is only refreshed now and then,
    /// too coarse to compare two players by).
    private func liveTime(_ clip: Clip) -> Double {
        guard let time = clip.engine.player?.currentTime().seconds, time.isFinite else { return clip.engine.currentTime }
        return time
    }

    /// A at its own speed; B at its speed for the section the playhead is in, a touch faster or slower
    /// (`nudge`, a share of its speed) while it's catching up with A.
    private func applyRates(at u: Double? = nil, nudge: Double = 0) {
        let u = u ?? position
        let follower = follower
        for clip in clips {
            var rate = warp(clip).slope(at: u) * linkedSpeed
            if clip === follower { rate *= 1 + nudge }
            let speed = Float(min(8, max(0.05, rate)))
            if abs(clip.engine.playbackSpeed - speed) > 0.002 { clip.engine.playbackSpeed = speed }
        }
    }

    /// While linked and playing: loops at the end of the span both cover, changes B's speed as it enters
    /// each section, and keeps B in line with A.
    ///
    /// B is kept in line by playing it very slightly faster or slower until it's back (never seen), not
    /// by jumping it to the right frame: each jump made B stutter, and they came often, because the two
    /// clips were compared by times that are only refreshed a few times a second. A jump is kept for
    /// when B is far out (a hiccup in decoding).
    private func startTicker() {
        stopTicker()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, self.isPlaying else { return }
                let lead = self.lead
                let u = self.warp(lead).u(at: self.liveTime(lead))
                if u >= self.range.upperBound - self.frameStep {
                    for clip in self.clips { clip.engine.pause() }
                    // Not looping: stop on the last frames.
                    guard self.loops else {
                        self.isPlaying = false
                        await self.seek(to: self.range.upperBound)
                        return
                    }
                    await self.seek(to: self.loopStart)
                    guard self.isPlaying else { return }
                    self.applyRates()
                    for clip in self.clips { clip.engine.play() }
                    continue
                }
                let follower = self.follower
                // The shorter clip has reached its Out: it waits there, on that frame.
                if self.waiting(follower, at: u) {
                    if follower.engine.isPlaying { follower.engine.pause() }
                    self.applyRates(at: u)
                    continue
                }
                // How far B is ahead of where it should be, in its own seconds.
                let drift = self.liveTime(follower) - self.clipTime(follower, at: u)
                let frame = follower.frameLength
                if abs(drift) > max(0.25, 8 * frame) {
                    follower.engine.seekFast(self.clipTime(follower, at: u))
                    self.applyRates(at: u)
                } else if abs(drift) > frame * 0.5 {
                    // Close the gap over about half a second, by at most 6 % of its speed.
                    let slope = max(0.05, self.warp(follower).slope(at: u) * self.linkedSpeed)
                    self.applyRates(at: u, nudge: min(0.06, max(-0.06, -drift / 0.5 / slope)))
                } else {
                    self.applyRates(at: u)
                }
            }
        }
    }

    /// Where linked play starts and loops from: the segment's start.
    public var loopStart: Double { range.lowerBound }

    private func stopTicker() {
        ticker?.cancel()
        ticker = nil
    }
}

/// A piecewise-straight map from linked time `u` to a clip's own time `t`, through matching points.
/// Outside the first and last point it runs at `outside` (the clip's own speed).
struct Warp {
    let u: [Double]
    let t: [Double]
    let outside: Double

    func time(at value: Double) -> Double {
        guard let first = u.first, let last = u.last else { return value * outside }
        if value <= first { return t[0] + (value - first) * outside }
        if value >= last { return t[t.count - 1] + (value - last) * outside }
        let i = (u.lastIndex { $0 <= value } ?? 0)
        let share = (value - u[i]) / (u[i + 1] - u[i])
        return t[i] + share * (t[i + 1] - t[i])
    }

    func u(at time: Double) -> Double {
        guard let first = t.first, let last = t.last else { return time / outside }
        if time <= first { return u[0] + (time - first) / outside }
        if time >= last { return u[u.count - 1] + (time - last) / outside }
        let i = (t.lastIndex { $0 <= time } ?? 0)
        let share = (time - t[i]) / (t[i + 1] - t[i])
        return u[i] + share * (u[i + 1] - u[i])
    }

    /// Clip seconds per second of linked time at `value`: the speed the clip plays at there.
    func slope(at value: Double) -> Double {
        guard u.count > 1, let first = u.first, let last = u.last, value >= first, value < last else { return outside }
        let i = (u.lastIndex { $0 <= value } ?? 0)
        return (t[i + 1] - t[i]) / (u[i + 1] - u[i])
    }
}
