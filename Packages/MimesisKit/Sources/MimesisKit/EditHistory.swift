import AreteMedia
import Foundation
import MotionCore
import MotionKit
import Observation

/// Undo and redo for every edit to the comparison: its segments (their In/Out, sync points, speeds,
/// drawings and overlay placement), adding, renaming and removing them, and what's set by hand in 3D
/// (joints, fingers, the racket and how it looks), and each clip's reel (⌘Z, ⇧⌘Z).
///
/// Rather than each edit saying what it changed, the comparison's edits are looked at a moment after
/// they stop changing (`record`), and the state before is kept. So a sync point dragged across fifty
/// frames is one step to undo, and nothing that edits a clip can forget to be undoable.
@MainActor @Observable
final class EditHistory {
    struct State: Equatable {
        var urls: [URL?]
        var segments: [Segment]
        var index: Int
        /// Each clip's settings by hand in 3D.
        var adjusted: [Adjusted]
    }

    /// What's set by hand in 3D for a clip, as a whole (which layer is set into goes with it, but
    /// choosing another isn't an edit).
    struct Adjusted: Equatable {
        var hold: HandGrip
        var layers: [EditLayer]
        var layer: Int
        var look: RacketLook
        var smooth: Int
        /// The clip's reel (`ReelPlan`); where its views look from isn't an edit, and is left as it is.
        var reel: ReelPlan?
        /// The racket put right by hand (Fix mode).
        var marks: [RacketMark]
        /// The racket's keys set by hand, and the stretches between them made smooth.
        var keys: [RacketKey]
        var smoothFrom: [Double]
        var hiddenKeys: [RacketKey]
        var videoKeys: [Double]
        var drafts: [Double: RigDraft]
        var follow2D: [Double]
        var draftsHidden: [Double: RigDraft]
        var racket3D: RacketPath3D?
        var racket3DSet: [Double: RacketPath3D.Pose]
        var animate: AnimateData
        var detected: [RacketKey]
        var seen: [RacketFinder.Seen]
        var showsFound: Bool
        var hiddenJoints: [HiddenJoints]
        var supports: [SupportStretch]
        var span: ClosedRange<Double>?
        /// The hand that holds the racket, as chosen (Lefty or Righty).
        var hand: BodySide?

        @MainActor init(_ clip: Clip) {
            hand = clip.racketHand
            marks = clip.racketMarks
            keys = clip.racketKeys
            smoothFrom = clip.racketSmoothFrom
            hiddenKeys = clip.racketHiddenKeys
            videoKeys = clip.racketVideoKeys
            drafts = clip.racketDrafts
            follow2D = clip.racket2DFollow
            draftsHidden = clip.racketDraftsHidden
            racket3D = clip.racket3D
            racket3DSet = clip.racket3DSet
            animate = clip.animate
            detected = clip.detectedRacket
            seen = clip.racketSeen
            showsFound = clip.showsFoundRacket
            hiddenJoints = clip.hiddenJoints
            supports = clip.supports
            span = clip.fixSpan
            hold = clip.hold
            layers = clip.layers
            layer = clip.layer
            look = clip.racketLook
            smooth = clip.bodySmooth
            reel = clip.reel
        }

        func same(as other: Adjusted) -> Bool {
            hold == other.hold && layers == other.layers && look == other.look && smooth == other.smooth
                && reel?.withoutCameras == other.reel?.withoutCameras && marks == other.marks && keys == other.keys && smoothFrom == other.smoothFrom && hiddenKeys == other.hiddenKeys && videoKeys == other.videoKeys && drafts == other.drafts && follow2D == other.follow2D && draftsHidden == other.draftsHidden && racket3D == other.racket3D && racket3DSet == other.racket3DSet && animate == other.animate && detected == other.detected && seen == other.seen && showsFound == other.showsFound && hiddenJoints == other.hiddenJoints && supports == other.supports && span == other.span && hand == other.hand
        }

        @MainActor func apply(to clip: Clip) {
            if clip.racketMarks != marks { clip.racketMarks = marks }
            if clip.racketKeys != keys { clip.racketKeys = keys }
            if clip.racketSmoothFrom != smoothFrom { clip.racketSmoothFrom = smoothFrom }
            if clip.racketHiddenKeys != hiddenKeys { clip.racketHiddenKeys = hiddenKeys }
            if clip.racketVideoKeys != videoKeys { clip.racketVideoKeys = videoKeys }
            if clip.racketDrafts != drafts { clip.racketDrafts = drafts }
            if clip.racket2DFollow != follow2D { clip.racket2DFollow = follow2D }
            if clip.racketDraftsHidden != draftsHidden { clip.racketDraftsHidden = draftsHidden }
            if clip.racket3D != racket3D { clip.racket3D = racket3D }
            if clip.racket3DSet != racket3DSet { clip.racket3DSet = racket3DSet }
            if clip.animate != animate { clip.animate = animate }
            if clip.detectedRacket != detected { clip.detectedRacket = detected }
            if clip.racketSeen != seen { clip.racketSeen = seen }
            if clip.showsFoundRacket != showsFound { clip.showsFoundRacket = showsFound }
            if clip.hiddenJoints != hiddenJoints { clip.hiddenJoints = hiddenJoints }
            if clip.supports != supports { clip.supports = supports }
            if clip.fixSpan != span { clip.fixSpan = span }
            if clip.racketHand != hand { clip.racketHand = hand }
            clip.hold = hold
            clip.layers = layers
            clip.layer = layer
            clip.racketLook = look
            clip.bodySmooth = smooth
            // (The reel's views stay where they're looking now.)
            if let plan = reel, let shown = clip.reel {
                clip.reel = plan.looking(as: shown)
            } else {
                clip.reel = reel
            }
        }
    }

    private var undos: [State] = []
    private var redos: [State] = []
    private var current: State?
    /// Set while an undo or redo puts a state back, so recording it isn't a new edit.
    private var restoring: State?

    /// Goes up with every change to what a project saves (an edit, an undo or redo, another video):
    /// compared with its value at the last save, it says whether there's anything to save.
    private(set) var revision = 0

    var canUndo: Bool { !undos.isEmpty }
    var canRedo: Bool { !redos.isEmpty }

    static func state(of comparison: Comparison) -> State {
        comparison.storeSegment()
        return State(urls: comparison.clips.map(\.url), segments: comparison.segments, index: comparison.segmentIndex,
                     adjusted: comparison.clips.map(Adjusted.init))
    }

    /// Notes the comparison as it is now: after an edit, the state before it can be undone.
    func record(_ comparison: Comparison) {
        let now = Self.state(of: comparison)
        defer { current = now }
        if let restoring, restoring == now {
            self.restoring = nil
            return
        }
        guard let before = current, before != now else { return }
        // Another video opened: its edits are a fresh start.
        if before.urls != now.urls {
            undos.removeAll()
            redos.removeAll()
            revision += 1
            return
        }
        // Only another segment chosen: nothing to undo.
        if before.segments == now.segments && zip(before.adjusted, now.adjusted).allSatisfy({ $0.same(as: $1) }) { return }
        undos.append(before)
        if undos.count > 200 { undos.removeFirst() }
        redos.removeAll()
        revision += 1
    }

    func undo(_ comparison: Comparison) {
        // An edit not yet recorded is the one to undo.
        record(comparison)
        guard let state = undos.popLast() else { return }
        redos.append(Self.state(of: comparison))
        apply(state, to: comparison)
    }

    func redo(_ comparison: Comparison) {
        record(comparison)
        guard let state = redos.popLast() else { return }
        undos.append(Self.state(of: comparison))
        apply(state, to: comparison)
    }

    private func apply(_ state: State, to comparison: Comparison) {
        guard state.urls == comparison.clips.map(\.url) else { return }
        restoring = state
        current = state
        revision += 1
        comparison.segments = state.segments
        for (clip, adjusted) in zip(comparison.clips, state.adjusted) { adjusted.apply(to: clip) }
        // (Which clip is on top is the comparison's, kept in every segment alike.)
        if let top = state.segments.first?.placement.top { comparison.overlayTop = top }
        comparison.loadSegment(min(state.index, state.segments.count - 1))
    }
}
