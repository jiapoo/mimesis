import AreteMedia
import AVFoundation
import MotionCore
import MotionKit
import SwiftUI
import os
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
    /// The point on the body being moved (its joint's whole name): dragging it turns the joint before it.
    @State private var bodyPoint: String?
    /// The stretch of the clip chosen to set the joints in (`JointSpan`), in the layer set into.
    @State private var spanID: UUID?
    /// The handles over what's chosen (the racket, or a joint): arrows to move it, rings to turn it, or
    /// both; along the stage's axes, or its own.
    @AppStorage("stageShowsGizmo") private var showsGizmo = true
    @AppStorage("stageGizmoLocal") private var localAxes = false
    /// How big the handle is drawn, in points from its middle to an arrow's tip.
    @AppStorage("stageGizmoSize") private var gizmoSize = 160.0
    /// How long a new stretch is made, in seconds.
    @AppStorage("stageStretchSeconds") private var stretchLength = 0.5
    /// The hand the shapes go to (the one that doesn't hold the racket).
    @State private var gestureHand = BodySide.left
    /// The clip's player cut out, over the stage: to set the body and racket against.
    @AppStorage("stageShowsReference") private var showsReference = false
    @State private var referenceOffset = CGSize.zero
    @State private var referenceWidth: CGFloat = 420
    @AppStorage("stageReferenceOpacity") private var referenceOpacity = 0.5
    @State private var referenceDragFrom: CGSize?
    @State private var referenceSizeFrom: CGFloat?
    /// Each clip's saved view for its reference (by the video's file name), as JSON.
    @AppStorage("stageReferenceViews") private var savedViewsJSON = ""
    /// What was set when a drag on a handle began: the joints then, and the racket.
    @State private var gizmoFrom: (edits: JointEdits, placed: RacketPlacement?)?
    /// The racket being dragged: shown where it's put even if that's in the body, until let go.
    @State private var racketMoving = false
    /// The clip whose racket is being found in the video (`findRacket`) and how far through, while it
    /// looks; what was found, said for a while after.
    @State private var finding: (index: Int, done: Double)?
    @State private var findTask: Task<Void, Never>?
    @State private var findNote: String?
    #if DEBUG
    /// Fix mode (`docs/fix-mode.md`): the clip whose racket is being put right by hand, what the solver
    /// made of it, the frame shown big, and whether it's working it out again.
    @State private var fixing: Int?
    @State private var fixSolve: RacketSolve?
    @State private var fixPicture: (time: Double, image: CGImage)?
    @State private var fixWorking = false
    /// Drawing the racket's head in 3D (Fix mode): a drag on the stage draws, Option-drag turns the view.
    @State private var fixDrawing = false
    /// The strings' turn while the ring's being dragged (radians), shown as it goes.
    @State private var fixTwistDrag: Float?
    /// How much of the path shows (kept between runs, as the rest of the Fix panel's view).
    @AppStorage("fixPathShown") private var fixPath = FixPath.near
    @State private var fixSolveCount = 0
    /// The editing shown over the stage (handles, path, ghosts); off, only the 3D as worked out.
    @AppStorage("fixShowsEditing") private var fixHandles = true
    /// Which of the editing to show (kept: "" all of it, "-" none, else their names).
    @AppStorage("fixShownParts") private var fixShowsSaved = ""
    private var fixShows: Set<FixShow> {
        get {
            if fixShowsSaved.isEmpty { return Set(FixShow.allCases) }
            return Set(fixShowsSaved.split(separator: ",").compactMap { FixShow(rawValue: String($0)) })
        }
        nonmutating set { fixShowsSaved = newValue.isEmpty ? "-" : FixShow.allCases.filter(newValue.contains).map(\.rawValue).joined(separator: ",") }
    }
    /// The racket as the rings turn it, while they're dragged (shown at once, before it's worked out again).
    @State private var fixPreview: (time: Double, placed: RacketPlacement)?
    /// What's worked out once and kept while scrubbing: the frame grabber, the ghosts at each frame.
    @State private var fixCache = FixCache()
    /// Where the racket's head and the hand holding it are, every frame, as last worked out.
    @State private var fixTrail: [(time: Double, head: SIMD3<Float>, grip: SIMD3<Float>)] = []
    /// The racket's head as detected (before the keys bend it), shown faint while there are keys.
    @State private var fixDetectedTrail: [(time: Double, head: SIMD3<Float>, grip: SIMD3<Float>)] = []
    /// Which working out of the trails is the newest (one started meanwhile is left).
    @State private var fixTrailRun = 0
    /// A key being dragged on the stage: its frame, where it was when the drag started.
    @State private var fixKeyDrag: (time: Double, placed: RacketPlacement)?
    /// The Keys and Points lists' rows scrolled to (each list by itself: scrolling to a row with
    /// `scrollTo` moved the panel and the whole window too, up under the title bar).
    @State private var fixKeysScrolled: Double?
    /// The Fix and reel panels' widths, as dragged by their left edges (kept between runs).
    @AppStorage("fixPanelWidth") private var fixPanelWidth = 372.0
    @State private var fixPointsScrolled: Double?
    /// Heads on video: the racket's head put right in the picture itself, frame by frame (the 3D off),
    /// nothing worked out until Apply.
    @State private var fixHeadEditing = false
    /// What's been put right there and not applied yet, by frame.
    /// The frames put right on the video and not finished: kept on the clip being fixed (saved with it).
    private var fixHeadDrafts: [Double: RigDraft] {
        get { fixing.flatMap { comparison.clips.indices.contains($0) ? comparison.clips[$0].racketDrafts : nil } ?? [:] }
        nonmutating set { if let i = fixing, comparison.clips.indices.contains(i) { comparison.clips[i].racketDrafts = newValue } }
    }
    /// The rackets as set when last applied (to see by the 3D that came of them).
    @State private var fixRigApplied: [Double: RacketRig2D] = [:]
    /// What was set on the video before each step and after each undone one (⌘Z, ⇧⌘Z there first).
    @State private var fixDraftPast: [[Double: RigDraft]] = []
    @State private var fixDraftFuture: [[Double: RigDraft]] = []
    /// A drag of the racket on the video under way (one step to undo, however long), and its step taken.
    @State private var fixRigDragging = false
    @State private var fixRigStepTaken = false
    /// Where the floating panel is while editing on the video (from the picture's top left), and how far
    /// it's being dragged.
    @AppStorage("fixBarX") private var fixBarX: Double = 16
    @AppStorage("fixBarY") private var fixBarY: Double = 56
    @State private var fixBarDrag = CGSize.zero
    /// The racket drawn on the video while editing there (off: the path alone, to put right first).
    @AppStorage("fixRigShowsRacket") private var fixRigShowsRacket = true
    /// The rackets of the frames either side drawn faint while editing on the video.
    @AppStorage("fixRigNeighbours") private var fixRigNeighbours = false
    /// Editing on the video: the body's joints (true) or the racket.
    /// Editing on the video: the racket shown (and put right) and the body's joints shown (and put right),
    /// each on or off by itself.
    /// The racket shown or hidden: one switch for the 3D, the video and a reel alike (the clip's
    /// `showsFoundRacket`, as the stage's racket button sets it).
    private var fixVideoRacket: Bool {
        get { fixing.flatMap { comparison.clips.indices.contains($0) ? comparison.clips[$0].showsFoundRacket : nil } ?? true }
        nonmutating set { if let i = fixing, comparison.clips.indices.contains(i) { comparison.clips[i].showsFoundRacket = newValue } }
    }
    @AppStorage("fixVideoBodyOn") private var fixVideoBody = false
    /// A joint being dragged on the video, where it is meanwhile.
    @State private var fixBodyDrag: (joint: String, at: SIMD2<Float>)?
    /// The joint chosen on the video (in Body), its turning handle being turned (by an angle in the picture).
    @State private var fixBodyPick: String?
    /// The 3D figure on the stage as last worked out from what's drawn on the video.
    @State private var fixLive = FixLiveCache()
    @State private var fixBodyTurn: (joint: String, angle: Float)?
    /// The joints' names by their dots on the video.
    @AppStorage("fixBodyNames") private var fixBodyNames = true
    /// Editing on the video, the 3D worked out at once from what's drawn (off: the 3D waits for Make 3D).
    @AppStorage("fixLive3D") private var fixLive3D = false
    /// The 3D made from the body alone (Make 3D body), not yet with the racket.
    @State private var fixBodyOnly = false
    /// The racket's 3D movement from the racket on the video alone (no body), and how it's looked at.
    @State private var fixRacketPath: RacketPath3D?
    @State private var fixPathYaw = 0.0
    @State private var fixPathPitch = 0.0
    @State private var fixPathDrag: CGSize = .zero
    /// The racket's own 3D movement shown on the stage, beside the body and not held (the hand left as
    /// the AI had it); frames set there by hand (the stage's space), and the one being dragged.
    @AppStorage("fixRacketFree") private var fixRacketFree = false
    @State private var fixFreeSet: [Double: RacketPath3D.Pose] = [:]
    @State private var fixFreePreview: RacketPath3D.Pose?
    @State private var fixFreeStart: RacketPath3D.Pose?
    /// The body on the picture at each frame between its 2D keys, as Finish last worked it out.
    @State private var fixBodyBetween: [Double: [String: SIMD2<Float>]] = [:]
    /// The handle last taken (the arrow keys nudge it).
    @State private var fixRigHandle = RigHandle.head
    /// The racket as it was when a drag of it began, and where.
    @State private var fixRigDragFrom: (rig: RacketRig2D, at: CGPoint)?
    /// Applied: where the 3D head landed shown by each spot (till the next change).
    @State private var fixHeadApplied = false
    /// The path worked out live while a point's dragged (one at a time: a step meanwhile waits for it).
    @State private var fixLiveBusy = false
    @State private var fixLivePending: (time: Double, placed: RacketPlacement)?
    /// The Fix panel's sections opened (all start folded, as the reel panel's).
    /// (Kept between runs: the sections' titles.)
    @AppStorage("fixOpenedSections") private var fixOpenedSaved = ""
    private var fixOpened: Set<String> {
        get { Set(fixOpenedSaved.split(separator: "|").map(String.init)) }
        nonmutating set { fixOpenedSaved = newValue.sorted().joined(separator: "|") }
    }
    /// What's chosen to put right: the racket (`StageEditing.racket`), or a joint's point on the body.
    @State private var fixPick: String = StageEditing.racket
    /// The racket as it was when the gizmo's drag began.
    @State private var fixGizmoStart: RacketPlacement?
    #else
    // (Release builds: no Fix mode. Stand-ins for what the stage and Body share with it: never fixing,
    // nothing being edited, a joint chosen straight.)
    private var fixing: Int? { nil }
    private var fixHeadEditing: Bool { false }
    private var fixPick: String { StageEditing.racket }
    private var fixOpened: Set<String> { get { [] } nonmutating set {} }
    private var fixEditing: StageEditing? { nil }
    private var fixTrailOverlay: ((StageProjection) -> AnyView)? { nil }
    private func fixChoose(_ name: String) { if name != StageEditing.racket { choose(name) } }
    #endif
    /// For A and B: the camera moved while it was filmed (so it isn't made 3D); being checked.
    @State private var cameraMoving = [false, false]
    @State private var cameraChecking = [false, false]
    /// A drag slides the view instead of turning round (a touch screen's Shift-drag).
    @State private var slides = false
    /// The videos float over the stage (dragged where wanted) instead of standing beside it.
    /// Editing on the video: the video beside the 3D ("side"), above it ("stack"), or floating over it
    /// ("float"); how much of the stage the video takes, beside or above.
    /// How the videos and the 3D share the space (the Views button): the video beside the 3D, above it,
    /// floating over it, the 3D floating over the video, or two views of the 3D (the video floating).
    @AppStorage("stageLayout") private var stageLayout = StageLayout.side
    @State private var showsLayouts = false
    /// The layout before Edit on video opened Only 2D: back to it when editing's done.
    @State private var layoutBeforeEdit: StageLayout?
    @AppStorage("reelPanelWidth") private var reelPanelWidth = 340.0
    /// The 3D floating over the video: where and how big ("x y w h"), and while it's dragged.
    @AppStorage("stageWindowFrame") private var stageWindowFrame = ""
    @State private var stageWindowDrag: CGRect?
    @AppStorage("fixVideoShare") private var fixVideoShare = 0.5
    @State private var fixShareFrom: Double?
    /// Where each floating video has been dragged to, from its corner.
    /// Where each floating video's top left is on its stage (nil: the top right).
    @State private var videoOrigins: [CGPoint?] = [nil, nil]
    @State private var videoDragFrom: [CGSize?] = [nil, nil]
    /// Each floating video's width, how far it's zoomed in (1: the whole picture) and where it's slid to then.
    @State private var videoWidths: [CGFloat] = [240, 240]
    @State private var videoZooms: [CGFloat] = [1, 1]
    @State private var videoPans: [CGSize] = [.zero, .zero]
    @State private var videoSizeFrom: [CGFloat?] = [nil, nil]
    /// Each floating video's height, once its shape is changed by an edge (nil: the picture's shape).
    @State private var videoHeights: [CGFloat?] = [nil, nil]
    /// Where an edge drag began: the frame's top left, width and height then.
    @State private var videoEdgeFrom: [CGRect?] = [nil, nil]
    @State private var videoZoomFrom: [CGFloat?] = [nil, nil]
    @State private var videoPanFrom: [CGSize?] = [nil, nil]
    /// The floating videos' places and sizes, kept between runs (each `[x, y, width, height]`, a height
    /// below 0 the picture's shape, [] no place yet; "" none kept yet).
    @AppStorage("stageVideoFrames") private var videoFramesSaved = ""
    /// The dots on the joints while setting the body by hand: shown or not, their colour and size.
    @AppStorage("stageShowsDots") private var showsDots = true
    /// The joints shown on the body in Fix (their dots, and the marks of what's set): all, or none.
    /// Each time Fix opens, as Settings has it (hidden unless set there).
    @State private var showsJoints = false
    /// The joints whose dots don't show on the body in Fix's Body mode (their points, "|"-joined): chosen in
    /// Body's list.
    @AppStorage("fixHiddenPoints") private var fixHiddenSaved = ""
    private var fixHiddenPoints: Set<String> { Set(fixHiddenSaved.split(separator: "|").map(String.init)) }
    private func fixShowPoints(_ points: [String], _ on: Bool) {
        var hidden = fixHiddenPoints
        if on { hidden.subtract(points) } else { hidden.formUnion(points) }
        fixHiddenSaved = hidden.sorted().joined(separator: "|")
    }
    /// Rows of Fix's Keys list chosen (their times), to delete together.
    @State private var fixKeysChosen: Set<Double> = []
    /// The floating panel's size, to keep it on the picture and above the timeline.
    @State private var fixBarSize = CGSize(width: 620, height: 90)
    /// The row chosen last (a click, or ⌘-click): Shift-click chooses from it to the row clicked.
    @State private var fixKeysAnchor: Double?
    /// The row of the Keys list opened (Edit): what was set there, to delete one by one.
    @State private var fixKeyOpen: Double?
    /// Asked before it's done: finding again (clears every edit) or deleting the chosen keys.
    private enum FixAsk: Equatable { case findBody, findRacket, delete(Set<Double>), clearMade }
    @State private var fixAsk: FixAsk?
    /// The body's layers as they were when last worked into the racket's path (Finish).
    @State private var fixBodyStamp = 0
    /// The frames put right on the video that Finish couldn't make keys of (kept to put right again).
    @State private var fixMissed: [Double] = []
    /// The 2D keys Make 3D left alone, a key set in 3D being there.
    @State private var fixKept3D: [Double] = []
    /// The racket on the picture at each frame between the 2D keys, as Finish last worked it out.
    @State private var fixInBetween: [Double: RacketRig2D] = [:]
    /// The racket on the picture at every frame of the swing, for playing (and what it was worked out from).
    /// What's drawn over the video while it plays (each frame's racket and body), worked out before.
    @State private var fixPlay = FixPlayFrames()
    @State private var fixPlayStamp = ""
    /// Counts the cameras fitted (the picture's drawn again when one's ready).
    @State private var fixCameraCount = 0
    @AppStorage(MimesisSettings.fixShowsJointsKey) private var jointsByDefault = false
    @AppStorage("stageDotColor") private var dotHex = "#33CCFF"
    @AppStorage("stageDotSize") private var dotSize = 9.0
    /// A joint set by hand: marked where it is now, and (on) where it was; the body as found, faint, behind.
    @AppStorage("stageEditedColor") private var editedHex = "#FF9F0A"
    @AppStorage("stageOriginalColor") private var originalHex = "#B0B0B0"
    @AppStorage("stageShowsOriginal") private var showsOriginal = true
    @AppStorage("stageShowsGhost") private var showsGhost = false
    /// A second view of the same bodies, from another angle, beside the first: each turned by itself.
    @State private var camera2 = StageCamera.side
    /// How the mannequins look and what they stand on (a reel has its own).
    /// How the mannequins look, here, in a reel and in its video alike.
    @AppStorage("mannequinLook") private var look = MannequinLook.kept
    @State private var showsLook = false
    /// The clip a reel is being made from (`ReelPlan`), and the step and mark chosen in it.
    @State private var reelClip: Int?
    @State private var reelStep: UUID?
    @State private var reelMark: UUID?
    @State private var reelEffectEditing: UUID?
    /// How far the reel's timeline is zoomed in (1: the whole reel across the bar).
    @State private var reelZoom: CGFloat = 1
    @State private var reelEffectDrag: Double?
    /// Where the small view was as it began to be moved or sized.
    @State private var insetStart: ReelRect?
    /// The block of words being dragged on the reel (0: the top line; 1: the title and its lines), and where
    /// it was as the drag began.
    @State private var wordsDrag: (role: ReelTextRole, start: ReelPoint)?
    /// The line between the reel's views being dragged (0: across, 1: down).
    @State private var splitDrag: Int?
    /// The reel's own time: the opening, the steps with their stops, the ending.
    @State private var reelPlayer = ReelPlayer()
    /// A video of the reel being made: how far through (0 to 1); what happened, said for a while after.
    @State private var exporting: Double?
    @State private var exportTask: Task<Void, Never>?
    @State private var exportNote: String?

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
                if let index = reelClip, comparison.clips.indices.contains(index), comparison.clips[index].isLoaded {
                    let clip = comparison.clips[index]
                    reelCanvas(clip, index: index)
                    ReelPanel(clip: clip, now: now(clip), hand: grips[index] ?? clip.racketHand ?? .right,
                              goTo: { part in
                                  reelPlayer.pause()
                                  reelPlayer.seek(reelTimeline(clip).start(of: part) ?? 0)
                              },
                              goToStop: { step, stop in
                                  guard let plan = clip.reel, plan.steps.indices.contains(step),
                                        let start = reelTimeline(clip).start(of: .step(step)) else { return }
                                  reelPlayer.pause()
                                  reelPlayer.seek(start + plan.steps[step].arrives(at: stop) + 0.6)
                                  reelStep = plan.steps[step].id
                              },
                              goToMoment: { step, atEnd in
                                  let timeline = reelTimeline(clip)
                                  guard let plan = clip.reel, plan.steps.indices.contains(step),
                                        let part = timeline.parts.first(where: { $0.part == .step(step) }) else { return }
                                  reelPlayer.pause()
                                  reelPlayer.seek(atEnd ? part.start + part.length - 0.02 : part.start + 0.02)
                                  reelStep = plan.steps[step].id
                              },
                              viewNow: { reelCamera(clip, view: 0).wrappedValue },
                              momentNow: { reelTimeline(clip).at(reelPlayer.time) },
                              typing: { comparison.typing = $0 },
                              close: {
                                  reelPlayer.stop()
                                  exportTask?.cancel()
                                  withAnimation(.snappy) { reelClip = nil }
                              },
                              export: reelExport(clip, index: index),
                              exporting: exporting != nil,
                              chosenStep: $reelStep, chosenMark: $reelMark, look: $look)
                        .frame(width: wide ? reelPanelWidth : nil, height: wide ? nil : outer.size.height * 0.45)
                        .overlay(alignment: .leading) { if wide { SidebarEdge(width: $reelPanelWidth, range: 300...640, leading: true, what: "the reel panel") } }
                } else {
                    stages
                }
            }
        }
        .background(Color.black)
        .onAppear(perform: track)
        .modifier(KeptFrames(state: videoFrameState, restore: restoreVideoFrames, keep: keepVideoFrames))
        .onChange(of: stretches) { _, _ in track() }
        // The hand that grips keeps its speed; the other arm is steadied more.
        .onChange(of: grips) { _, _ in steadyForGrips() }
        // Smoothed more or less by hand (or undone): steadied again.
        .onChange(of: loaded.map { $0.clip.bodySmooth }) { _, _ in steadyForGrips() }
        // A movement that says which hand holds the racket: that hand grips, with the racket, unchosen.
        .onChange(of: loaded.map { $0.clip.racketHand }, initial: true) { _, _ in
            // (The stage holds the racket in the clip's hand: as chosen, undone or redone.)
            for item in loaded where item.clip.racketHand != nil && grips[item.index] != item.clip.racketHand {
                grips[item.index] = item.clip.racketHand
            }
        }
        .onChange(of: loaded.map { $0.clip.motion?.state == .ready }) { _, _ in steadyForGrips() }
        #if DEBUG
        .task { await debugReel() }
        #endif
        // The timeline's keys, on the reel while one's being made.
        .background { if let index = reelClip, comparison.clips.indices.contains(index) { reelKeys(comparison.clips[index]) } }
        // (The comparison's own timeline and bar step aside while a reel is made.)
        .onChange(of: reelClip, initial: true) { _, now in comparison.inReel = now != nil }
        // The reel's song, heard as it plays.
        .onChange(of: reelMusic, initial: true) { _, music in reelPlayer.music = music }
        .onChange(of: reelEffects, initial: true) { _, effects in reelPlayer.effects = effects }
        .onDisappear {
            comparison.inReel = false
            reelPlayer.stop()
            exportTask?.cancel()
        }
    }

    #if DEBUG
    /// Debug only: `Mimesis -Reel stacked,clay,court,1.4,play,zh` opens a reel of clip A as five keys, in
    /// these views, mannequin and floor, at that second of the reel (playing, in that language): to see it
    /// without clicking.
    private func debugReel() async {
        guard let spec = UserDefaults.standard.string(forKey: "Reel") else { return }
        let parts = spec.split(separator: ",").map(String.init)
        for _ in 0..<600 {
            if let clip = loaded.first?.clip, clip.motion?.state == .ready { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard let item = loaded.first else { return }
        let clip = item.clip
        var plan = clip.reel ?? ReelPlan()
        if plan.steps.isEmpty {
            plan.startFiveKeys(over: clip.trimStart...max(clip.trimStart + 0.1, clip.end), hand: grips[item.index] ?? clip.racketHand ?? .right)
        }
        if parts.count > 0, let angles = ReelAngles(rawValue: parts[0]) { plan.angles = angles }
        if parts.count > 1, let skin = StageSkin(rawValue: parts[1]) { look.skin = skin }
        if parts.count > 2, let floor = StageFloor(rawValue: parts[2]) { look.floor = floor }
        if parts.count > 5, let language = ReelLanguage(rawValue: parts[5]) { plan.language = language }
        clip.reel = plan
        openReel(item.index)
        if parts.count > 3, let t = Double(parts[3]) { reelPlayer.seek(t) }
        if parts.count > 4, parts[4] == "play" { reelPlayer.play(length: { reelTimeline(clip).duration }) }
        // `-ReelMusic <song>`: under it; `-ReelExport <folder>`: made into videos there, in both languages.
        if let song = UserDefaults.standard.string(forKey: "ReelMusic"), var music = try? await ReelSongs.add(URL(fileURLWithPath: song)) {
            music.start = UserDefaults.standard.double(forKey: "ReelMusicStart")
            clip.reel?.music = music
        }
        #if os(macOS)
        if let folder = UserDefaults.standard.string(forKey: "ReelExport"), let plan = clip.reel {
            let at = URL(fileURLWithPath: folder, isDirectory: true)
            // (One language when one was named: both otherwise.)
            let languages: [ReelLanguage] = parts.count > 5 ? [plan.language] : [.en, .zh]
            render(clip, index: item.index, plan: plan, targets: languages.map { ($0, at.appendingPathComponent("Reel \($0 == .en ? "EN" : "中文").mp4")) })
        }
        #endif
    }
    #endif

    /// The stage or stages, with the videos and what's over them.
    private var stages: some View {
        HStack(spacing: 1) {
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
                    let floats = showsVideo && (stageLayout == .videoFloat || stageLayout == .twoViews)
                    let main = stage(items)
                        .overlay {
                            // The videos floating over the 3D: drag each where it's wanted.
                            if floats {
                                GeometryReader { g in
                                    ForEach(Array(items.enumerated()), id: \.element.index) { slot, item in floating(item, in: g.size, slot: slot) }
                                }
                            }
                        }
                    Group {
                        if showsVideo && (stageLayout == .side || stageLayout == .stacked) {
                            videoSplit(items, main: stageDecorated(main), stack: stageLayout == .stacked)
                        } else if showsVideo && stageLayout == .stageFloat {
                            stageWindow(items)
                        } else if showsVideo && stageLayout == .only2D {
                            GeometryReader { g in
                                videosFilling(items, in: g.size, across: g.size.width > g.size.height * 1.4)
                                    .overlay(alignment: .topTrailing) { controls2D.padding(10) }
                                    .overlay { status }
                            }
                        } else {
                            stageDecorated(main)
                        }
                    }
                }
            }
        }
        // Fix mode's panel, docked at the side (as Blender's), the stage beside it uncovered.
        fixPanel
        }
        #if DEBUG
        // Fix mode: the racket worked out again whenever its marks or hand change (an undo or redo too).
        .onChange(of: fixState) { _, _ in
            guard let index = fixing, comparison.clips.indices.contains(index) else { return }
            let clip = comparison.clips[index]
            resolveRacket()
        }
        // (The keys only change the frames between them: the path drawn again, nothing worked out again.)
        .onChange(of: fixKeysState) { _, _ in fixRetrail() }
        // Edit on video: the video alone (Only 2D), the layout before it back when editing's done.
        .onChange(of: fixHeadEditing) { _, editing in
            if editing {
                if stageLayout != .only2D { layoutBeforeEdit = stageLayout }
                withAnimation(.easeOut(duration: 0.2)) { stageLayout = .only2D }
            } else if let before = layoutBeforeEdit {
                withAnimation(.easeOut(duration: 0.2)) { stageLayout = before }
                layoutBeforeEdit = nil
            }
        }
        // Editing on the video: ⌘Z and ⇧⌘Z take its steps first (then the history's).
        .alert(fixAskTitle, isPresented: Binding(get: { fixAsk != nil }, set: { if !$0 { fixAsk = nil } })) {
            Button(fixAskButton, role: .destructive) {
                let ask = fixAsk
                fixAsk = nil
                switch ask {
                case .findBody: trackAgain()
                case .findRacket: findRacket()
                case .clearMade:
                    #if DEBUG
                    if let index = fixing, comparison.clips.indices.contains(index) { fixClearMade(comparison.clips[index]) }
                    #endif
                case let .delete(times):
                    #if DEBUG
                    if let index = fixing, comparison.clips.indices.contains(index) { fixDeleteRows(comparison.clips[index], times) }
                    #else
                    _ = times
                    #endif
                case nil: break
                }
            }
            Button("Cancel", role: .cancel) { fixAsk = nil }
        } message: {
            Text(fixAskMessage)
        }
        .task(id: fixing) {
            // (The lens the video says it was filmed with, for the camera that fits the picture.)
            if let index = fixing, comparison.clips.indices.contains(index), let url = comparison.clips[index].url {
                await FixLens.load(url)
                fixCamera(comparison.clips[index])
            }
        }
        .onChange(of: fixHeadEditing, initial: true) { _, on in
            comparison.localUndo = on ? { redo in fixDraftUndo(redo: redo) } : nil
            // (Its own keys for the frames: ← → one, , . ten.)
            comparison.keysTaken = on
            // (The racket for playing worked out now, not when Play's pressed.)
            if on, let index = fixing, comparison.clips.indices.contains(index) { fixPreparePlayback(comparison.clips[index]) }
        }
        #endif
    }

    /// The Views button's choices, each with a picture of it and what it does.
    private var layoutChooser: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Views").font(.headline)
            ForEach(StageLayout.allCases, id: \.self) { layout in
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { stageLayout = layout; showsVideo = true }
                    showsLayouts = false
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: layout.icon).font(.title3).frame(width: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(layout.name).font(.callout.weight(.semibold))
                            Text(layout.said).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        if stageLayout == layout { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(stageLayout == layout ? Theme.accent.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(layout.said)
            }
        }
        .padding(12)
        .frame(width: 300)
    }

    /// The stage's own controls over it: the bar at the top, the readings, what's going on.
    private func stageDecorated(_ stage: some View) -> some View {
        stage
            .overlay(alignment: .top) { controls.padding(10) }
            .overlay(alignment: .bottomLeading) { readings.padding(.leading, 12).padding(.bottom, 150) }
            .overlay { status }
    }

    /// The videos filling `size` (one under the other where it's wide enough to be tall, else side by side).
    private func videosFilling(_ items: [(index: Int, clip: Clip)], in size: CGSize, across: Bool) -> some View {
        let n = CGFloat(max(1, items.count))
        let each = across ? CGSize(width: size.width / n, height: size.height) : CGSize(width: size.width, height: size.height / n)
        let layout = across ? AnyLayout(HStackLayout(spacing: 1)) : AnyLayout(VStackLayout(spacing: 1))
        return layout {
            ForEach(Array(items.enumerated()), id: \.element.index) { slot, item in
                floating(item, in: each, slot: slot, fills: true)
                    .frame(width: each.width, height: each.height, alignment: .topLeading)
                    .clipped()
            }
        }
    }

    /// Side by side or stacked: the videos beside (or above) the 3D, the line between dragged to size them.
    private func videoSplit(_ items: [(index: Int, clip: Clip)], main: some View, stack: Bool) -> some View {
        GeometryReader { g in
            let total = stack ? g.size.height : g.size.width
            let part = min(max(160, total * fixVideoShare), max(160, total - 160))
            let pane = stack ? CGSize(width: g.size.width, height: part) : CGSize(width: part, height: g.size.height)
            let line = ZStack {
                Rectangle().fill(Color.black)
                Capsule().fill(Color.white.opacity(0.4)).frame(width: stack ? 36 : 4, height: stack ? 4 : 36)
            }
            .frame(width: stack ? g.size.width : 7, height: stack ? 7 : g.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { drag in
                    let start = fixShareFrom ?? fixVideoShare
                    fixShareFrom = start
                    let moved = (stack ? drag.translation.height : drag.translation.width) / max(1, total)
                    fixVideoShare = min(0.85, max(0.15, start + moved))
                }
                .onEnded { _ in fixShareFrom = nil })
            .help("Drag to give the video or the 3D more room.")
            let layout = stack ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                videosFilling(items, in: pane, across: stack)
                line
                main
            }
        }
    }

    /// The 3D floating over the video: the video fills the space, the 3D in a window over it, dragged by its
    /// bar, sized by its corner (kept).
    private func stageWindow(_ items: [(index: Int, clip: Clip)]) -> some View {
        GeometryReader { g in
            let size = g.size
            let kept: CGRect = {
                let parts = stageWindowFrame.split(separator: " ").compactMap { Double($0) }
                return parts.count == 4 ? CGRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
                                        : CGRect(x: size.width - 380, y: 60, width: 360, height: 420)
            }()
            let r: CGRect = {
                let f = stageWindowDrag ?? kept
                let w = min(max(200, f.width), max(200, size.width - 20)), h = min(max(180, f.height), max(180, size.height - 40))
                let o = self.kept(f.origin, width: w, height: h, in: size)
                return CGRect(x: o.x, y: o.y, width: w, height: h)
            }()
            let save = { (f: CGRect) in stageWindowFrame = "\(Int(f.minX)) \(Int(f.minY)) \(Int(f.width)) \(Int(f.height))"; stageWindowDrag = nil }
            ZStack(alignment: .topLeading) {
                videosFilling(items, in: size, across: size.width > size.height * 1.4)
                VStack(spacing: 0) {
                    HStack {
                        Capsule().fill(Color.white.opacity(0.5)).frame(width: 28, height: 4)
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(Color.black.opacity(0.75))
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { d in stageWindowDrag = CGRect(x: kept.minX + d.translation.width, y: kept.minY + d.translation.height, width: kept.width, height: kept.height) }
                        .onEnded { _ in save(r) })
                    .help("Drag the 3D by this bar to put it anywhere over the video.")
                    stage(items)
                        .overlay(alignment: .bottomLeading) { readings.padding(8) }
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 26, height: 26)
                                .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 5))
                                .padding(3)
                                .contentShape(Rectangle())
                                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                                    .onChanged { d in stageWindowDrag = CGRect(x: kept.minX, y: kept.minY, width: kept.width + d.translation.width, height: kept.height + d.translation.height) }
                                    .onEnded { _ in save(r) })
                                .help("Drag this corner to make the 3D bigger or smaller.")
                        }
                }
                .frame(width: r.width, height: r.height)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .shadow(radius: 6)
                .offset(x: r.minX, y: r.minY)
            }
            .overlay(alignment: .top) { controls.padding(10) }
            .overlay { status }
        }
    }


    private var fixAskTitle: String {
        switch fixAsk {
        case .findBody: "Find the body again?"
        case .findRacket: "Find the racket again?"
        case let .delete(times)?: "Delete \(times.count) key frame\(times.count == 1 ? "" : "s")?"
        case .clearMade?: "Clear what was worked out?"
        case nil: ""
        }
    }
    private var fixAskButton: String {
        switch fixAsk { case .delete?: "Delete"; case .clearMade?: "Clear"; case nil: "OK"; default: "Clear and find" }
    }
    private var fixAskMessage: String {
        switch fixAsk {
        case .findBody, .findRacket:
            "Every edit is cleared: the racket set on the video and in 3D, and the joints set on the body. ⌘Z brings them back."
        case .delete?: "Everything set at them goes: the racket on the video and in 3D, and the joints. ⌘Z brings it back."
        case .clearMade?: "What Finish and Make 3D worked out goes, and the racket's taken away: the 3D body back to as the AI found it, with your own edits. Make 3D brings the racket back. Your 2D keys (racket and body) and anything you set in 3D yourself stay. ⌘Z brings it back."
        case nil: ""
        }
    }

    /// The mark for joints set by hand: a blue dot, in Body's list, the Keys list and on the timeline alike.
    static let bodyMark = Color(red: 0.3, green: 0.6, blue: 1)

    /// Whether anything's set by hand on the clip: racket keys (on the video or in 3D), hidden keys, marks,
    /// joints set, or frames put right on the video and not finished.
    private func hasEdits(_ clip: Clip) -> Bool {
        !clip.racketKeys.isEmpty || !clip.racketHiddenKeys.isEmpty || !clip.racketMarks.isEmpty || !clip.hiddenJoints.isEmpty
            || clip.layers.contains { !$0.racket.isEmpty || !$0.joints.isEmpty || !$0.fingers.isEmpty || $0.spans.contains { !isHand($0, clip) } }
            || fixDraftsOn(clip) || !clip.bodyDrafts.isEmpty
    }

    /// Whether the clip has frames put right on the video and not finished (Fix mode, debug builds).
    private func fixDraftsOn(_ clip: Clip) -> Bool {
        #if DEBUG
        return !clip.racketDrafts.isEmpty
        #else
        return !clip.racketDrafts.isEmpty
        #endif
    }

    /// Everything set by hand on the clip taken away (finding again starts from nothing): the racket's
    /// keys (on the video and in 3D), hidden keys, marks, the joints set, and what's on the video and not
    /// finished. The grip and the other hand stay. (⌘Z brings it back.)
    private func clearEdits(_ clip: Clip) {
        clip.racketKeys = []
        clip.racketSmoothFrom = []
        clip.racketHiddenKeys = []
        clip.racketVideoKeys = []
        clip.racketMarks = []
        clip.hiddenJoints = []
        clip.racketDrafts = [:]
        clip.racket2DFollow = []
        clip.bodyDrafts = [:]
        clip.fix2DBodyDone = [:]
        clip.fix3DBodyDone = [:]
        clip.fix2DDone = [:]
        clip.fix3DDone = [:]
        var layers = clip.layers
        for i in layers.indices {
            layers[i].racket = []
            layers[i].joints = [:]
            layers[i].fingers = [:]
            layers[i].spans = layers[i].spans.filter { isHand($0, clip) }
        }
        if layers != clip.layers { clip.layers = layers }
        #if DEBUG
        if let index = fixing, comparison.clips.indices.contains(index), comparison.clips[index] === clip {
            fixInBetween = [:]
            fixRigApplied = [:]
            fixKeysChosen = []
            fixKeyOpen = nil
        }
        #endif
    }

    /// Each clip's body steadied for the hand chosen to grip (nil: the busier hand).
    private func steadyForGrips() {
        for item in loaded { item.clip.motion?.steady(gripping: grips[item.index], smoothing: item.clip.bodySmooth) }
    }

    /// Each clip's body found again from its video, not from what was found or loaded before.
    private func trackAgain() {
        #if os(macOS)
        for item in loaded {
            let clip = item.clip
            guard let url = clip.url else { continue }
            clearEdits(clip)
            clip.motion?.cancel()
            clip.motion = MotionTrack(url: url, range: clip.trimStart...max(clip.trimStart + 0.01, clip.end),
                                      fps: Double(clip.engine.fps > 0 ? clip.engine.fps : 30),
                                      mirrored: clip.engine.mirroredHorizontally, fresh: true)
        }
        #endif
    }

    // MARK: Set by hand

    /// The moment a clip shows now (its player's), in its own seconds.
    private func now(_ clip: Clip) -> Double {
        // In a reel, the moment its own time shows.
        if let index = reelClip, comparison.clips.indices.contains(index), comparison.clips[index] === clip,
           let moment = reelTimeline(clip).at(reelPlayer.exporting ?? reelPlayer.time) {
            return moment.clip
        }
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
        if clip.userLayers.isEmpty { clip.layers.insert(EditLayer(name: "Layer 1"), at: 0) }
        clip.layer = min(max(0, clip.layer), clip.layers.count - 1)
        // (Make 3D's layer is worked out, never set into by hand.)
        if clip.layers[clip.layer].name == Clip.madeLayer, let i = clip.layers.firstIndex(where: { $0.name != Clip.madeLayer }) { clip.layer = i }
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
    /// The joints as they're shown: with the racket's hand turned at the wrist to hold a racket set by
    /// hand (`BodyCharacter.holding`), on top of `edits` (the clip's at this moment unless given).
    private func shownEdits(_ clip: Clip, side: BodySide?, edits: JointEdits? = nil) -> JointEdits {
        let edits = edits ?? clip.edits(at: now(clip))
        guard let side, let placed = clip.racket(at: now(clip)), let character = BodyCharacter.mannequin, let pose = pose(clip) else { return edits }
        return character.holding(placed, side: side, hold: held(clip), edits: edits, pose: pose)
    }

    /// A joint's turn worked out on the joints as shown (`shownEdits`), as one to keep: without the
    /// wrist's turn to the racket, which is put back each time it's shown.
    private func kept(_ total: simd_quatf, _ joint: String, edits: JointEdits, shown: JointEdits) -> simd_quatf {
        guard let wrist = shown[joint], wrist != edits[joint] else { return total }
        return simd_normalize(total * wrist.inverse * (edits[joint] ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)))
    }

    private func placement(_ clip: Clip, side: BodySide, pose: Pose3D) -> RacketPlacement? {
        let t = now(clip)
        if let placed = clip.racket(at: t) { return placed }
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
    private func setJoint(_ clip: Clip, _ joint: String, total: simd_quatf, span: UUID? = nil) {
        let at = layer(clip), span = span ?? spanHere(clip)
        clip.layers = clip.layers.setting(joint, total: total, at: now(clip), in: at, span: span, near: Self.near)
    }

    /// Whether a stretch is the hand's (brought to the racket), not one set by hand: marked so, or (from
    /// before they were marked) the whole clip without easing, or a single frame.
    private func isHand(_ span: JointSpan, _ clip: Clip) -> Bool {
        span.hand || span.end - span.start < Self.near
            || span.fade == 0 && span.start <= clip.trimStart + Self.near && span.end >= clip.end - Self.near
    }

    /// The clip paused and taken to a time (read when asked, so it's never a stale one).
    private func seek(_ clip: Clip, to t: Double) {
        clip.engine.pause()
        let to = min(max(clip.trimStart, t), max(clip.trimStart, clip.end))
        Task { await clip.engine.seekToTime(to) }
    }

    /// A new stretch starting at the frame shown, `stretchLength` long (0.5 s at first; cut at the clip's
    /// end), chosen.
    private func newStretch(_ clip: Clip) {
        let at = layer(clip), frame = clip.frameLength
        let first = clip.trimStart, last = max(clip.trimStart, clip.end)
        var from = min(max(first, (now(clip) / frame).rounded() * frame), last)
        // (On the clip's very last frame: it starts a frame before, so it's a stretch, not a single frame.)
        if last - from < frame { from = max(first, last - frame) }
        let made = JointSpan(start: from, end: min(last, from + stretchLength))
        clip.layers[at].spans.append(made)
        spanID = made.id
        seek(clip, to: from)
    }

    /// The stretch chosen to set the joints in, in the layer set into: where it is there, and it.
    private func chosenSpan(_ clip: Clip) -> (layer: Int, index: Int, span: JointSpan)? {
        // In Fix: its own stretch for the body, whatever was chosen before.
        if fixing != nil {
            guard clip.layers.indices.contains(clip.layer),
                  let i = clip.layers[clip.layer].spans.firstIndex(where: \.ownEnds) else { return nil }
            return (clip.layer, i, clip.layers[clip.layer].spans[i])
        }
        guard let spanID, clip.layers.indices.contains(clip.layer),
              let i = clip.layers[clip.layer].spans.firstIndex(where: { $0.id == spanID }) else { return nil }
        return (clip.layer, i, clip.layers[clip.layer].spans[i])
    }

    /// Whether the joints can be set now: a stretch chosen, and the time shown in it.
    private func canSetJoints(_ clip: Clip) -> Bool {
        (chosenSpan(clip)?.span.contains(now(clip), near: Self.near) ?? false)
    }

    /// The stretch to set joints in at the time shown: the chosen one if the time's in it, else one of
    /// the layer's that has it, else a new one of this frame alone (eased in and out); it's chosen.
    private func spanHere(_ clip: Clip) -> UUID {
        if fixing != nil { return fixBodySpan(clip) }
        let at = layer(clip), t = now(clip)
        if let c = chosenSpan(clip), c.span.contains(t, near: Self.near) { return c.span.id }
        if let s = clip.layers[at].spans.first(where: { !isHand($0, clip) && $0.contains(t, near: Self.near) }) { spanID = s.id; return s.id }
        let s = JointSpan(start: t, end: t)
        clip.layers[at].spans.append(s)
        spanID = s.id
        return s.id
    }

    /// Fix mode's stretch for the body (the whole clip, each joint kept to its own frames set: between
    /// them it swings from one to the next, and beyond them eases back to the video's over 0.2 s, as
    /// the racket's keys follow what was detected). Made when there's none; chosen.
    private func fixBodySpan(_ clip: Clip) -> UUID {
        let at = layer(clip)
        if let s = clip.layers[at].spans.first(where: \.ownEnds) { spanID = s.id; return s.id }
        let s = JointSpan(start: clip.trimStart, end: max(clip.trimStart + 0.01, clip.end), fade: 0.2, ownEnds: true)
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
        // (From the body as shown: the hand turned at the wrist to hold a racket set by hand.)
        let edits = clip.edits(at: now(clip)), shown = shownEdits(clip, side: side)
        if let side, let finger = fingerJoint(turnedBy: point, side: side) {
            guard let total = character.aimFinger(pose, side: side, hold: held(clip), joint: finger, at: ray, edits: shown) else { return }
            setFinger(clip, finger, total: total)
        } else if let total = character.aimJoint(joint, end: point, pose, grip: side, hold: side == nil ? nil : held(clip), edits: shown, at: ray) {
            setJoint(clip, joint, total: kept(total, joint, edits: edits, shown: shown))
        }
    }

    /// A finger joint's bend at the time shown, the whole clip's and every layer's added up, set in the layer set into.
    private func setFinger(_ clip: Clip, _ finger: String, total: FingerBend) {
        let at = layer(clip)
        let span = spanHere(clip)
        clip.layers = clip.layers.setting(finger: finger, total: total, at: now(clip), in: at, span: span, base: clip.hold.fingers, near: Self.near)
    }

    /// How tall the timeline across the bottom of the window is, over the stage and the panel.
    /// How many of the movement's frames (30 a second) either side the racket's turn out of the body is
    /// evened out over.
    private static var racketSteadying: Int {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone ? 2 : 3
        #else
        3
        #endif
    }

    private static var timelineInset: CGFloat {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone ? 70 : 104
        #else
        104
        #endif
    }

    private var gizmoControlsRow: some View {
        HStack(spacing: 8) {
            Toggle(isOn: $showsGizmo) { Label("Handle", systemImage: "move.3d") }
                .toggleStyle(.button)
                .keyboardShortcut("g", modifiers: [])
                .help("The handle over what's chosen (G): drag a coloured arrow to slide it along that axis (red X, green Y, blue Z), a square to slide it over that plane, the white dot to slide it across the view; an arc to turn it about that axis; the white box to size it (the racket). Hold Shift to snap. A joint slides too (the wrist or ankle by the whole arm or leg), but has no size.")
            Picker("Axes", selection: $localAxes) {
                Text("World").tag(false)
                Text("Own").tag(true)
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .help("The handle along the stage's axes (World: X across, Y up, Z towards the front), or the chosen thing's own (a joint: bend, along the part, side; the racket: across its face, along it, the way its strings face).")
            Image(systemName: "arrow.up.left.and.arrow.down.right").foregroundStyle(.secondary)
            Slider(value: $gizmoSize, in: 80...280)
                .frame(minWidth: 60)
                .help("How big the handle is: bigger is easier to grab and finer to drag.")
        }
        .controlSize(.small)
    }

    // MARK: Reference

    /// A view saved for a clip's reference: the camera, and where the cut-out player sits over the stage.
    struct ReferenceView: Codable {
        var yaw, pitch, distance, panX, panY: Double
        var closeUp, flat: Bool
        var x, y, width, opacity: Double
    }

    private var savedViews: [String: ReferenceView] {
        get { (try? JSONDecoder().decode([String: ReferenceView].self, from: Data(savedViewsJSON.utf8))) ?? [:] }
        nonmutating set { savedViewsJSON = (try? String(data: JSONEncoder().encode(newValue), encoding: .utf8)) ?? "" }
    }

    private func viewKey(_ clip: Clip) -> String { clip.url?.lastPathComponent ?? "clip" }

    /// The way the camera that filmed a clip looked, on the stage: square on, level, from where it
    /// stood (the body is turned on the stage as its stretch starts, and the camera with it).
    private func filmedView(_ clip: Clip) -> StageCamera {
        var yaw = 0.0
        if faceSame, let first = clip.motion?.motion?.poses.compactMap({ $0 }).first { yaw = -first.facing }
        var view = StageCamera(yaw: yaw, pitch: 0.02, distance: 4, closeUp: false)
        view.flat = camera.flat
        return view
    }

    /// The cut-out player and the views for it: shown or not, how strongly, the filming camera's
    /// view, and a view saved (camera and the cut-out's place) to come back to.
    @ViewBuilder private func referenceControls(_ clip: Clip) -> some View {
        let ready = clip.cutout?.state == .ready
        let saved = savedViews[viewKey(clip)]
        HStack(spacing: 6) {
            Toggle(isOn: Binding(get: { showsReference }, set: { on in
                // (Cutting the player out is Pro: not bought, the Pro sheet, and it stays off.)
                if on, clip.cutout == nil {
                    guard ProStore.shared.allows(.cutout) else { return }
                    clip.makeCutout()
                }
                showsReference = on
            })) { Label("Cut-out", systemImage: "person.crop.rectangle") }
                .toggleStyle(.button)
                .help("Show the player cut out of the video over the stage, see-through, to set the body and the racket against. Drag it by its top-left dot, size it by its bottom-right one.")
            if showsReference {
                if clip.cutout == nil {
                    Button("Cut out") { if ProStore.shared.allows(.cutout) { clip.makeCutout() } }
                        .help("Cut the player out of the video, to show over the stage.")
                } else if case .preparing(let p) = clip.cutout?.state {
                    ProgressView(value: p).frame(width: 60).help("Cutting the player out of the video…")
                } else if case .failed(let why) = clip.cutout?.state {
                    Button("Again") { clip.makeCutout(fresh: true) }.help("The cut-out didn't work (\(why)): cut the player out again.")
                }
                Slider(value: $referenceOpacity, in: 0.15...1).frame(minWidth: 50)
                    .disabled(!ready)
                    .help("How strongly the cut-out shows.")
            }
            Spacer(minLength: 0)
        }
        .controlSize(.small)
        HStack(spacing: 6) {
            Button { withAnimation(.easeInOut(duration: 0.3)) { camera = filmedView(clip) } } label: { Label("As filmed", systemImage: "video") }
                .help("Look at the body the way the video was filmed (square on and level, from where the camera stood): the cut-out can only line up from there.")
            Button {
                var views = savedViews
                views[viewKey(clip)] = ReferenceView(yaw: camera.yaw, pitch: camera.pitch, distance: camera.distance, panX: camera.panX, panY: camera.panY,
                                                     closeUp: camera.closeUp, flat: camera.flat, x: referenceOffset.width, y: referenceOffset.height,
                                                     width: referenceWidth, opacity: referenceOpacity)
                savedViews = views
            } label: { Label("Save", systemImage: "camera.badge.ellipsis") }
                .help("Keep this view and where the cut-out sits, for this clip: once they line up, come back to it with Saved (V).")
            Button {
                guard let v = saved else { return }
                var c = StageCamera(yaw: v.yaw, pitch: v.pitch, distance: v.distance, closeUp: v.closeUp)
                c.panX = v.panX; c.panY = v.panY; c.flat = v.flat
                withAnimation(.easeInOut(duration: 0.3)) { camera = c }
                referenceOffset = CGSize(width: v.x, height: v.y)
                referenceWidth = v.width
                referenceOpacity = v.opacity
                showsReference = true
            } label: { Label("Saved", systemImage: "camera.viewfinder") }
                .disabled(saved == nil)
                .keyboardShortcut("v", modifiers: [])
                .help(saved == nil ? "No view saved for this clip yet: line the cut-out up with the body, then Save."
                      : "Back to the view saved for this clip, with the cut-out where it was (V).")
            Spacer(minLength: 0)
        }
        .controlSize(.small)
    }

    /// The clip's player cut out, over the stage: see-through, moved by its top-left dot and sized by
    /// its bottom-right one; nothing else on it takes the pointer.
    @ViewBuilder private func reference(_ clip: Clip) -> some View {
        if showsReference, let cutout = clip.cutout, cutout.state == .ready {
            GeometryReader { space in
                let w = referenceWidth
                let mid = CGPoint(x: space.size.width / 2 + referenceOffset.width, y: space.size.height / 2 + referenceOffset.height)
                // Its dots at its corners, kept on the stage however big it's made or wherever it's put (clear
                // of the view buttons along the top and the timeline along the bottom).
                let inside = { (p: CGPoint) in
                    CGPoint(x: min(max(16, p.x), space.size.width - 16), y: min(max(64, p.y), max(64, space.size.height - 170)))
                }
                ZStack {
                    CutoutLayer(clip: clip, cutout: cutout)
                        .frame(width: w, height: w)
                        .opacity(referenceOpacity)
                        .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.white.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                        .position(mid)
                        .allowsHitTesting(false)
                    referenceDot("arrow.up.and.down.and.arrow.left.and.right")
                        .position(inside(CGPoint(x: mid.x - w / 2, y: mid.y - w / 2)))
                        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { drag in
                                let start = referenceDragFrom ?? referenceOffset
                                referenceDragFrom = start
                                referenceOffset = CGSize(width: start.width + drag.translation.width, height: start.height + drag.translation.height)
                            }
                            .onEnded { _ in referenceDragFrom = nil })
                        .help("Drag to move the cut-out over the body.")
                    referenceDot("arrow.up.left.and.arrow.down.right")
                        .position(inside(CGPoint(x: mid.x + w / 2, y: mid.y + w / 2)))
                        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { drag in
                                let start = referenceSizeFrom ?? referenceWidth
                                referenceSizeFrom = start
                                referenceWidth = min(4000, max(80, start + drag.translation.width + drag.translation.height))
                            }
                            .onEnded { _ in referenceSizeFrom = nil })
                        .help("Drag to make the cut-out bigger or smaller, to match the body.")
                }
            }
        }
    }

    private func referenceDot(_ symbol: String) -> some View {
        Circle().fill(Color.white).frame(width: 16, height: 16)
            .overlay(Image(systemName: symbol).font(.system(size: 8, weight: .bold)).foregroundStyle(.black))
            .shadow(radius: 2)
            .contentShape(Circle().inset(by: -6))
    }

    // MARK: Layers

    /// The clip to a frame, choosing the stretch it's in (none: none chosen).
    private func go(_ clip: Clip, to t: Double, choosing spans: [JointSpan]) {
        if let s = spans.last(where: { $0.contains(t, near: Self.near) }) { spanID = s.id } else { spanID = nil }
        seek(clip, to: t)
    }

    /// Seconds said short: "0.25 s", "0.5 s", "2 s".
    private static func seconds(_ s: Double) -> String {
        s == s.rounded() ? "\(Int(s)) s" : String(format: "%g s", s)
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

    /// Every joint that can be turned, in groups down the body: the one chosen highlighted, those set
    /// by hand here marked with a diamond (and counted on their group).
    private func jointTree(_ clip: Clip, side: BodySide?, edited: Set<String>) -> some View {
        let chosen = fixPick == StageEditing.racket ? nil : BodyCharacter.mannequin?.parent(of: fixPick)
        let mark = Self.bodyMark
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
                                        Button { fixChoose(item.point); fixOpened.insert("At this frame") } label: {
                                            HStack(spacing: 3) {
                                                Text(["Knuckle", "Middle", "End"][min(2, k)])
                                                if edited.contains(item.joint) {
                                                    Circle().fill(mark).frame(width: 6, height: 6)
                                                } else if hasMoments(clip, item.joint, side: side) {
                                                    Circle().stroke(mark, lineWidth: 1).frame(width: 5, height: 5)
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
                                        .help("The \(Self.label(item.joint).lowercased())\(edited.contains(item.joint) ? ": set by hand here" : "").\(hasMoments(clip, item.joint, side: side) ? " Right-click (or press and hold) to delete what's set." : "")")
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
                        let points = group.rows.flatMap { $0 }.map(\.point)
                        let all = points.allSatisfy { !fixHiddenPoints.contains($0) }, none = points.allSatisfy { fixHiddenPoints.contains($0) }
                        Button { fixShowPoints(points, !all) } label: { Image(systemName: all ? "eye" : none ? "eye.slash" : "eye.trianglebadge.exclamationmark") }
                            .buttonStyle(.plain)
                            .foregroundStyle(Theme.secondary)
                            .help(all ? "Hide this group's dots on the body in Body mode." : "Show all of this group's dots on the body in Body mode.")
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
            Button { fixChoose(item.point); fixOpened.insert("At this frame") } label: {
                HStack(spacing: 8) {
                    Rectangle().fill(Color.white.opacity(0.18)).frame(width: 1.5)
                    Circle().fill(chosen ? Color.white : Color.white.opacity(0.35)).frame(width: 6, height: 6)
                    Text(item.name)
                    Spacer()
                    if edited {
                        Circle().fill(mark).frame(width: 7, height: 7)
                    } else if has {
                        Circle().stroke(mark, lineWidth: 1.2).frame(width: 6, height: 6)
                    }
                }
                .padding(.leading, 12).padding(.trailing, 6)
                .frame(height: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Choose the \(item.name.lowercased()), then turn it with the handle, type its Bend, Side and Twist (At this frame), or drag its dot on the body\(edited ? ". Set by hand at this frame (the filled diamond)." : has ? ". Set by hand at other frames (the outline)." : ".")")
            let seen = !fixHiddenPoints.contains(item.point)
            Button { fixShowPoints([item.point], !seen) } label: { Image(systemName: seen ? "eye" : "eye.slash") }
                .buttonStyle(.plain)
                .foregroundStyle(seen ? Theme.secondary : Theme.secondary.opacity(0.5))
                .help(seen ? "Its dot shows on the body in Body mode: click to hide it." : "Its dot's hidden on the body in Body mode: click to show it.")
            if has {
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
        Button("Delete its key at this frame", role: .destructive) { deleteMoments(clip, joint, side: side, here: true) }
            .disabled(!hasMomentHere(clip, joint, side: side))
        Button("Delete all its keys", role: .destructive) { deleteMoments(clip, joint, side: side, here: false) }
            .disabled(!hasMoments(clip, joint, side: side))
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
            HStack {
                Text("Show").font(.callout.weight(.semibold))
                Spacer()
                Button { showsJoints.toggle() } label: {
                    Label(showsJoints ? "Hide joints" : "Show joints", systemImage: showsJoints ? "circle.grid.cross" : "circle.grid.cross.fill")
                }
                .controlSize(.small)
                .keyboardShortcut("j", modifiers: [])
                .help(showsJoints ? "Hide every joint's dot and mark on the body (J): only the racket can be chosen on the stage (or a joint from the Joint menu). Whether they show when Fix opens is in Settings."
                                  : "Show the joints' dots and marks on the body again (J), to choose and drag them.")
            }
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

    /// The clips the racket can be found for: in the layout, with the body found in 3D; and the hand that
    /// grips, where that's known (else it's found in the video first).
    private var racketFindable: [(index: Int, clip: Clip, side: BodySide?)] {
        loaded.compactMap { item in
            guard item.clip.url != nil, item.clip.motion?.motion != nil else { return nil }
            return (item.index, item.clip, grips[item.index])
        }
    }

    /// The racket found in the video (`RacketFinder`) for each clip it can be (`racketFindable`), one after
    /// the other: made into racket moments kept apart from what's set by hand (found again, replaced).
    private func findRacket() {
        guard let character = BodyCharacter.mannequin else { return }
        let clips = racketFindable
        for item in clips { clearEdits(item.clip) }
        findNote = nil
        findTask = Task { @MainActor in
            defer { finding = nil; findTask = nil }
            var notes: [String] = []
            var found: (index: Int, clip: Clip)?
            for (index, clip, known) in clips {
                guard let url = clip.url, let motion = clip.motion?.motion else { continue }
                let range = clip.trimStart...max(clip.trimStart + 0.01, clip.end)
                let mirrored = clip.engine.mirroredHorizontally
                let hold = clip.hold
                let name = index == 0 ? "A" : "B"
                finding = (index, 0)
                // The hand that holds the racket, from the video, where the movement didn't say.
                var side = known
                if side == nil {
                    side = await Task.detached(priority: .userInitiated) { await RacketFinder.hand(url: url, range: range, mirrored: mirrored) }.value
                    guard !Task.isCancelled else { return }
                    if let side { grips[index] = side; clip.racketHand = side }
                }
                guard let side else { notes.append("\(name): no racket held clearly enough in the video to tell which hand holds it."); continue }
                let seen = await Task.detached(priority: .userInitiated) {
                    await RacketFinder.seen(url: url, range: range, mirrored: mirrored, side: side) { done in
                        Task { @MainActor in if finding?.index == index { finding = (index, done) } }
                    }
                }.value
                guard !Task.isCancelled else { return }
                guard let seen else { notes.append("\(name): the racket finder isn't on this device."); continue }
                let layers = clip.layers
                clip.racketSeen = seen
                let keys = character.racketKeys(seen, motion: motion, side: side, hold: hold, edits: { layers.edits(at: $0) },
                                                marks: clip.racketMarks)
                guard !keys.isEmpty else { notes.append("\(name): the racket wasn't clear enough in the video to follow."); continue }
                clip.detectedRacket = keys
                clip.showsFoundRacket = true
                if found == nil { found = (index, clip) }
                let clear = seen.filter { !$0.filled }.count, lying = seen.filter { $0.lie != nil }.count
                notes.append("\(name): racket found in \(clear) frames (its lean and face in \(lying)), \(seen.count - clear) filled in between.")
            }
            #if DEBUG
            // Found: straight on to putting it right on the video (Fix, Edit on video), the first clip found.
            if let found {
                if fixing != nil && fixing != found.index { endFix() }
                if fixing == nil {
                    fixing = found.index
                    fixBodyWorkedIn(found.clip)
                    resolveRacket()
                }
                fixChoose(StageEditing.racket)
                showsJoints = false
                fixHeadApplied = false
                fixHeadEditing = true; showsVideo = true
            }
            #endif
            findNote = notes.joined(separator: "\n")
            let said = findNote
            try? await Task.sleep(for: .seconds(8))
            if findNote == said { findNote = nil }
        }
    }

    // MARK: Fix mode

    /// The Fix panel, while a clip's racket is being put right (debug builds only).
    @ViewBuilder private var fixPanel: some View {
        #if DEBUG
        if let index = fixing, reelClip == nil, comparison.clips.indices.contains(index) {
            // (Clear of the timeline under it, which runs the whole width.)
            VStack(spacing: 0) {
                ScrollView {
                    fixCard(comparison.clips[index], index: index).padding(8)
                }
                .background(Color.black)
                Color.clear.frame(height: Self.timelineInset + 28).allowsHitTesting(false)
            }
            .frame(width: fixPanelWidth)
            .overlay(alignment: .leading) { SidebarEdge(width: $fixPanelWidth, range: 320...720, leading: true, what: "the Fix panel") }
        }
        #endif
    }

    #if DEBUG
    /// The racket worked out again from what was seen, round the marks set by hand (away from the main
    /// thread), and shown.
    private func resolveRacket() {
        guard let index = fixing, comparison.clips.indices.contains(index) else { return }
        let clip = comparison.clips[index]
        guard let character = BodyCharacter.mannequin, !clip.racketSeen.isEmpty,
              let side = grips[index] ?? clip.racketHand ?? seenHand(clip.racketSeen) else { return }
        // (The racket shown on the stage too, in the hand it was seen in; the body steadied for that hand
        // first, as the stage shows it, so what's worked out doesn't change when it's steadied after.)
        if grips[index] == nil { grips[index] = side }
        clip.motion?.steady(gripping: side, smoothing: clip.bodySmooth)
        guard let motion = clip.motion?.motion else { return }
        let seen = clip.racketSeen, marks = clip.racketMarks, hold = clip.hold, layers = clip.layers
        fixWorking = true
        Task { @MainActor in
            let solve = await Task.detached(priority: .userInitiated) {
                character.racketSolve(seen, motion: motion, side: side, hold: hold, edits: { layers.edits(at: $0) }, marks: marks)
            }.value
            // (Marked again meanwhile, or left: the newer one's coming, or none's wanted.)
            guard fixing == index, clip.racketMarks == marks, grips[index] == side else { return }
            clip.detectedRacket = solve.keys
            clip.showsFoundRacket = true
            fixSolve = solve
            fixSolveCount += 1
            fixPreview = nil
            clip.fixShown = true
            clip.fixUnsure = solve.frames.filter(\.unsure).map(\.time)
            fixWorking = false
            fixRetrail()
        }
    }

    /// The keys and how the stretches between them go, as one value to watch.
    private var fixKeysState: String {
        guard let index = fixing, comparison.clips.indices.contains(index) else { return "" }
        let clip = comparison.clips[index]
        return "\(index)|\(clip.racketKeys.hashValue)|\(clip.racketSmoothFrom)"
    }

    /// The racket's head frame by frame as shown (through the keys), and as detected (while there are
    /// keys), where the stage shows them (away from the main thread).
    private func fixRetrail() {
        guard let index = fixing, comparison.clips.indices.contains(index) else { return }
        let clip = comparison.clips[index]
        guard let character = BodyCharacter.mannequin, let side = grips[index], let motion = clip.motion?.motion else { return }
        let shown = clip.foundRacket, detected = clip.racketKeys.isEmpty ? [] : clip.detectedRacket
        let hold = clip.hold, layers = clip.layers
        let times = fixTimes(clip), yaw = fixYaw(clip), steady = Self.racketSteadying
        fixTrailRun += 1
        let run = fixTrailRun
        Task { @MainActor in
            let (trail, faint) = await Task.detached(priority: .userInitiated) {
                // (Where the stage shows it: the body turned to face the front, the racket put out of the body.)
                func heads(_ keys: [RacketKey]) -> [(time: Double, head: SIMD3<Float>, grip: SIMD3<Float>)] {
                    guard !keys.isEmpty else { return [] }
                    return times.compactMap { t in
                        guard let pose = motion.pose(at: t)?.turned(by: yaw) else { return nil }
                        let around = (1...steady).flatMap { [-Double($0), Double($0)] }.compactMap { motion.pose(at: t + $0 / 30)?.turned(by: yaw) }
                        guard let at = character.racketHead(pose, side: side, hold: hold, placed: RacketPlacement.at(t, keys: keys),
                                                            edits: layers.edits(at: t), clear: true, around: around) else { return nil }
                        return (t, at.head, at.grip)
                    }
                }
                return (heads(shown), heads(detected))
            }.value
            guard run == fixTrailRun, fixing == index else { return }
            fixTrail = trail
            fixDetectedTrail = faint
            fixPreview = nil
        }
    }

    /// How far the stage turns the clip's body about the upright (to face the front): Fix mode works
    /// where the stage shows it, and turns what's set back for the movement as found.
    private func fixYaw(_ clip: Clip) -> Double {
        faceSame ? -(clip.motion?.motion?.poses.compactMap { $0 }.first?.facing ?? 0) : 0
    }

    /// A way on the stage turned back to the movement as found.
    private static func unturned(_ v: SIMD3<Float>, by yaw: Double) -> SIMD3<Float> {
        let w = Vec3(Double(v.x), Double(v.y), Double(v.z)).turned(by: -yaw)
        return SIMD3(Float(w.x), Float(w.y), Float(w.z))
    }

    /// The poses either side the stage evens the racket's turn out over, at a time.
    private func fixAround(_ clip: Clip, at t: Double) -> [Pose3D] {
        (1...Self.racketSteadying).flatMap { [-Double($0), Double($0)] }.compactMap { pose(clip, at: t + $0 / 30) }
    }

    /// Where the body's moved across the floor at a time, from where it's shown now (the stage moves the
    /// figure as it travels; the trail's points are where its own frame had it).
    private func fixOffset(_ clip: Clip, at t: Double) -> SIMD3<Float> {
        guard travels, reelClip == nil else { return .zero }
        let a = travel(clip, at: t), b = travel(clip)
        return SIMD3(Float(a.x - b.x), Float(a.y - b.y), Float(a.z - b.z))
    }

    /// How much of the swing the trail shows (and a stroke can reach): a little either side of the
    /// moment shown, a second either side, or the whole clip, with the body faint at a few frames along it.
    enum FixPath: String, CaseIterable { case none = "None", near = "Near", swing = "Swing", whole = "Whole" }

    /// A frame's racket put right on the video, not applied yet: drawn so (with the picture's fit then),
    /// hidden (left out), or back to what was detected.

    /// The racket's handles on the video: where the hand holds it, the middle of its head, the edge of its
    /// head (its face), and the whole of it.
    enum RigHandle { case grip, head, bottom, left, right, whole }

    /// A frame's racket as the 3D has it now, drawn over the picture: the rig, the way it goes, how far
    /// the middle of its strings is from where it's held, and its size.
    struct RigBase { var rig: RacketRig2D; var along: SIMD3<Float>; var face: SIMD3<Float>; var reach: Float; var size: Float }
    /// What Fix mode works out (Finish and what it made), in the app's log.
    static let fixLog = Logger(subsystem: "com.ljworkshop.mimesis", category: "Fix")

    /// What can be shown over the stage while fixing.
    enum FixShow: String, CaseIterable { case head = "Head", path = "Path", detected = "Detected", rackets = "Rackets", bodies = "Bodies", choices = "Choices", rings = "Rings", video = "On video" }

    private func showing(_ what: FixShow) -> Bool { fixHandles && fixShows.contains(what) }

    /// The stretch being put right: from its start to its end as set (without cutting the video), or the
    /// segment's share of the clip.
    private func fixSpan(_ clip: Clip) -> ClosedRange<Double> {
        if let span = clip.fixSpan { return span }
        let r = comparison.range
        var a = comparison.clipTime(clip, at: r.lowerBound), b = comparison.clipTime(clip, at: r.upperBound)
        a = max(clip.trimStart, a); b = min(clip.end, b)
        return b > a ? a...b : clip.trimStart...max(clip.trimStart + 0.01, clip.end)
    }

    private func fixRange(_ clip: Clip) -> ClosedRange<Double> {
        let t = now(clip), span = fixSpan(clip)
        func within(_ r: ClosedRange<Double>) -> ClosedRange<Double> {
            let a = max(span.lowerBound, r.lowerBound), b = min(span.upperBound, r.upperBound)
            return b > a ? a...b : r
        }
        switch fixPath {
        case .none: return t...t
        case .near: return within((t - 0.4)...(t + 0.4))
        case .swing: return within((t - 1)...(t + 1))
        case .whole: return span
        }
    }

    /// The body faint at a few frames along the trail (Swing, Whole), its racket in its hand.
    private func fixGhosts(_ items: [(index: Int, clip: Clip)]) -> [StageFigure] {
        guard fixPath != .near, fixPath != .none, showing(.bodies), let index = fixing, let item = items.first(where: { $0.index == index }), let side = grips[index] else { return [] }
        let clip = item.clip, range = fixRange(clip), count = 8, t = now(clip)
        return (0..<count).compactMap { k in
            let at = range.lowerBound + (range.upperBound - range.lowerBound) * Double(k) / Double(count - 1)
            guard abs(at - t) > 0.05, let pose = pose(clip, at: at) else { return nil }
            var ghost = StageFigure(id: "\(index == 0 ? "A" : "B")~\(k)", pose: pose, color: Self.colors[index], opacity: 0.16,
                                    shift: travels && reelClip == nil ? travel(clip, at: at) : .zero,
                                    character: BodyCharacter.mannequin, grip: side, racket: held(clip))
            ghost.placed = clip.foundRacket.isEmpty ? nil : RacketPlacement.at(at, keys: clip.foundRacket)
            ghost.edits = clip.edits(at: at)
            ghost.look = clip.racketLook
            ghost.skin = look.skin
            return ghost
        }
    }

    /// What the racket's worked out from while fixing, as one value to watch.
    private var fixState: String {
        guard let index = fixing, comparison.clips.indices.contains(index) else { return "" }
        let clip = comparison.clips[index]
        return "\(index)|\(clip.racketMarks.hashValue)|\(grips[index]?.rawValue ?? "-")|\(clip.bodySmooth)|\(clip.hold.hashValue)"
    }

    /// Every frame of the clip: the moments seen, and a frame apart where nothing was.
    private func fixTimes(_ clip: Clip) -> [Double] {
        let seen = clip.racketSeen.map(\.time).sorted()
        guard let first = seen.first, let last = seen.last else { return [] }
        let frame = 2 * halfFrame(clip)
        var times: [Double] = [], k = 0
        var t = first
        while t <= last + frame / 2 {
            while k + 1 < seen.count, seen[k + 1] <= t + frame / 2 { k += 1 }
            let near = seen[k]
            times.append(abs(near - t) < frame / 2 ? near : t)
            t = (times.last ?? t) + frame
        }
        return times
    }

    /// The stage while fixing: drawing, while Draw is on; otherwise a ring round the racket's handle, to
    /// turn its strings about its length at the frame shown.
    private var fixEditing: StageEditing? {
        guard let index = fixing, comparison.clips.indices.contains(index) else { return nil }
        let clip = comparison.clips[index]
        // The racket's own movement on the stage: its handle to move and turn it at the frame shown.
        if fixRacketFree, let gizmo = fixFreeGizmo(clip) {
            return StageEditing(figure: index == 0 ? "A" : "B", pickable: [], pick: { _ in }, drag: { _, _, _ in },
                                dotColor: Self.color(dotHex), dotSize: CGFloat(dotSize), showsDots: false, edited: [],
                                editedColor: Self.color(editedHex), originalColor: Self.color(originalHex), showsOriginal: false,
                                gizmo: gizmo, racketChosen: false, chosenColor: Self.color(editedHex))
        }
        let side = grips[index]
        let joint = fixPick == StageEditing.racket ? nil : fixPick
        // A joint chosen: only its dot (and the racket); else every joint's, to choose one.
        // Body mode: every joint's dot that's shown (as chosen in Body's list) and the one chosen; Racket
        // mode: the joint chosen alone, if any.
        let shown = (BodyCharacter.mannequin?.draggableJoints ?? []).filter { !fixHiddenPoints.contains($0) }
        var pickable: [String] = fixDrawing || !fixHandles ? []
            : showsJoints ? shown + (joint.map { shown.contains($0) ? [] : [$0] } ?? []) : joint.map { [$0] } ?? []
        if side != nil && !fixDrawing && fixHandles { pickable.append(StageEditing.racket) }
        let gizmo: StageGizmo? = fixDrawing || !showing(.rings) || !showsGizmo ? nil
            : joint == nil ? fixRing(clip, index: index) : fixJointGizmo(clip, point: joint!, side: side)
        return StageEditing(figure: index == 0 ? "A" : "B", pickable: pickable, pick: { name in fixChoose(name) },
                            drag: { name, ray, ended in
                                // (A joint's dot dragged: it turns to point there. The racket's picked, not dragged.)
                                guard name != StageEditing.racket, let pose = pose(clip) else { return }
                                drag(clip, point: name, side: side, pose: pose, to: ray)
                            },
                            dotColor: Self.color(dotHex), dotSize: CGFloat(dotSize), showsDots: !fixDrawing && fixHandles && (showsJoints || joint != nil),
                            edited: showsJoints ? editedJoints(clip, side: side).compactMap { Self.pointOf[$0] } : [],
                            editedColor: Self.color(editedHex), originalColor: Self.color(originalHex), showsOriginal: showsOriginal,
                            gizmo: gizmo, racketChosen: false, chosenColor: Self.color(editedHex),
                            draw: fixDrawing ? { points, ray, ended in
                                if ended { fixStroke(clip, points: points, ray: ray) }
                            } : nil, strokeColor: Theme.accent)
    }

    /// A joint (its point) or the racket chosen to put right: its group of joints opened.
    private func fixChoose(_ name: String) {
        fixPick = name
        // (Editing the body on the video: the same joint chosen there.)
        if fixHeadEditing, fixVideoBody, let character = BodyCharacter.mannequin {
            let joint = character.parent(of: name) ?? name
            if let m = Self.markable.first(where: { $0.skeleton == joint || $0.skeleton == name }) { fixBodyPick = m.joint.rawValue }
        }
        if name != StageEditing.racket { choose(name); showsJoints = true }
    }

    /// The handle on a joint chosen in Fix (as in Adjust): turned, it and everything beyond it turn; slid,
    /// the joint moves (the wrist or ankle by the whole arm or leg). Set at the frame shown.
    private func fixJointGizmo(_ clip: Clip, point: String, side: BodySide?) -> StageGizmo? {
        guard let character = BodyCharacter.mannequin, let joint = character.parent(of: point), let pose = pose(clip),
              fingerJoint(turnedBy: point, side: side) == nil else { return nil }
        let hold = side == nil ? nil : held(clip), edits = shownEdits(clip, side: side)
        guard let at = character.place(of: joint, pose, grip: side, hold: hold, edits: edits) else { return nil }
        var axes: [SIMD3<Float>] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
        if localAxes, let own = character.jointAxes(joint, end: point, pose, grip: side, hold: hold, edits: edits) {
            axes = [own.bend, own.twist, own.side]
        }
        return StageGizmo(origin: at, axes: axes, moves: character.parent(of: joint) != nil, turns: true, scales: .none, size: CGFloat(gizmoSize)) { change, ended in
            let from = gizmoFrom ?? (clip.edits(at: now(clip)), nil)
            gizmoFrom = ended ? nil : from
            switch change {
            case .turn(let axis, let by):
                let shown = shownEdits(clip, side: side, edits: from.edits)
                if let total = character.turnJoint(joint, about: axis, pose, grip: side, hold: hold, edits: shown, by: by) {
                    setJoint(clip, joint, total: kept(total, joint, edits: from.edits, shown: shown))
                }
            case .move(let by):
                guard let start = character.place(of: joint, pose, grip: side, hold: hold, edits: from.edits),
                      let moved = character.moveJoint(joint, to: start + by, pose, grip: side, hold: hold, edits: from.edits) else { return }
                let before = clip.edits(at: now(clip))
                for (name, turn) in moved where before[name] != turn { setJoint(clip, name, total: turn) }
            case .scale:
                break
            }
        }
    }

    /// The joint chosen in Fix: its turn by hand at the frame shown about its own three ways (Bend,
    /// Side, Twist: the gizmo's red, blue and green when it's on its own axes), each typed or stepped a
    /// degree; 0 is as found.
    @ViewBuilder private func fixJointFields(_ clip: Clip, point: String, side: BodySide?) -> some View {
        if let character = BodyCharacter.mannequin, let joint = character.parent(of: point), let pose = pose(clip) {
            let hold = side == nil ? nil : held(clip), shown = shownEdits(clip, side: side), edits = clip.edits(at: now(clip))
            HStack(spacing: 6) {
                Text(Self.label(joint)).font(.caption.weight(.bold))
                Text("turned by hand, in degrees about its own axes").font(.caption2).foregroundStyle(Theme.secondary)
                Spacer()
                Button { fixChoose(StageEditing.racket) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.secondary)
                    .keyboardShortcut(.cancelAction)
                    .help("Back to the racket: every joint's dot shows again (Esc).")
            }
            if let finger = fingerJoint(turnedBy: point, side: side) {
                let was = held(clip).fingers[finger] ?? FingerBend()
                HStack(spacing: 6) {
                    fixAngle("Bend", value: Double(was.bend), range: -60...60, help: "Closed towards the palm (more) or opened (less), on top of how the grip closes it; it stops at the handle. Type or step 1°.") {
                        setFinger(clip, finger, total: FingerBend(bend: Float($0).rounded(), spread: was.spread))
                    }
                    fixAngle("Spread", value: Double(was.spread), range: -30...30, help: "Turned sideways: towards the thumb (more) or away (less). Type or step 1°.") {
                        setFinger(clip, finger, total: FingerBend(bend: was.bend, spread: Float($0).rounded()))
                    }
                }
                Text("A finger of the hand holding the racket: it never goes into the handle.")
                    .font(.caption2).foregroundStyle(Theme.secondary)
            } else if let read = character.jointTurnByHand(joint, end: point, pose, grip: side, hold: hold, edits: shown),
                      let axes = character.jointAxes(joint, end: point, pose, grip: side, hold: hold, edits: shown) {
                let set = { (axis: SIMD3<Float>, was: Float, to: Double) in
                    let by = (Float(to) - was) * .pi / 180
                    guard abs(by) > 1e-5, let total = character.turnJoint(joint, about: axis, pose, grip: side, hold: hold, edits: shown, by: by) else { return }
                    setJoint(clip, joint, total: kept(total, joint, edits: edits, shown: shown))
                }
                HStack(spacing: 6) {
                    fixAngle("Bend", value: Double(read.bend), range: -180...180, help: "Bent forwards or back (about the line across the body): the gizmo's red ring on Own axes. Degrees from as found; type or step 1°.") {
                        set(axes.bend, read.bend, $0)
                    }
                    fixAngle("Side", value: Double(read.side), range: -180...180, help: "Turned to one side or the other: the gizmo's blue ring on Own axes. Degrees from as found; type or step 1°.") {
                        set(axes.side, read.side, $0)
                    }
                    fixAngle("Twist", value: Double(read.twist), range: -180...180, help: "Twisted about the part's own length: the gizmo's green ring on Own axes. Degrees from as found; type or step 1°.") {
                        set(axes.twist, read.twist, $0)
                    }
                }
                HStack(spacing: 4) {
                    Button { _ = spanHere(clip); deleteMoments(clip, joint, side: side, here: true) } label: {
                        Label("As found here", systemImage: "arrow.counterclockwise").font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(ChipStyle(active: false))
                    .fixedSize()
                    .disabled(!editedJoints(clip, side: side).contains(joint))
                    .help("Take what's set on this joint at this frame away: it's as found (or worked out from the frames set either side).")
                    Spacer()
                }
            }
        }
    }

    /// The ring round the racket's handle at the frame shown: turned, the strings turn about its length
    /// (set when let go, and worked out again round it).
    /// The racket at the frame shown as the stage shows it (put out of the body, evened out over the
    /// frames round it): where it's held and its axes, worked out once for each frame and solve.
    private func fixPivot(_ clip: Clip, index: Int)
        -> (pivot: (grip: SIMD3<Float>, along: SIMD3<Float>, face: SIMD3<Float>, across: SIMD3<Float>), placed: RacketPlacement, pose: Pose3D,
            character: BodyCharacter, side: BodySide, t: Double)? {
        let t = now(clip)
        // (Any frame: one the finder saw nothing at can be keyed too.)
        guard let character = BodyCharacter.mannequin, let side = grips[index], !clip.foundRacket.isEmpty,
              let pose = pose(clip, at: t), let placed = RacketPlacement.at(t, keys: clip.foundRacket)
        else { return nil }
        let key = "\(t)|\(fixSolveCount)|\(clip.racketKeys.hashValue)|\(clip.racketSmoothFrom)|\(side)|\(fixYaw(clip))"
        if let kept = fixCache.pivots[key] { return (kept, placed, pose, character, side, t) }
        guard let made = character.racketPivot(pose, side: side, hold: clip.hold, placed: placed,
                                               edits: clip.edits(at: t), clear: true, around: fixAround(clip, at: t)) else { return nil }
        if fixCache.pivots.count > 400 { fixCache.pivots.removeAll() }
        fixCache.pivots[key] = made
        return (made, placed, pose, character, side, t)
    }

    /// The strings' turn set by hand at the frame shown (radians).
    private func fixTwistHere(_ clip: Clip) -> Float {
        let half = halfFrame(clip), at = fixTime(clip)
        return clip.racketMarks.compactMap { m -> Float? in
            if case let .twist(by) = m.kind, abs(m.time - at) < half { return by } else { return nil }
        }.first ?? 0
    }

    private func fixRing(_ clip: Clip, index: Int) -> StageGizmo? {
        guard let (pivot, placed, pose, character, side, t) = fixPivot(clip, index: index) else { return nil }
        // Adjust's handle: the arrows slide the racket (the hand left where it is), the arcs turn it about
        // where it's held, the box sizes it; on the stage's axes or its own (across, along, its face).
        return StageGizmo(origin: pivot.grip, axes: localAxes ? [pivot.across, pivot.along, pivot.face] : [[1, 0, 0], [0, 1, 0], [0, 0, 1]],
                          moves: true, turns: true, scales: .uniform, size: CGFloat(gizmoSize)) { change, ended in
            let start = fixGizmoStart ?? placed
            fixGizmoStart = ended ? nil : start
            switch change {
            case .turn(let axis, let by):
                fixTwistDrag = ended ? nil : by
                // Shown turned at once (the hand turning with it), set when let go.
                guard let turned = character.racketTurned(start, pose, side: side, hold: clip.hold, edits: clip.edits(at: t), about: axis, by: by) else { return }
                fixPreview = (t, turned)
                if ended { fixEdit(clip, turned, at: t, along: pivot.along, axis: axis, by: by) }
            case .move(let by):
                // (Slid or sized: only a key holds that; one's made here if there's none.)
                var moved = start
                moved.lift = start.lift + by
                fixPreview = (t, moved)
                if ended { fixSetKey(clip, moved, at: t) }
            case .scale(_, let by):
                var sized = start
                sized.size = min(1.6, max(0.5, (start.size * by * 100).rounded() / 100))
                fixPreview = (t, sized)
                if ended { fixSetKey(clip, sized, at: t) }
            }
        }
    }

    /// The key at a frame set to the racket as placed (made there if there's none): one step to undo.
    private func fixSetKey(_ clip: Clip, _ placed: RacketPlacement, at t: Double) {
        let half = halfFrame(clip)
        // (A key set where one's hidden takes its place.)
        if clip.racketHiddenKeys.contains(where: { abs($0.time - t) < half }) { clip.racketHiddenKeys.removeAll { abs($0.time - t) < half } }
        // (Set in 3D now, whether or not it was made on the video.)
        if clip.racketVideoKeys.contains(where: { abs($0 - t) < half }) { clip.racketVideoKeys.removeAll { abs($0 - t) < half } }
        var keys = clip.racketKeys.filter { abs($0.time - t) >= half }
        keys.append(RacketKey(time: t, turn: placed.turn, size: placed.size, lift: placed.lift))
        keys.sort { $0.time < $1.time }
        clip.racketKeys = keys
    }

    /// The key at a frame, if there's one.
    private func fixKeyAt(_ clip: Clip, _ t: Double) -> RacketKey? {
        let half = halfFrame(clip)
        return clip.racketKeys.first { abs($0.time - t) < half }
    }

    /// How the strings are turned about the handle (degrees): 0° facing level (the face upright, as at a
    /// flat hit), more as they turn to face up (open), less as they face down (closed).
    private static func stringsAngle(along: SIMD3<Float>, face: SIMD3<Float>) -> (degrees: Double, axis: SIMD3<Float>) {
        let up = SIMD3<Float>(0, 1, 0)
        var level = simd_cross(up, along)
        if simd_length(level) < 1e-4 { level = simd_cross(SIMD3(0, 0, 1), along) }
        level = simd_normalize(level)
        // (Turning about the handle the right-hand way takes `level` towards `lift`; `lift` the side facing up.)
        var axis = simd_normalize(along), lift = simd_cross(axis, level)
        if lift.y < 0 { axis = -axis; lift = -lift }
        // (Either face is the strings: the one nearer `level`.)
        var f = face
        if simd_dot(f, level) < 0 { f = -f }
        return (Double(atan2(simd_dot(f, lift), simd_dot(f, level))) * 180 / .pi, axis)
    }

    /// What was detected at the frame shown, put right (no key there): the way the racket goes (if it was swung) and its
    /// strings' spin, in one step to undo.
    private func fixKey(_ clip: Clip, along: SIMD3<Float>?, twist: Float) {
        let t = fixTime(clip), half = halfFrame(clip)
        var marks = clip.racketMarks
        if let along {
            marks.removeAll { abs($0.time - t) < half && !$0.kind.isBeside }
            marks.append(RacketMark(time: t, kind: .aim(x: along.x, y: along.y, z: along.z)))
        }
        marks.removeAll { abs($0.time - t) < half && $0.kind.isTwist }
        if abs(twist) > 0.001 { marks.append(RacketMark(time: t, kind: .twist(by: twist))) }
        marks.sort { $0.time < $1.time }
        clip.racketMarks = marks
    }


    /// A turn of the racket at the frame shown (`turned`, as `racketTurned` gives it, about `axis` by
    /// `by`): the key there set, if there's one; else what was detected put right, as a way drawn and
    /// the strings' spin (worked out again round it).
    private func fixEdit(_ clip: Clip, _ turned: RacketPlacement, at t: Double, along: SIMD3<Float>, axis: SIMD3<Float>, by: Float) {
        if fixKeyAt(clip, t) != nil { fixSetKey(clip, turned, at: t); return }
        let q = simd_quatf(angle: by, axis: simd_normalize(axis))
        let way = simd_normalize(along)
        let spin = 2 * atan2(simd_dot(q.imag, way), q.real)
        let to = q.act(way)
        let swung = simd_dot(to, way) < 0.9999995
        fixKey(clip, along: swung ? Self.unturned(to, by: fixYaw(clip)) : nil, twist: remainder(fixTwistHere(clip) + spin, 2 * .pi))
    }

    /// Editing on the video: the fixed clip's figure on the stage at the frame shown with what's drawn
    /// on the video worked in at once (a look only: Make 3D makes it): the body turned onto its marks
    /// there (or Finish's in-betweens), on your own edits; the racket placed in the hand as its 2D key (or
    /// in-between) has it, else as the 3D has it. Worked out once a frame and drawing (`fixLive`).
    private func fixLiveApply(_ figure: inout StageFigure, _ clip: Clip) {
        let t = fixTime(clip), half = halfFrame(clip)
        // (Playing: the 3D as it is, nothing worked out frame by frame.)
        if !clip.showsFoundRacket { figure.placed = nil }
        if clip.engine.isPlaying {
            figure.placed = clip.showsFoundRacket && !clip.foundRacket.isEmpty ? RacketPlacement.at(t, keys: clip.foundRacket) : nil
            return
        }
        let draft = fixHeadDraft(clip, at: t)
        let rig: (RacketRig2D, PictureFit?)? = {
            if case let .rig(r, f)? = draft { return (r, f) }
            return fixInBetweenAt(clip, t).map { ($0, nil) }
        }()
        let marks = clip.bodyDrafts.first { abs($0.key - t) < half }?.value ?? fixBodyBetween.first { abs($0.key - t) < half }?.value ?? [:]
        let key = "\(t)|\(String(describing: draft).hashValue)|\(rig.map { "\($0.0.hashValue)" } ?? "-")|\(marks.hashValue)|\(clip.layers.hashValue)|\(clip.showsFoundRacket)|\(clip.foundRacket.count)|\(clip.racketKeys.hashValue)|\(fixCameraCount)"
        if fixLive.key != key {
            var edits = clip.edits(at: t)
            if !marks.isEmpty, let solved = fixBodyFrame(clip, at: t, marks: marks, before: clip.userLayers.edits(at: t)) { edits = solved.edits }
            var placed: RacketPlacement?
            // The racket on the body as turned onto its marks (not as it was), pointing as drawn. The body
            // is never pulled to it: the racket's put in the hand (wherever the body has it), so a body set
            // by hand stays as set.
            if clip.showsFoundRacket, let rig, let fit = rig.1 ?? fixPictureFit(clip, at: t) {
                placed = fixRigPlacement(clip, rig.0, fit: fit, at: t, edits: edits)
            }
            if placed == nil, clip.showsFoundRacket, !clip.foundRacket.isEmpty { placed = RacketPlacement.at(t, keys: clip.foundRacket) }
            fixLive.key = key; fixLive.edits = edits; fixLive.placed = placed
        }
        figure.edits = fixLive.edits
        figure.placed = fixLive.placed
    }

    /// Over the stage while fixing: the racket's head a little either side of the moment shown (a line
    /// through each frame's head, the frame shown bigger, the frames marked by hand in the accent colour),
    /// the racket faint at every few frames of it, and at the frame shown its other choices as ghosts
    /// (numbered: click one to take it).
    private var fixTrailOverlay: ((StageProjection) -> AnyView)? {
        guard fixHandles, let index = fixing, comparison.clips.indices.contains(index), !fixTrail.isEmpty else { return nil }
        let clip = comparison.clips[index], t = now(clip), half = halfFrame(clip)
        let shows = fixShows
        let figure = index == 0 ? "A" : "B"
        // (Each frame where the stage shows it: moved as the body moves across the floor.)
        let range = fixRange(clip)
        let near = fixTrail.filter { range.contains($0.time) }.map { frame -> (time: Double, head: SIMD3<Float>, grip: SIMD3<Float>) in
            let by = fixOffset(clip, at: frame.time)
            return (frame.time, frame.head + by, frame.grip + by)
        }
        let marked = clip.racketMarks.filter { !$0.kind.isBeside }.map(\.time)
        let keyTimes = clip.racketKeys.map(\.time)
        // (What was detected, faint, where the keys bend it away.)
        // (Not in smooth stretches: what was detected there counts for nothing.)
        let faintTimed = fixDetectedTrail.filter { range.contains($0.time) && !fixInSmooth(clip, $0.time) }.map { ($0.time, $0.head + fixOffset(clip, at: $0.time)) }
        let faint = faintTimed.map(\.1)
        // (The detected points: as detected where keys bend the path; with no keys, the path is what was detected.)
        let keyless = clip.racketKeys.isEmpty
        let detectedTimed: [(Double, SIMD3<Float>)] = !shows.contains(.detected) ? []
            : keyless ? (shows.contains(.head) ? [] : near.map { ($0.time, $0.head) }) : faintTimed
        let leftOut = clip.racketMarks.filter { Self.isOut($0.kind) }.map(\.time)
        let detectedPath = keyless ? clip.foundRacket : clip.detectedRacket
        // The other choices at the frame shown: where each would put the hand and the head.
        var ghosts: [(number: Int, choice: RacketSolve.Choice, head: SIMD3<Float>, grip: SIMD3<Float>)] = []
        if !fixDrawing, shows.contains(.choices), let frame = fixFrame(clip), let character = BodyCharacter.mannequin, let side = grips[index] {
            // (Worked out once for each frame and solve: scrubbing doesn't work them out again.)
            let key = "\(frame.time)|\(fixSolveCount)|\(side)|\(fixYaw(clip))"
            if let kept = fixCache.ghosts[key] {
                ghosts = kept
            } else if let pose = pose(clip, at: frame.time) {
                let around = fixAround(clip, at: frame.time)
                for (k, choice) in frame.choices.enumerated() where k != frame.picked {
                    guard let at = character.racketHead(pose, side: side, hold: clip.hold, placed: RacketPlacement.at(frame.time, keys: [choice.key]),
                                                        edits: clip.edits(at: frame.time), clear: true, around: around) else { continue }
                    ghosts.append((k + 1, choice, at.head, at.grip))
                }
                if fixCache.ghosts.count > 400 { fixCache.ghosts.removeAll() }
                fixCache.ghosts[key] = ghosts
            }
            let by = fixOffset(clip, at: frame.time)
            ghosts = ghosts.map { ($0.number, $0.choice, $0.head + by, $0.grip + by) }
        }
        return { projection in
            let screen = { (own: SIMD3<Float>) -> CGPoint? in projection.world(own: own, of: figure).flatMap { projection.screen($0) } }
            let points: [(time: Double, at: CGPoint)] = near.compactMap { frame in screen(frame.head).map { (frame.time, $0) } }
            let detectedLine = faint.compactMap(screen)
            let detectedDots: [(time: Double, at: CGPoint)] = detectedTimed.compactMap { f in screen(f.1).map { (f.0, $0) } }
            // The racket every few frames: from the hand past the head's middle (its whole length), the head round.
            let every = max(3, near.count / 24)
            let swing: [(grip: CGPoint, head: CGPoint)] = !shows.contains(.rackets) ? [] : near.enumerated().filter { $0.offset % every == 0 }.compactMap { _, frame in
                guard let g = screen(frame.grip), let h = screen(frame.head) else { return nil }
                return (g, h)
            }
            let others: [(number: Int, choice: RacketSolve.Choice, grip: CGPoint, head: CGPoint)] = ghosts.compactMap { ghost in
                guard let g = screen(ghost.grip), let h = screen(ghost.head) else { return nil }
                return (ghost.number, ghost.choice, g, h)
            }
            return AnyView(ZStack {
                ForEach(swing.indices, id: \.self) { k in
                    Self.racketShape(grip: swing[k].grip, head: swing[k].head)
                        .stroke(Color.white.opacity(0.22), lineWidth: 1)
                        .allowsHitTesting(false)
                    Self.racketStrings(grip: swing[k].grip, head: swing[k].head)
                        .stroke(Color.white.opacity(0.18), lineWidth: 0.4)
                        .allowsHitTesting(false)
                }
                if shows.contains(.path), detectedLine.count > 1 {
                    Path { p in p.addLines(detectedLine) }
                        .stroke(Color.gray.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                        .allowsHitTesting(false)
                }
                if shows.contains(.path) {
                    Path { p in p.addLines(points.map(\.at)) }
                        .stroke(Color.white.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                        .allowsHitTesting(false)
                }
                ForEach(detectedDots.indices, id: \.self) { k in
                    let dot = detectedDots[k]
                    let here = abs(dot.time - t) < half
                    let out = leftOut.contains { abs($0 - dot.time) < half }
                    Circle()
                        .fill(out ? Color.red.opacity(0.8) : here ? Color.white : Color.gray.opacity(0.9))
                        .overlay(Circle().stroke(here ? Theme.accent : Color.black.opacity(0.5), lineWidth: here ? 1.5 : 0.5))
                        .frame(width: here ? 9 : 5, height: here ? 9 : 5)
                        .frame(width: 12, height: 12)
                        .contentShape(Circle())
                        .onTapGesture { fixPickDetected(clip, at: dot.time) }
                        .gesture(DragGesture(minimumDistance: 3).onChanged { drag in
                            fixDragKey(clip, at: dot.time, to: projection.ray(at: drag.location, of: figure), ended: false, from: detectedPath)
                        }.onEnded { drag in
                            fixDragKey(clip, at: dot.time, to: projection.ray(at: drag.location, of: figure), ended: true, from: detectedPath)
                        })
                        .contextMenu {
                            Button("Edit this point") { fixPickDetected(clip, at: dot.time) }
                            Button(out ? "Put this point back" : "Leave this point out") { fixLeaveOut(clip, at: dot.time) }
                        }
                        .allowsHitTesting(!fixDrawing)
                        .position(dot.at)
                        .help(String(format: "Detected at %.3f s%@: click to edit it with the gizmo, drag to move the head there (that makes a key), right-click to leave it out", dot.time, out ? " (left out)" : ""))
                }
                ForEach(shows.contains(.head) ? Array(points.indices) : [], id: \.self) { k in
                    let here = abs(points[k].time - t) < half
                    let byHand = marked.contains { abs($0 - points[k].time) < half }
                    let unsure = clip.fixUnsure.contains { abs($0 - points[k].time) < half }
                    let isKey = keyTimes.contains { abs($0 - points[k].time) < half }
                    if isKey {
                        // A key: a diamond, to drag where the head should be (the racket aimed there).
                        Rectangle()
                            .fill(Theme.accent)
                            .overlay(Rectangle().stroke(here ? Color.white : Color.black.opacity(0.5), lineWidth: here ? 2 : 0.5))
                            .frame(width: 9, height: 9)
                            .rotationEffect(.degrees(45))
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                            .onTapGesture { fixSeek(clip, to: points[k].time) }
                            .gesture(DragGesture(minimumDistance: 3).onChanged { drag in
                                fixDragKey(clip, at: points[k].time, to: projection.ray(at: drag.location, of: figure), ended: false)
                            }.onEnded { drag in
                                fixDragKey(clip, at: points[k].time, to: projection.ray(at: drag.location, of: figure), ended: true)
                            })
                            .contextMenu {
                                Button("Go to this key") { fixSeek(clip, to: points[k].time) }
                                Button("Delete this key") { fixDeletePoint(clip, at: points[k].time) }
                            }
                            .allowsHitTesting(!fixDrawing)
                            .position(points[k].at)
                            .help(String(format: "Key at %.3f s: click to go to it, drag to move the racket's head (right-click to delete it)", points[k].time))
                    } else {
                    Circle()
                        .fill(here ? Color.white : byHand ? Theme.accent : unsure ? Color.orange : Color.yellow.opacity(0.85))
                        .overlay(Circle().stroke(Color.black.opacity(0.5), lineWidth: 0.5))
                        .frame(width: here ? 10 : 6, height: here ? 10 : 6)
                        // (A bigger spot to click than to see.)
                        .frame(width: 14, height: 14)
                        .contentShape(Circle())
                        .onTapGesture { fixSeek(clip, to: points[k].time) }
                        .contextMenu {
                        Button("Go to this frame") { fixSeek(clip, to: points[k].time) }
                        Button("Add to keys") { fixSeek(clip, to: points[k].time); fixAddKey(clip, at: points[k].time) }
                        Button(byHand ? "Delete what's set here" : "Leave this point out") { fixDeletePoint(clip, at: points[k].time) }
                    }
                    .allowsHitTesting(!fixDrawing)
                    .position(points[k].at)
                    .help(String(format: "%.3f s: click to go to this frame (right-click to add it to the keys, or delete it)", points[k].time))
                    }
                }
                // At the frame shown: add a point here (the racket as it is, kept), or delete it.
                if !fixDrawing, shows.contains(.head), let here = points.first(where: { abs($0.time - t) < half }) {
                    let byHand = marked.contains { abs($0 - t) < half }
                    let isKey = keyTimes.contains { abs($0 - t) < half }
                    HStack(spacing: 3) {
                        if !isKey {
                            Button { fixKeyHere(clip) } label: {
                                Image(systemName: "diamond.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(.black)
                                    .frame(width: 16, height: 16).background(Color.white, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .help("Add this frame to the keys: the racket as the path has it here (K).")
                        }
                        Button { fixDeletePoint(clip, at: t) } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 16, height: 16).background(Theme.accent, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help(isKey ? "Delete this key: the racket here goes back to the path between the other keys (⌫)."
                              : byHand ? "Delete what's set here: what was detected comes back (⌫)."
                              : "Leave this point out: what was found here isn't the racket; the path goes by it (⌫).")
                    }
                    .fixedSize()
                    .position(x: here.at.x + (isKey ? 16 : 26), y: here.at.y - 16)
                }
                ForEach(others.indices, id: \.self) { k in
                    let ghost = others[k]
                    Self.racketShape(grip: ghost.grip, head: ghost.head)
                        .stroke(Color.cyan.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .allowsHitTesting(false)
                    Self.racketStrings(grip: ghost.grip, head: ghost.head)
                        .stroke(Color.cyan.opacity(0.5), lineWidth: 0.4)
                        .allowsHitTesting(false)
                    Button {
                        fixMark(.choice(towards: ghost.choice.towards, flipped: ghost.choice.flipped ?? false), clip: clip)
                    } label: {
                        Text("\(ghost.number)").font(.system(size: 11, weight: .bold)).foregroundStyle(.black)
                            .frame(width: 18, height: 18).background(Color.cyan, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .position(ghost.head)
                    .help("Choice \(ghost.number): the racket leaning \(ghost.choice.towards ? "towards" : "away from") the camera\(ghost.choice.flipped == true ? ", its strings turned the other way" : ""). Click to take it here (or press \(ghost.number)).")
                }
            })
        }
    }

    /// The strings of a racket drawn flat (`racketShape`): thin lines along and across its head, so a
    /// faint racket reads as one.
    private static func racketStrings(grip: CGPoint, head: CGPoint) -> Path {
        let dx = head.x - grip.x, dy = head.y - grip.y, length = max(1, hypot(dx, dy))
        let r = length * 0.3, w = r * 0.75
        var p = Path()
        // (In the head's own frame: x along the racket, y across; then turned and moved onto it.)
        let mains = 6, crosses = 8
        for k in 1...mains {
            let y = -w + 2 * w * CGFloat(k) / CGFloat(mains + 1)
            let x = r * sqrt(max(0, 1 - (y / w) * (y / w)))
            p.move(to: CGPoint(x: -x, y: y)); p.addLine(to: CGPoint(x: x, y: y))
        }
        for k in 1...crosses {
            let x = -r + 2 * r * CGFloat(k) / CGFloat(crosses + 1)
            let y = w * sqrt(max(0, 1 - (x / r) * (x / r)))
            p.move(to: CGPoint(x: x, y: -y)); p.addLine(to: CGPoint(x: x, y: y))
        }
        return p.applying(CGAffineTransform(rotationAngle: atan2(dy, dx)).concatenating(CGAffineTransform(translationX: head.x, y: head.y)))
    }

    /// A racket drawn flat: its handle and throat from the hand to its head, and the head round its middle.
    private static func racketShape(grip: CGPoint, head: CGPoint) -> Path {
        let dx = head.x - grip.x, dy = head.y - grip.y, length = max(1, hypot(dx, dy))
        let ux = dx / length, uy = dy / length
        // (The head a little over half as long as from the hand to its middle, two thirds as wide.)
        let r = length * 0.3
        let neck = CGPoint(x: head.x - ux * r, y: head.y - uy * r)
        var p = Path()
        p.move(to: grip); p.addLine(to: neck)
        let angle = Angle(radians: Double(atan2(uy, ux)))
        p.addPath(Path(ellipseIn: CGRect(x: -r, y: -r * 0.75, width: 2 * r, height: 1.5 * r))
            .applying(CGAffineTransform(rotationAngle: CGFloat(angle.radians)).concatenating(CGAffineTransform(translationX: head.x, y: head.y))))
        return p
    }

    /// A stroke drawn on the stage along the racket's head: it starts at the frame whose head is nearest
    /// its start and ends at the one nearest its end; each frame between takes the point as far along the
    /// stroke as it is between them, and the racket's head there is put where that point meets the ball it
    /// can reach (the side facing the view). Each becomes a way drawn (`RacketMark.Kind.aim`).
    private func fixStroke(_ clip: Clip, points: [CGPoint], ray: (CGPoint) -> StageRay?) {
        guard let character = BodyCharacter.mannequin, let first = points.first, let last = points.last,
              let side = grips[fixing ?? 0] ?? clip.racketHand ?? seenHand(clip.racketSeen) else { return }
        let half = halfFrame(clip), range = fixRange(clip), yaw = fixYaw(clip)
        // (Each frame's head where the stage shows the trail: moved as the body moves across the floor.)
        let near = fixTrail.filter { range.contains($0.time) }.map { (time: $0.time, head: $0.head + fixOffset(clip, at: $0.time)) }
        func nearest(_ point: CGPoint) -> Double? {
            guard let r = ray(point) else { return nil }
            return near.min { simd_distance(r.nearest(to: $0.head), $0.head) < simd_distance(r.nearest(to: $1.head), $1.head) }?.time
        }
        guard var from = nearest(first), var to = nearest(last) else { return }
        var stroke = points
        if to < from { swap(&from, &to); stroke.reverse() }
        // Along the stroke: how far each point is from its start.
        var lengths: [CGFloat] = [0]
        for k in stroke.indices.dropFirst() { lengths.append(lengths[k - 1] + hypot(stroke[k].x - stroke[k - 1].x, stroke[k].y - stroke[k - 1].y)) }
        let total = max(1e-6, lengths.last ?? 0)
        func point(at share: Double) -> CGPoint {
            let want = CGFloat(share) * total
            guard let k = lengths.firstIndex(where: { $0 >= want }), k > 0 else { return stroke[0] }
            let s = (want - lengths[k - 1]) / max(1e-6, lengths[k] - lengths[k - 1])
            return CGPoint(x: stroke[k - 1].x + (stroke[k].x - stroke[k - 1].x) * s, y: stroke[k - 1].y + (stroke[k].y - stroke[k - 1].y) * s)
        }
        let frames = near.map(\.time).filter { $0 >= from - half && $0 <= to + half }
        var marks: [RacketMark] = []
        for time in frames {
            let share = to - from < half ? 1 : (time - from) / (to - from)
            // (The line moved back with the body to where its frame had it, the way found turned back.)
            guard let seen = ray(point(at: share)), let pose = pose(clip, at: time) else { continue }
            let r = StageRay(origin: seen.origin - fixOffset(clip, at: time), direction: seen.direction)
            guard let onStage = character.racketAim(pose, side: side, hold: clip.hold, at: r, edits: clip.edits(at: time)) else { continue }
            let way = Self.unturned(onStage, by: yaw)
            marks.append(RacketMark(time: time, kind: .aim(x: way.x, y: way.y, z: way.z)))
        }
        guard !marks.isEmpty else { return }
        clip.racketMarks.removeAll { mark in !mark.kind.isBeside && marks.contains { abs($0.time - mark.time) < half } }
        clip.racketMarks.append(contentsOf: marks)
        clip.racketMarks.sort { $0.time < $1.time }
        // (Worked out again as the marks change: `fixState`, undo and redo too.)
    }

    /// The hand the racket was seen in: the wrist its head stays nearer, frame by frame.
    private func seenHand(_ seen: [RacketFinder.Seen]) -> BodySide? {
        var left = 0, right = 0
        for moment in seen where !moment.filled {
            guard let head = moment.head, let l = moment.body?[BodyJoint.leftWrist.rawValue],
                  let r = moment.body?[BodyJoint.rightWrist.rawValue] else { continue }
            if simd_distance(head, l) < simd_distance(head, r) { left += 1 } else { right += 1 }
        }
        return left + right == 0 ? nil : left > right ? .left : .right
    }

    /// Half a frame of what was seen: a mark is on the frame nearest it, within that.
    private func halfFrame(_ clip: Clip) -> Double {
        let times = clip.racketSeen.map(\.time).sorted()
        let gaps = zip(times.dropFirst(), times).map { $0 - $1 }.filter { $0 > 0 }.sorted()
        return (gaps.isEmpty ? 1.0 / 30 : gaps[gaps.count / 2]) / 2
    }

    /// The solver's frame at the moment shown, if one's there.
    private func fixFrame(_ clip: Clip) -> RacketSolve.Frame? {
        let t = now(clip), half = halfFrame(clip)
        return fixSolve?.frames.filter { abs($0.time - t) < half }.min { abs($0.time - t) < abs($1.time - t) }
    }

    /// The frame a mark goes on: the one seen nearest the moment shown, else the moment itself.
    private func fixTime(_ clip: Clip) -> Double {
        let t = now(clip), half = halfFrame(clip)
        if let frame = fixFrame(clip) { return frame.time }
        return clip.racketSeen.map(\.time).filter { abs($0 - t) < half }.min { abs($0 - t) < abs($1 - t) } ?? t
    }

    /// The frame shown marked (nil: its mark cleared), and the racket worked out again.
    private func fixMark(_ kind: RacketMark.Kind?, clip: Clip) {
        let t = fixTime(clip), half = halfFrame(clip)
        // (Cleared: every mark there, the twist too; marked: what was marked there before, the twist kept.)
        clip.racketMarks.removeAll { abs($0.time - t) < half && (kind == nil || !$0.kind.isBeside) }
        if let kind { clip.racketMarks.append(RacketMark(time: t, kind: kind)) }
        clip.racketMarks.sort { $0.time < $1.time }
        // (Worked out again as the marks change: `fixState`, undo and redo too.)
    }

    /// The strings at the frame shown turned about the racket's length by this much (nil: not turned).
    private func fixTwist(_ by: Float?, clip: Clip) {
        let t = fixTime(clip), half = halfFrame(clip)
        clip.racketMarks.removeAll { abs($0.time - t) < half && $0.kind.isTwist }
        if let by, abs(by) > 0.001 { clip.racketMarks.append(RacketMark(time: t, kind: .twist(by: by))) }
        clip.racketMarks.sort { $0.time < $1.time }
        // (Worked out again as the marks change: `fixState`, undo and redo too.)
    }

    /// The player's racket hand, chosen: the racket worked out again in it.
    private func fixHand(_ side: BodySide, clip: Clip, index: Int) {
        grips[index] = side
        clip.racketHand = side
    }

    /// Out of Fix mode: the marks stay with the clip.
    private func endFix() {
        for clip in comparison.clips { clip.fixShown = false; clip.fixUnsure = [] }
        fixing = nil
        fixSolve = nil
        fixDrawing = false
        fixTrail = []
        fixHeadEditing = false
        fixInBetween = [:]
        fixBodyBetween = [:]
        // (What's put right on the video and not finished stays with the clip, saved, for next time.)
        fixHeadApplied = false
        fixRigApplied = [:]
        fixDraftPast = []
        fixDraftFuture = []
    }

    /// To the next frame (or the last) the solver's unsure of.
    private func fixJump(_ clip: Clip, forward: Bool) {
        let t = now(clip), half = halfFrame(clip)
        let unsure = (fixSolve?.frames ?? []).filter(\.unsure).map(\.time)
        guard let to = forward ? unsure.first(where: { $0 > t + half }) : unsure.last(where: { $0 < t - half }) else { return }
        fixSeek(clip, to: to)
    }

    /// To a frame of the clip being fixed: the timeline goes there, the other clip with it when they're linked.
    private func fixSeek(_ clip: Clip, to t: Double) {
        guard comparison.linked else { seek(clip, to: t); return }
        for each in comparison.clips { each.engine.pause() }
        let u = comparison.linkedTime(of: clip, at: min(max(clip.trimStart, t), max(clip.trimStart, clip.end)))
        // (Before or after the stretch both clips share: that clip alone goes there.)
        guard comparison.range.contains(u) else { seek(clip, to: t); return }
        Task { await comparison.seek(to: u) }
    }

    /// The frame shown, from the video itself as the finder looked at it.
    /// How the hand holds the racket: the grip (Continental to Western), the first finger up the handle,
    /// the thumb along it, holding tight, and how far up the handle; and the body, fingers and look set by
    /// hand (what Adjust did), opened from here.
    @ViewBuilder private func fixGrip(_ clip: Clip, index: Int) -> some View {
        HStack(spacing: 4) {
            Text("Grip").font(.caption).foregroundStyle(Theme.secondary)
            ForEach(GripStyle.allCases, id: \.self) { style in
                Button { clip.hold.style = style } label: {
                    Text(style == .semiWestern ? "Semi-W" : style.name).font(.caption.weight(.semibold))
                }
                .buttonStyle(ChipStyle(active: clip.hold.style == style))
                .fixedSize()
                .help({
                    switch style {
                    case .continental: return "Continental: the hammer grip (serve, volley, slice)."
                    case .eastern: return "Eastern: the shake-hands grip, the face square to the palm."
                    case .semiWestern: return "Semi-Western: the hand a bevel further under, for topspin forehands."
                    case .western: return "Western: the hand right under the handle, for heavy topspin."
                    }
                }())
            }
        }
        HStack(spacing: 4) {
            Text("Hand").font(.caption).foregroundStyle(Theme.secondary)
            Button { clip.hold.triggerFinger.toggle() } label: { Text("Trigger").font(.caption2.weight(.semibold)) }
                .buttonStyle(ChipStyle(active: clip.hold.triggerFinger))
                .fixedSize()
                .help("The first finger spread up the handle like a trigger, a little apart from the others.")
            Button { clip.hold.thumbAlong.toggle() } label: { Text("Thumb along").font(.caption2.weight(.semibold)) }
                .buttonStyle(ChipStyle(active: clip.hold.thumbAlong))
                .fixedSize()
                .help("The thumb along the handle, not wrapped round it.")
            Button { clip.hold.firm.toggle() } label: { Text(clip.hold.firm ? "Tight" : "Loose").font(.caption2.weight(.semibold)) }
                .buttonStyle(ChipStyle(active: clip.hold.firm))
                .fixedSize()
                .help(clip.hold.firm ? "Holding tight (at contact): the fingers closed right onto the handle. Click for loose." : "Holding loose (between strokes). Click for tight.")
            Spacer(minLength: 2)
            Button { clip.hold.chokedUp = max(-0.03, clip.hold.chokedUp - 0.005) } label: { Image(systemName: "arrow.down") }
                .buttonStyle(.plain)
                .disabled(clip.hold.chokedUp <= -0.03 + 1e-4)
                .help("The hand further down the handle (the butt into the heel of the hand).")
            Text(String(format: "%+.1f cm", clip.hold.chokedUp * 100)).font(.caption2.monospacedDigit()).fixedSize()
            Button { clip.hold.chokedUp = min(0.06, clip.hold.chokedUp + 0.005) } label: { Image(systemName: "arrow.up") }
                .buttonStyle(.plain)
                .disabled(clip.hold.chokedUp >= 0.06 - 1e-4)
                .help("The hand further up the handle (choked up).")
        }
    }

    /// Where the swing being put right starts and ends, set at the frame shown (the video isn't cut).
    private func fixSpanRow(_ clip: Clip) -> some View {
        let span = fixSpan(clip), t = now(clip)
        return HStack(spacing: 4) {
            Text(String(format: "%.2f–%.2f s", span.lowerBound, span.upperBound)).font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
            Spacer(minLength: 4)
            Button { clip.fixSpan = t...max(t + 0.05, span.upperBound) } label: { Label("Start", systemImage: "arrow.right.to.line") }
                .buttonStyle(ChipStyle(active: false))
                .fixedSize()
                .help("The swing starts at the frame shown (the video isn't cut: this only says which stretch to show and put right).")
            Button { clip.fixSpan = min(t - 0.05, span.lowerBound)...t } label: { Label("End", systemImage: "arrow.left.to.line") }
                .buttonStyle(ChipStyle(active: false))
                .fixedSize()
                .help("The swing ends at the frame shown (the video isn't cut).")
            Button { clip.fixSpan = nil } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(ChipStyle(active: false))
                .disabled(clip.fixSpan == nil)
                .help("Back to the segment's start and end.")
        }
    }

    /// The corrections to what was detected (choices taken, frames left out, and those set before there
    /// were keys), in order, each to go to or take away.
    private func fixCorrections(_ clip: Clip) -> some View {
        let half = halfFrame(clip), t = now(clip)
        var rows: [(time: Double, kinds: [RacketMark.Kind])] = []
        for mark in clip.racketMarks {
            if let k = rows.firstIndex(where: { abs($0.time - mark.time) < half }) { rows[k].kinds.append(mark.kind) } else { rows.append((mark.time, [mark.kind])) }
        }
        rows.sort { $0.time < $1.time }
        func words(_ kind: RacketMark.Kind) -> String {
            switch kind {
            case .choice(let towards, let flipped): return "\(towards ? "towards" : "away")\(flipped ? " ⟲" : "")"
            case .wrong: return "left out"
            case .head: return "head shown"
            case .aim: return "aimed (before keys)"
            case .twist(let by): return "strings \(Int((by * 180 / .pi).rounded()))° (before keys)"
            case .smooth(let to): return String(format: "smoothed to %.2f s", to)
            }
        }
        return VStack(alignment: .leading, spacing: 3) {
            if !rows.isEmpty {
                Text("Corrected \(rows.count)").font(.caption2.weight(.semibold)).foregroundStyle(Theme.secondary)
            }
            ForEach(rows.indices, id: \.self) { k in
                let row = rows[k], here = abs(row.time - t) < half
                Button { fixSeek(clip, to: row.time) } label: {
                    HStack(spacing: 6) {
                        Text(String(format: "%.3f s", row.time)).font(.caption2.monospacedDigit().weight(here ? .bold : .regular))
                        Text(row.kinds.map(words).joined(separator: " · ")).font(.caption2).foregroundStyle(here ? .white : Theme.secondary)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .trailing) {
                    Button {
                        clip.racketMarks.removeAll { abs($0.time - row.time) < half }
                    } label: { Image(systemName: "xmark.circle") }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.secondary)
                        .help("Take this correction away: the racket's detected here again as the finder saw it.")
                }
                .padding(.vertical, 1)
                .padding(.horizontal, 6)
                .background(here ? Color.white.opacity(0.14) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 5))
                .help("Go to this frame: the timeline moves there.")
            }
        }
    }

    /// The keys, in order: each to go to or take away, and between each and the next how the racket goes
    /// (following what was detected, or smooth through the keys alone).
    private func fixKeys(_ clip: Clip) -> some View {
        let half = halfFrame(clip), t = now(clip), keys = clip.racketKeys
        let keyed = fixKeyAt(clip, fixTime(clip)) != nil
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text("Keys").font(.caption.weight(.bold))
                Text("\(fixKeyRows(clip).count)").font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                Spacer()
                Button { fixKeyHere(clip) } label: { Label(keyed ? "Keyed" : "Add key", systemImage: keyed ? "diamond.fill" : "plus") }
                    .buttonStyle(ChipStyle(active: keyed))
                    .fixedSize()
                    .keyboardShortcut("k", modifiers: [])
                    .disabled(clip.foundRacket.isEmpty || keyed)
                    .help("Add the frame shown to the keys, the racket as the path has it now (K). Then turn it with the rings, the angles or the spot, or drag its dot on the stage: the frames between keys follow.")
                if !fixKeysChosen.isEmpty {
                    Button { fixAsk = .delete(fixKeysChosen) } label: { Label("Delete \(fixKeysChosen.count)", systemImage: "trash").font(.caption2.weight(.semibold)) }
                        .buttonStyle(ChipStyle(active: true))
                        .fixedSize()
                        .help("Delete the chosen key frames (⌫, asked first): everything set at them. ⌘Z brings them back.")
                    Button { fixKeysChosen = [] } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain)
                        .help("Choose none.")
                } else {
                    Button { fixKeysChosen = Set(fixKeyRows(clip).map(\.time)) } label: { Image(systemName: "checklist") }
                        .buttonStyle(.plain)
                        .disabled(fixKeyRows(clip).isEmpty)
                        .help("Choose every row, to delete them together (or ⌘-click rows, Shift-click for a run of them).")
                }
                Button { if fixKeysChosen.isEmpty { fixDeletePoint(clip, at: fixTime(clip)) } else { fixAsk = .delete(fixKeysChosen) } } label: { Image(systemName: "minus") }
                    .buttonStyle(ChipStyle(active: false))
                    .fixedSize()
                    .keyboardShortcut(.delete, modifiers: [])
                    .disabled(clip.foundRacket.isEmpty)
                    .help(keyed ? "Delete the key at the frame shown (⌫): the racket there follows the path between the other keys." : "Delete the point at the frame shown (⌫): what you set here, else what was detected here left out.")
            }
            if fixKeyRows(clip).isEmpty {
                Text("No keys yet: the racket is as detected. Pick a frame of the path and Add key, then adjust it.")
                    .font(.caption2).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // (A fixed height, scrolled: the panel stays the same size however many keys.)
            do {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(fixKeyRows(clip), id: \.time) { row in
                      VStack(alignment: .leading, spacing: 4) {
                        fixKeyRow(clip, row, rows: fixKeyRows(clip))
                        // How the racket goes on the video from this 2D key to the next.
                        let keys2D = fix2DKeys(clip)
                        if let i = keys2D.firstIndex(where: { abs($0.time - row.time) < half }), i + 1 < keys2D.count {
                            let from = keys2D[i].time, follows = clip.racket2DFollow.contains { abs($0 - from) < half }
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.down").font(.system(size: 8)).foregroundStyle(.orange)
                                Text(String(format: "%.2f s on video", keys2D[i + 1].time - from)).font(.caption2.monospacedDigit()).foregroundStyle(Theme.secondary)
                                Spacer()
                                ForEach([false, true], id: \.self) { follow in
                                    Button {
                                        clip.racket2DFollow.removeAll { abs($0 - from) < half }
                                        if follow { clip.racket2DFollow.append(from); clip.racket2DFollow.sort() }
                                    } label: { Text(follow ? "Follow detected" : "Smooth").font(.caption2.weight(.semibold)) }
                                        .buttonStyle(ChipStyle(active: follows == follow))
                                        .fixedSize()
                                        .help(follow ? "On the video between these two 2D keys: the racket as the AI found it, bent to pass through both keys (its speed and detail kept). Finish to see it."
                                                     : "On the video between these two 2D keys: a smooth curve through your keys alone. Finish to see it.")
                                }
                            }
                            .padding(.leading, 14)
                            .padding(.trailing, 6)
                        }
                        // How the racket goes in 3D from this key to the next (keys set in 3D).
                        if let k = row.racket, k + 1 < keys.count, !row.video {
                            let key = keys[k]
                            let smooth = clip.racketSmoothFrom.contains { abs($0 - key.time) < half }
                            let inside = t > key.time + half && t < keys[k + 1].time - half
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.down").font(.system(size: 8)).foregroundStyle(Theme.secondary)
                                Text(String(format: "%.2f s", keys[k + 1].time - key.time)).font(.caption2.monospacedDigit())
                                    .foregroundStyle(inside ? .white : Theme.secondary)
                                Spacer()
                                ForEach([false, true], id: \.self) { evened in
                                    Button {
                                        clip.racketSmoothFrom.removeAll { abs($0 - key.time) < half }
                                        if evened { clip.racketSmoothFrom.append(key.time); clip.racketSmoothFrom.sort() }
                                    } label: { Text(evened ? "Smooth" : "Follow detected").font(.caption2.weight(.semibold)) }
                                        .buttonStyle(ChipStyle(active: smooth == evened))
                                        .fixedSize()
                                        .help(evened ? "Between these two keys, a smooth curve through the keys alone: what was detected here is let go (where it's wrong or lost)."
                                                     : "Between these two keys, the racket follows what was detected, bent to pass through both keys: the swing's speed and detail kept.")
                                }
                            }
                            .padding(.leading, 14)
                            .padding(.trailing, 6)
                        }
                      }
                      .id(row.time)
                    }
                    }
                    .scrollTargetLayout()
                }
                .scrollPosition(id: $fixKeysScrolled, anchor: .center)
                .frame(height: fixKeyRows(clip).isEmpty ? 0 : 260)
                .onChange(of: fixKeyRows(clip).first { abs($0.time - fixTime(clip)) < half }?.time) { _, at in
                    if let at { withAnimation(.easeOut(duration: 0.15)) { fixKeysScrolled = at } }
                }
            }
        }
    }

    /// One row of the Keys list: its time, a shape for each kind of edit there (the racket on the video,
    /// orange diamond; in 3D, yellow triangle; joints, blue dot; grey while hidden), the eye, and Edit
    /// (what's set there below, each to delete). Click: go there; ⌘-click: choose it too; Shift-click:
    /// choose from the last one chosen to it.
    @ViewBuilder private func fixKeyRow(_ clip: Clip, _ row: (time: Double, racket: Int?, hidden: Int?, joints: [String], shut: [String], video: Bool, body2D: [String]),
                                        rows: [(time: Double, racket: Int?, hidden: Int?, joints: [String], shut: [String], video: Bool, body2D: [String])]) -> some View {
        let half = halfFrame(clip), t = now(clip)
        let here = abs(row.time - t) < half
        let chosen = fixKeysChosen.contains(row.time)
        let open = fixKeyOpen.map { abs($0 - row.time) < half } ?? false
        let videoKey = row.racket != nil && clip.racketVideoKeys.contains { abs($0 - row.time) < half }
        let twoD = row.video || videoKey, threeD = row.racket != nil && !videoKey
        let draftKey = clip.racketDrafts.keys.first { abs($0 - row.time) < half }
        let changed2D = draftKey.map { clip.racketDrafts[$0] != clip.fix2DDone[$0] } ?? false
        let hiddenOnly = row.racket == nil && row.joints.isEmpty && !row.video && row.body2D.isEmpty
        VStack(alignment: .leading, spacing: 3) {
            Button { fixKeyClick(clip, row.time, rows: rows) } label: {
                HStack(spacing: 6) {
                    Text(String(format: "%.3f s", row.time)).font(.caption.monospacedDigit().weight(here ? .bold : .regular))
                        .foregroundStyle(hiddenOnly ? Theme.secondary : .white)
                    HStack(spacing: 3) {
                        if twoD { Image(systemName: changed2D ? "diamond" : "diamond.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(.orange) }
                        if threeD { Image(systemName: "triangle.fill").font(.system(size: 7)).foregroundStyle(.yellow) }
                        if !row.body2D.isEmpty {
                            let changed = clip.bodyDrafts.first { abs($0.key - row.time) < half }.map { clip.fix2DBodyDone[$0.key] != $0.value } ?? false
                            Image(systemName: changed ? "diamond" : "diamond.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(Self.bodyMark)
                        }
                        if !row.joints.isEmpty { Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(Self.bodyMark) }
                        if row.hidden != nil || !row.shut.isEmpty { Image(systemName: "eye.slash").font(.system(size: 7)).foregroundStyle(Theme.secondary) }
                    }
                    // How far Make 3D's racket lands from this 2D key (red: off by more than 8 px, or the hand
                    // more than 2 cm from the handle).
                    if let error = clip.fix3DError.first(where: { abs($0.key - row.time) < half })?.value {
                        let bad = error.pixels > 8 || error.gap > 0.02
                        Text(String(format: "3D %.0f px", error.pixels) + (error.gap > 0.005 ? String(format: " · hand %.0f cm off", error.gap * 100) : ""))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(bad ? Color.red : Theme.secondary)
                            .help("How far the 3D made from this 2D key lands from what you drew (the most its handle, top or bottom is off, in the video's pixels)" + (error.gap > 0.005 ? ", and how far the hand is from the handle (the arm couldn't reach, or you set the arm here)." : ".") + " Red: worth a look: the drawing or the body may be off here.")
                    }
                    if let error = clip.fix3DBodyError.first(where: { abs($0.key - row.time) < half })?.value {
                        Text(String(format: "body %.0f px", error)).font(.caption2.monospacedDigit())
                            .foregroundStyle(error > 10 ? Color.red : Theme.secondary)
                            .help("How far the 3D body made from your marks lands from them here (the most any marked joint is off, in the video's pixels). Red past 10 px: a mark the body can't reach (a bone's length, or a bend the other way).")
                    }
                    Spacer(minLength: 40)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .overlay(alignment: .trailing) {
                HStack(spacing: 6) {
                    if row.racket != nil || !row.joints.isEmpty || row.hidden != nil || !row.shut.isEmpty {
                        let shut = row.racket == nil && row.joints.isEmpty
                        Button { fixHideRow(clip, at: row.time) } label: { Image(systemName: shut ? "eye.slash" : "eye") }
                            .buttonStyle(.plain)
                            .foregroundStyle(shut ? Theme.accent : Theme.secondary)
                            .help(shut ? "Show this key again: the movement goes through it once more."
                                       : "Hide this key: the movement goes from the key before to the key after as if it weren't there. Click again to show it.")
                    }
                    Button { fixKeyOpen = open ? nil : row.time } label: { Image(systemName: open ? "pencil.circle.fill" : "pencil.circle") }
                        .buttonStyle(.plain)
                        .foregroundStyle(open ? Theme.accent : Theme.secondary)
                        .help(open ? "Close what's set here." : "Edit: what's set at this frame (the racket on the video, in 3D, the body), each to delete, or the whole key frame.")
                }
            }
            .padding(.vertical, 2)
            .padding(.horizontal, 6)
            .background(chosen ? Theme.accent.opacity(0.45) : here ? Theme.accent.opacity(0.2) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 5))
            .help("Click: go to this frame. ⌘-click: choose it too; Shift-click: choose the rows from the last chosen to it. Then ⌫ deletes them (asked first).")
            if open { fixKeyDetails(clip, row, twoD: twoD, videoKey: videoKey, threeD: threeD, changed2D: changed2D) }
        }
    }

    /// What's set at a row's frame, each to delete: the racket on the video, the racket in 3D, the body's
    /// joints, what's hidden; and the whole key frame.
    private func fixKeyDetails(_ clip: Clip, _ row: (time: Double, racket: Int?, hidden: Int?, joints: [String], shut: [String], video: Bool, body2D: [String]),
                                            twoD: Bool, videoKey: Bool, threeD: Bool, changed2D: Bool) -> some View {
        let half = halfFrame(clip), time = row.time
        let near = { (x: Double) in abs(x - time) < half }
        func line(_ shape: String, _ color: Color, _ words: String, help: String, delete: @escaping () -> Void) -> some View {
            HStack(spacing: 6) {
                Image(systemName: shape).font(.system(size: 8, weight: .bold)).foregroundStyle(color).frame(width: 10)
                Text(words).font(.caption2).foregroundStyle(.white).lineLimit(2)
                Spacer()
                Button(action: delete) { Image(systemName: "trash") }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.secondary)
                    .help(help)
            }
        }
        return VStack(alignment: .leading, spacing: 4) {
            if twoD {
                line(changed2D ? "diamond" : "diamond.fill", .orange,
                     "Racket on video (2D key)" + (changed2D ? " · changed since Finish" : ""),
                     help: "Delete this 2D key (and the 3D made from it): the racket there goes between the other keys.") {
                    if fixHeadDrafts.keys.contains(where: near) {
                        fixDraftStep()
                        for key in fixHeadDrafts.keys where near(key) { fixHeadDrafts[key] = nil }
                    }
                    if videoKey {
                        clip.racketKeys.removeAll { near($0.time) }
                        clip.racketSmoothFrom.removeAll(where: near)
                        clip.racketVideoKeys.removeAll(where: near)
                    }
                }
            }
            if threeD {
                line("triangle.fill", .yellow, "Racket in 3D (a key)",
                     help: "Delete this 3D racket edit: its key goes, the racket there follows the path between the other keys.") {
                    clip.racketKeys.removeAll { near($0.time) }
                    clip.racketSmoothFrom.removeAll(where: near)
                }
            }
            if !row.body2D.isEmpty {
                line("diamond.fill", Self.bodyMark, "Body on video: " + row.body2D.joined(separator: ", "),
                     help: "Delete the joints marked on the video here (the 3D body there goes back to as found, at the next Make 3D).") {
                    var all = clip.bodyDrafts
                    for key in all.keys where near(key) { all[key] = nil }
                    clip.bodyDrafts = all
                }
            }
            if !row.joints.isEmpty {
                line("circle.fill", Self.bodyMark, "Body: " + row.joints.joined(separator: ", "),
                     help: "Delete the body edit here: the joints set at this frame are as found again.") {
                    fixDeleteJoints(clip, at: time)
                }
            }
            if row.hidden != nil || !row.shut.isEmpty {
                line("eye.slash", Theme.secondary, "Hidden: " + fixKeyWords(row.shut, racket: row.hidden != nil),
                     help: "Delete what's hidden here for good.") {
                    clip.racketHiddenKeys.removeAll { near($0.time) }
                    clip.hiddenJoints.removeAll { near($0.time) }
                }
            }
            Button { fixDeleteRows(clip, [time]); fixKeyOpen = nil } label: { Label("Delete key frame", systemImage: "trash").font(.caption2.weight(.semibold)) }
                .buttonStyle(ChipStyle(active: false))
                .fixedSize()
                .help("Delete the whole key frame: everything set here (the racket on the video and in 3D, the body). ⌘Z brings it back.")
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 3)
    }

    /// A click on a row of the Keys list: go there (and choose it alone); ⌘: choose it too or leave it out;
    /// Shift: choose every row from the last chosen to it.
    private func fixKeyClick(_ clip: Clip, _ time: Double, rows: [(time: Double, racket: Int?, hidden: Int?, joints: [String], shut: [String], video: Bool, body2D: [String])]) {
        #if os(macOS)
        let flags = NSEvent.modifierFlags
        let command = flags.contains(.command), shift = flags.contains(.shift)
        #else
        let command = false, shift = false
        #endif
        if shift, let anchor = fixKeysAnchor {
            let (a, b) = (min(anchor, time), max(anchor, time))
            fixKeysChosen.formUnion(rows.map(\.time).filter { $0 >= a && $0 <= b })
        } else if command {
            if fixKeysChosen.contains(time) { fixKeysChosen.remove(time) } else { fixKeysChosen.insert(time) }
            fixKeysAnchor = time
        } else {
            fixKeysChosen = []
            fixKeysAnchor = time
            fixSeek(clip, to: time)
        }
    }

    /// The Keys list's rows: each frame with a racket key or joints set by hand (any layer that's on), in
    /// order: the racket key's index there, and the joints set there.
    private func fixKeyRows(_ clip: Clip) -> [(time: Double, racket: Int?, hidden: Int?, joints: [String], shut: [String], video: Bool, body2D: [String])] {
        let half = halfFrame(clip)
        var rows: [(time: Double, racket: Int?, hidden: Int?, joints: [String], shut: [String], video: Bool, body2D: [String])] = clip.racketKeys.enumerated().map { ($0.element.time, $0.offset, nil, [], [], false, []) }
        for (h, key) in clip.racketHiddenKeys.enumerated() {
            if let k = rows.firstIndex(where: { abs($0.time - key.time) < half }) { rows[k].hidden = h } else { rows.append((key.time, nil, h, [], [], false, [])) }
        }
        for hidden in clip.hiddenJoints {
            if let k = rows.firstIndex(where: { abs($0.time - hidden.time) < half }) {
                rows[k].shut += hidden.names.filter { !rows[k].shut.contains($0) }
            } else {
                rows.append((hidden.time, nil, nil, [], hidden.names, false, []))
            }
        }
        func add(_ time: Double, _ name: String) {
            if let k = rows.firstIndex(where: { abs($0.time - time) < half }) {
                if !rows[k].joints.contains(name) { rows[k].joints.append(name) }
            } else {
                rows.append((time, nil, nil, [name], [], false, []))
            }
        }
        for layer in clip.userLayers where layer.on {
            for span in layer.spans where !isHand(span, clip) {
                for (joint, moments) in span.joints { for m in moments { add(m.time, joint) } }
                for (finger, moments) in span.fingers { for m in moments { add(m.time, "Finger " + finger) } }
            }
        }
        // Put right on the video and not applied yet: a row of its own, or with the key there.
        for time in fixHeadDrafts.keys {
            if let k = rows.firstIndex(where: { abs($0.time - time) < half }) { rows[k].video = true } else { rows.append((time, nil, nil, [], [], true, [])) }
        }
        // Joints marked on the video: with the row there, or one of their own.
        for (time, marks) in clip.bodyDrafts {
            let names = Self.markable.map(\.joint).filter { marks[$0.rawValue] != nil }.map(Self.jointWords)
            if let k = rows.firstIndex(where: { abs($0.time - time) < half }) { rows[k].body2D = names } else { rows.append((time, nil, nil, [], [], false, names)) }
        }
        return rows.sorted { $0.time < $1.time }
    }

    /// The rows of the Keys list at `times` deleted, all at once: their racket keys, the joints set there,
    /// their hidden keys, and what's set on the video there and not applied.
    private func fixDeleteRows(_ clip: Clip, _ times: Set<Double>) {
        let half = halfFrame(clip)
        let near = { (t: Double) in times.contains { abs($0 - t) < half } }
        clip.racketKeys.removeAll { near($0.time) }
        clip.racketSmoothFrom.removeAll { near($0) }
        clip.racketHiddenKeys.removeAll { near($0.time) }
        clip.hiddenJoints.removeAll { near($0.time) }
        for t in times { fixDeleteJoints(clip, at: t) }
        if fixHeadDrafts.keys.contains(where: near) {
            fixDraftStep()
            for key in fixHeadDrafts.keys where near(key) { fixHeadDrafts[key] = nil }
        }
        if clip.bodyDrafts.keys.contains(where: near) { clip.bodyDrafts = clip.bodyDrafts.filter { !near($0.key) } }
        fixKeysChosen = []
    }

    /// What a key row says: the racket, and the joints set there by name.
    private func fixKeyWords(_ joints: [String], racket: Bool) -> String {
        let names = joints.map { $0.hasPrefix("Finger ") ? $0.lowercased() : Self.label($0).lowercased() }.sorted()
        return ((racket ? ["racket"] : []) + names).joined(separator: ", ")
    }

    /// The keys at a frame hidden (the racket's and the joints': kept, the movement left to go from the
    /// keys before to the keys after), or, all hidden, shown again.
    private func fixHideRow(_ clip: Clip, at t: Double) {
        let half = halfFrame(clip)
        var layers = clip.layers
        let racketHere = clip.racketKeys.contains { abs($0.time - t) < half }
        let jointsHere = layers.contains { layer in
            layer.spans.contains { span in
                !isHand(span, clip) && (span.joints.values.contains { $0.contains { abs($0.time - t) < half } }
                                        || span.fingers.values.contains { $0.contains { abs($0.time - t) < half } })
            }
        }
        if racketHere || jointsHere {
            // Hidden: each out of where it was, kept to put back.
            if let key = clip.racketKeys.first(where: { abs($0.time - t) < half }) {
                clip.racketHiddenKeys.removeAll { abs($0.time - t) < half }
                clip.racketHiddenKeys = (clip.racketHiddenKeys + [key]).sorted { $0.time < $1.time }
                clip.racketKeys.removeAll { abs($0.time - t) < half }
            }
            var hidden = clip.hiddenJoints
            for l in layers.indices {
                for i in layers[l].spans.indices where !isHand(layers[l].spans[i], clip) {
                    var kept = HiddenJoints(time: t, layer: layers[l].id, span: layers[l].spans[i].id, joints: [:], fingers: [:])
                    for name in Array(layers[l].spans[i].joints.keys) {
                        let here = layers[l].spans[i].joints[name]?.filter { abs($0.time - t) < half } ?? []
                        guard !here.isEmpty else { continue }
                        kept.joints[name] = here
                        layers[l].spans[i].joints[name]?.removeAll { abs($0.time - t) < half }
                        if layers[l].spans[i].joints[name]?.isEmpty == true { layers[l].spans[i].joints[name] = nil }
                    }
                    for name in Array(layers[l].spans[i].fingers.keys) {
                        let here = layers[l].spans[i].fingers[name]?.filter { abs($0.time - t) < half } ?? []
                        guard !here.isEmpty else { continue }
                        kept.fingers[name] = here
                        layers[l].spans[i].fingers[name]?.removeAll { abs($0.time - t) < half }
                        if layers[l].spans[i].fingers[name]?.isEmpty == true { layers[l].spans[i].fingers[name] = nil }
                    }
                    if !kept.joints.isEmpty || !kept.fingers.isEmpty {
                        hidden.removeAll { abs($0.time - t) < half && $0.span == kept.span }
                        hidden.append(kept)
                    }
                }
            }
            if jointsHere { clip.layers = layers }
            clip.hiddenJoints = hidden.sorted { $0.time < $1.time }
        } else {
            // Shown again: each back where it was (one set there meanwhile is replaced).
            if let key = clip.racketHiddenKeys.first(where: { abs($0.time - t) < half }) {
                clip.racketHiddenKeys.removeAll { abs($0.time - t) < half }
                clip.racketKeys = (clip.racketKeys + [key]).sorted { $0.time < $1.time }
            }
            let back = clip.hiddenJoints.filter { abs($0.time - t) < half }
            guard !back.isEmpty else { return }
            for kept in back {
                guard let l = layers.firstIndex(where: { $0.id == kept.layer }),
                      let i = layers[l].spans.firstIndex(where: { $0.id == kept.span }) else { continue }
                for (name, moments) in kept.joints {
                    var all = (layers[l].spans[i].joints[name] ?? []).filter { m in !moments.contains { abs($0.time - m.time) < half } }
                    all += moments
                    layers[l].spans[i].joints[name] = all.sorted { $0.time < $1.time }
                }
                for (name, moments) in kept.fingers {
                    var all = (layers[l].spans[i].fingers[name] ?? []).filter { m in !moments.contains { abs($0.time - m.time) < half } }
                    all += moments
                    layers[l].spans[i].fingers[name] = all.sorted { $0.time < $1.time }
                }
            }
            clip.layers = layers
            clip.hiddenJoints.removeAll { abs($0.time - t) < half }
        }
    }

    /// The joints set by hand at a frame taken away, in every layer's stretches (not the hand's).
    private func fixDeleteJoints(_ clip: Clip, at time: Double) {
        let half = halfFrame(clip)
        var layers = clip.layers
        for l in layers.indices {
            for i in layers[l].spans.indices where !isHand(layers[l].spans[i], clip) {
                for name in Array(layers[l].spans[i].joints.keys) {
                    layers[l].spans[i].joints[name]?.removeAll { abs($0.time - time) < half }
                    if layers[l].spans[i].joints[name]?.isEmpty == true { layers[l].spans[i].joints[name] = nil }
                }
                for name in Array(layers[l].spans[i].fingers.keys) {
                    layers[l].spans[i].fingers[name]?.removeAll { abs($0.time - time) < half }
                    if layers[l].spans[i].fingers[name]?.isEmpty == true { layers[l].spans[i].fingers[name] = nil }
                }
            }
        }
        clip.layers = layers
    }

    /// A key at the frame shown, from the racket as it is now (kept as it is).
    private func fixKeyHere(_ clip: Clip) { fixAddKey(clip, at: fixTime(clip)) }

    /// A frame of the path added to the keys, the racket as the path has it there.
    private func fixAddKey(_ clip: Clip, at t: Double) {
        guard fixKeyAt(clip, t) == nil, let placed = RacketPlacement.at(t, keys: clip.foundRacket) else { return }
        fixSetKey(clip, placed, at: t)
    }

    /// A key's dot dragged on the stage: the racket aimed so its head goes under the pointer (shown at
    /// once at the frame shown), the key set when let go.
    private func fixDragKey(_ clip: Clip, at t: Double, to ray: StageRay?, ended: Bool, from path: [RacketKey]? = nil, makesKey: Bool = true, seeks: Bool = true) {
        guard let index = fixing, let character = BodyCharacter.mannequin, let side = grips[index] else { return }
        if fixKeyDrag?.time != t {
            // (The key there; else, dragging a point of a path, the racket as that path has it.)
            if let key = fixKeyAt(clip, t) {
                fixKeyDrag = (t, RacketPlacement(turn: key.quaternion, size: key.size, lift: key.offset))
            } else if let path, let placed = RacketPlacement.at(t, keys: path) {
                fixKeyDrag = (t, placed)
            } else { return }
            // (On the stage the timeline goes to its frame; on the video the picture stays still under the drag.)
            if seeks, abs(now(clip) - t) > halfFrame(clip) { fixSeek(clip, to: t) }
        }
        defer { if ended { fixKeyDrag = nil } }
        guard let start = fixKeyDrag?.placed, let ray, let pose = pose(clip, at: t) else { return }
        // (The line moved back with the body to where its frame had it.)
        let r = StageRay(origin: ray.origin - fixOffset(clip, at: t), direction: ray.direction)
        guard let aimed = character.aimRacket(pose, side: side, hold: clip.hold, placed: start, at: r, edits: clip.edits(at: t)) else { return }
        fixPreview = (t, aimed)
        // (The path drawn again as it goes, the racket there as dragged.)
        fixLive(clip, at: t, placed: aimed)
        if ended {
            if makesKey { fixSetKey(clip, aimed, at: t) } else { fixPreview = nil }
        }
    }

    /// The path near the frame shown worked out again with the racket at `t` as dragged (a key there for
    /// now), away from the main thread, one at a time: drawn live while a point's dragged.
    private func fixLive(_ clip: Clip, at t: Double, placed: RacketPlacement) {
        guard let index = fixing, let character = BodyCharacter.mannequin, let side = grips[index], let motion = clip.motion?.motion else { return }
        guard !fixLiveBusy else { fixLivePending = (t, placed); return }
        fixLiveBusy = true
        fixLivePending = nil
        let half = halfFrame(clip), range = fixRange(clip)
        var keys = clip.racketKeys.filter { abs($0.time - t) >= half }
        keys.append(RacketKey(time: t, turn: placed.turn, size: placed.size, lift: placed.lift))
        keys.sort { $0.time < $1.time }
        let shown = RacketKey.combined(detected: clip.detectedRacket, keys: keys, smoothFrom: clip.racketSmoothFrom)
        let hold = clip.hold, layers = clip.layers
        let times = fixTimes(clip).filter { range.contains($0) }, yaw = fixYaw(clip), steady = Self.racketSteadying
        let run = fixTrailRun
        Task { @MainActor in
            let fresh = await Task.detached(priority: .userInitiated) { () -> [(time: Double, head: SIMD3<Float>, grip: SIMD3<Float>)] in
                times.compactMap { u in
                    guard let pose = motion.pose(at: u)?.turned(by: yaw) else { return nil }
                    let around = (1...steady).flatMap { [-Double($0), Double($0)] }.compactMap { motion.pose(at: u + $0 / 30)?.turned(by: yaw) }
                    guard let at = character.racketHead(pose, side: side, hold: hold, placed: RacketPlacement.at(u, keys: shown),
                                                        edits: layers.edits(at: u), clear: true, around: around) else { return nil }
                    return (u, at.head, at.grip)
                }
            }.value
            fixLiveBusy = false
            // (Only if the path wasn't worked out again for good meanwhile.)
            if run == fixTrailRun, fixing == index, let first = fresh.first?.time, let last = fresh.last?.time {
                fixTrail = (fixTrail.filter { $0.time < first - half || $0.time > last + half } + fresh).sorted { $0.time < $1.time }
            }
            if let next = fixLivePending { fixLive(clip, at: next.time, placed: next.placed) }
        }
    }

    /// The racket at the frame shown in three angles, each to type or step a degree at a time: how far
    /// above level its head points (Up), which way round the body seen from above (Round: 0° towards the
    /// Front view), and its strings turned about the handle (Strings). Each sets the key there (made if
    /// there's none).
    @ViewBuilder private func fixAngles(_ clip: Clip, index: Int) -> some View {
        if let (pivot, placed, pose, character, side, t) = fixPivot(clip, index: index) {
            let along = simd_normalize(pivot.along)
            let up = Double(asin(max(-1, min(1, along.y)))) * 180 / .pi
            let round = Double(atan2(along.x, along.z)) * 180 / .pi
            let strings = Self.stringsAngle(along: along, face: pivot.face)
            // Turned at once, and keyed.
            let turn = { (axis: SIMD3<Float>, by: Float) in
                guard abs(by) > 1e-5, simd_length(axis) > 1e-6,
                      let turned = character.racketTurned(placed, pose, side: side, hold: clip.hold, edits: clip.edits(at: t),
                                                          about: simd_normalize(axis), by: by) else { return }
                fixPreview = (t, turned)
                fixEdit(clip, turned, at: t, along: along, axis: axis, by: by)
            }
            let aim = { (up: Double, round: Double) in
                let u = up * .pi / 180, r = round * .pi / 180
                let way = SIMD3<Float>(Float(cos(u) * sin(r)), Float(sin(u)), Float(cos(u) * cos(r)))
                turn(simd_cross(along, way), acos(max(-1, min(1, simd_dot(along, way)))))
            }
            Text("Racket direction: Up (above level), Round (seen from above, 0° to the Front view), Strings (face turned about the handle)")
                .font(.caption2).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                fixAngle("Up", value: up, range: -90...90, help: "How far above level the head points (below: less than 0°). Type a value or use the arrows: 1° a step. Sets the key here, if there's one; else puts what was detected right.") {
                    // (Swung up or down about the level line across it: Round and Strings stay as they are.)
                    aim($0, round)
                }
                fixAngle("Round", value: round, range: -180...180, help: "Which way round the body it points, seen from above: 0° towards the Front view. Type a value or use the arrows. Sets the key here.") {
                    // (Turned about the upright: Up and Strings stay as they are.)
                    turn(SIMD3(0, 1, 0), Float(remainder($0 - round, 360) * .pi / 180))
                }
                fixAngle("Strings", value: strings.degrees, range: -180...180, help: "The strings turned about the handle: 0° facing level (the face upright, as at a flat hit), more to face up (open), less to face down (closed). Sets the key here.") {
                    turn(strings.axis, Float(($0 - strings.degrees) * .pi / 180))
                }
            }
        }
    }

    /// The spot of the path at the frame shown (the racket's head) in three coordinates on the stage,
    /// in centimetres, each to type or step: the racket's aimed from the hand towards it, its head a
    /// racket's length from the hand (as near the spot as it reaches). Sets the key there.
    @ViewBuilder private func fixSpot(_ clip: Clip, index: Int) -> some View {
        if let (pivot, placed, pose, character, side, t) = fixPivot(clip, index: index),
           let at = character.racketHead(pose, side: side, hold: clip.hold, placed: placed, edits: clip.edits(at: t), clear: true,
                                         around: fixAround(clip, at: t)) {
            // (Heights from the floor: the stage stands the body on it, its lowest point there; the soles
            // a little under the feet's lowest joints.)
            let feet = character.places(pose, grip: side, hold: clip.hold, edits: clip.edits(at: t))
            let floor = (["LeftToeBase", "RightToeBase", "LeftFoot", "RightFoot"].compactMap { feet[$0]?.y }.min() ?? 0) - 0.03
            let by = fixOffset(clip, at: t) - SIMD3(0, floor, 0)
            let head = at.head + by
            let along = simd_normalize(pivot.along)
            let set = { (x: Double, y: Double, z: Double) in
                let spot = SIMD3<Float>(Float(x / 100), Float(y / 100), Float(z / 100)) - by
                let toward = spot - at.grip
                guard simd_length(toward) > 1e-4 else { return }
                let way = simd_normalize(toward)
                let axis = simd_cross(along, way)
                guard simd_length(axis) > 1e-6,
                      let turned = character.racketTurned(placed, pose, side: side, hold: clip.hold, edits: clip.edits(at: t),
                                                          about: simd_normalize(axis), by: acos(max(-1, min(1, simd_dot(along, way))))) else { return }
                fixPreview = (t, turned)
                fixEdit(clip, turned, at: t, along: along, axis: axis, by: acos(max(-1, min(1, simd_dot(along, way)))))
            }
            let x = Double(head.x) * 100, y = Double(head.y) * 100, z = Double(head.z) * 100
            Text("Racket path spot: the middle of the strings, cm (X across, Y above the floor, Z to the front). Turning the racket moves it too.")
                .font(.caption2).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                fixAngle("X", value: x, range: -500...500, help: "The spot (the racket's head at this frame) across the stage, in cm. Type a value or step a centimetre: the racket's aimed from the hand towards it, and the key set here.") {
                    set($0, y, z)
                }
                fixAngle("Y", value: y, range: -500...500, help: "The spot's height above the floor, in cm. Type a value or step a centimetre.") {
                    set(x, $0, z)
                }
                fixAngle("Z", value: z, range: -500...500, help: "The spot towards the front of the stage (or back), in cm. Type a value or step a centimetre.") {
                    set(x, y, $0)
                }
            }
        }
    }

    private func fixAngle(_ name: String, value: Double, range: ClosedRange<Double>, help: String, set: @escaping (Double) -> Void) -> some View {
        let binding = Binding<Double>(get: { (value * 10).rounded() / 10 }, set: { set(min(range.upperBound, max(range.lowerBound, $0))) })
        return HStack(spacing: 2) {
            Text(name).font(.caption).foregroundStyle(Theme.secondary)
            TextField(name, value: binding, format: .number.precision(.fractionLength(0...1)))
                .textFieldStyle(.roundedBorder)
                .font(.caption.monospacedDigit())
                .frame(width: 46)
                .help(help)
            Stepper(name, value: binding, in: range, step: 1)
                .labelsHidden()
                .help(help)
        }
    }

    /// A point of the racket's path taken away: the key there; else what was put right there by hand;
    /// else what was detected there left out (the path goes by it).
    private func fixDeletePoint(_ clip: Clip, at t: Double) {
        let half = halfFrame(clip)
        if fixKeyAt(clip, t) != nil {
            clip.racketKeys.removeAll { abs($0.time - t) < half }
            clip.racketSmoothFrom.removeAll { abs($0 - t) < half }
        } else if clip.racketMarks.contains(where: { abs($0.time - t) < half && !$0.kind.isBeside }) {
            // (Put right by hand there: that taken away, the twist and smoothing kept.)
            clip.racketMarks.removeAll { abs($0.time - t) < half && !$0.kind.isBeside && !$0.kind.isTwist }
        } else {
            clip.racketMarks.removeAll { abs($0.time - t) < half && !$0.kind.isBeside }
            clip.racketMarks.append(RacketMark(time: t, kind: .wrong))
            clip.racketMarks.sort { $0.time < $1.time }
        }
    }

    /// A detected point chosen to put right: the timeline goes to its frame, the racket's chosen with its
    /// gizmo shown, and At this frame opened.
    private func fixPickDetected(_ clip: Clip, at t: Double) {
        fixSeek(clip, to: t)
        fixChoose(StageEditing.racket)
        var shows = fixShows
        if !shows.contains(.rings) { shows.insert(.rings); fixShows = shows }
        if !fixOpened.contains("At this frame") { fixOpened.insert("At this frame") }
    }

    /// A detected point left out (the path goes by it; what was put right there goes too), or, left out
    /// already, put back.
    private func fixLeaveOut(_ clip: Clip, at t: Double) {
        let half = halfFrame(clip)
        let wasOut = clip.racketMarks.contains { abs($0.time - t) < half && Self.isOut($0.kind) }
        clip.racketMarks.removeAll { abs($0.time - t) < half && !$0.kind.isBeside }
        if !wasOut { clip.racketMarks.append(RacketMark(time: t, kind: .wrong)) }
        clip.racketMarks.sort { $0.time < $1.time }
    }

    /// What was put right by hand at a detected point taken away (it's as detected again).
    private func fixUncorrect(_ clip: Clip, at t: Double) {
        let half = halfFrame(clip)
        clip.racketMarks.removeAll { abs($0.time - t) < half && !$0.kind.isBeside && !Self.isOut($0.kind) }
    }

    /// Whether `t` is between two keys whose stretch goes smoothly through the keys alone (what was
    /// detected there let go).
    private func fixInSmooth(_ clip: Clip, _ t: Double) -> Bool {
        let keys = clip.racketKeys.map(\.time).sorted()
        guard let before = keys.last(where: { $0 < t }), keys.contains(where: { $0 > t }) else { return false }
        return clip.racketSmoothFrom.contains { abs($0 - before) < 1e-6 }
    }

    /// A mark leaving the frame out.
    private static func isOut(_ kind: RacketMark.Kind?) -> Bool { if case .wrong = kind { return true } else { return false } }

    /// The detected points along the path shown, each to click (its gizmo), put right or leave out.
    @ViewBuilder private func fixDetectedList(_ clip: Clip) -> some View {
        let t = now(clip), half = halfFrame(clip), range = fixRange(clip)
        let times = (clip.racketKeys.isEmpty ? fixTrail : fixDetectedTrail).map(\.time).filter { range.contains($0) && !fixInSmooth(clip, $0) }
        let unsure = clip.fixUnsure
        VStack(alignment: .leading, spacing: 4) {
            Text("Points (\(times.count), along the path shown: View sets how much; ↑ ↓ step through them)").font(.caption).foregroundStyle(Theme.secondary)
            if times.isEmpty {
                Text("None along the path shown.").font(.caption2).foregroundStyle(Theme.secondary)
            } else {
                do {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(times, id: \.self) { time in
                                let here = abs(time - t) < half
                                let mark = clip.racketMarks.first { abs($0.time - time) < half && !$0.kind.isBeside }?.kind
                                let out = Self.isOut(mark)
                                let corrected = mark != nil && !out
                                let keyed = fixKeyAt(clip, time) != nil
                                let words = out ? "left out" : corrected ? "corrected" : unsure.contains(where: { abs($0 - time) < half }) ? "unsure" : "detected"
                                HStack(spacing: 6) {
                                    Button { fixPickDetected(clip, at: time) } label: {
                                        HStack(spacing: 6) {
                                            Circle().fill(out ? Color.red : corrected ? Theme.accent : words == "unsure" ? Color.orange : Color.gray).frame(width: 6, height: 6)
                                            Text(String(format: "%.3f s", time)).font(.caption.monospacedDigit())
                                            Text(words + (keyed ? " · key" : "")).font(.caption2).foregroundStyle(Theme.secondary)
                                            Spacer(minLength: 0)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .help("Go to this frame and edit the racket there with the gizmo.")
                                    if corrected {
                                        Button { fixUncorrect(clip, at: time) } label: { Image(systemName: "arrow.uturn.backward").font(.caption2) }
                                            .buttonStyle(.plain)
                                            .help("Restore this point to what was detected: what you put right here is taken away.")
                                    }
                                    Button { fixLeaveOut(clip, at: time) } label: {
                                        Image(systemName: out ? "eye.slash" : "eye").font(.caption2)
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(out ? Theme.accent : Theme.secondary)
                                    .help(out ? "Show this point again: what was detected here is used again." : "Hide this point: what was detected here isn't the racket; the path goes by it. Click again to show it.")
                                }
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(here ? Theme.accent.opacity(0.25) : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                                .id(time)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollPosition(id: $fixPointsScrolled, anchor: .center)
                    .frame(maxHeight: 180)
                    .onChange(of: times.first(where: { abs($0 - t) < half })) { _, now in
                        if let now { withAnimation(.snappy) { fixPointsScrolled = now } }
                    }
                    // ↑ and ↓: the point before or after the frame shown, chosen with its gizmo.
                    .background {
                        Button("") { if let to = times.last(where: { $0 < t - half }) { fixPickDetected(clip, at: to) } }
                            .keyboardShortcut(.upArrow, modifiers: [])
                            .opacity(0).allowsHitTesting(false)
                            .help("The detected point before (↑).")
                        Button("") { if let to = times.first(where: { $0 > t + half }) { fixPickDetected(clip, at: to) } }
                            .keyboardShortcut(.downArrow, modifiers: [])
                            .opacity(0).allowsHitTesting(false)
                            .help("The detected point after (↓).")
                    }
                }
            }
        }
    }

    /// The picture's fit at `t` (Fix mode): the 3D body matched to where Vision saw it over ±0.75 s.
    /// The joints marked on the video: the AI's name for each, the skeleton's joint at it, and the joint
    /// its bone comes from (drawn as a line).
    static let markable: [(joint: BodyJoint, skeleton: String, from: BodyJoint?)] = [
        (.centerHead, "Head", nil),
        (.leftShoulder, "LeftArm", .rightShoulder), (.rightShoulder, "RightArm", nil),
        (.leftElbow, "LeftForeArm", .leftShoulder), (.rightElbow, "RightForeArm", .rightShoulder),
        (.leftWrist, "LeftHand", .leftElbow), (.rightWrist, "RightHand", .rightElbow),
        (.leftHip, "LeftUpLeg", .leftShoulder), (.rightHip, "RightUpLeg", .rightShoulder),
        (.leftKnee, "LeftLeg", .leftHip), (.rightKnee, "RightLeg", .rightHip),
        (.leftAnkle, "LeftFoot", .leftKnee), (.rightAnkle, "RightFoot", .rightKnee),
    ]

    /// Where the AI saw the body in the picture at the frame nearest `t`.
    private func fixSeenBody(_ clip: Clip, _ t: Double) -> [String: SIMD2<Float>] {
        let half = halfFrame(clip)
        return clip.racketSeen.filter { abs($0.time - t) < half }.min { abs($0.time - t) < abs($1.time - t) }?.body ?? [:]
    }

    /// Where the AI's joints on the picture are likely wrong, to look at first, as stretches of frames: a
    /// joint it lost for a moment (seen just before and after), or one that jumps away from where it was
    /// either side (more than an eighth of the body's height, while those two agree). Frames you've marked
    /// left out.
    private func fixBodyChecks(_ clip: Clip) -> [(time: Double, end: Double, joints: [BodyJoint], lost: Bool)] {
        let half = halfFrame(clip)
        let seen = clip.racketSeen.filter { $0.body != nil }.sorted { $0.time < $1.time }
        guard seen.count >= 3 else { return [] }
        var flagged: [(time: Double, joints: Set<BodyJoint>, lost: Bool)] = []
        for i in 1..<(seen.count - 1) {
            let t = seen[i].time
            guard t >= clip.trimStart - half, t <= clip.end + half, !clip.bodyDrafts.keys.contains(where: { abs($0 - t) < half }) else { continue }
            let body = seen[i].body ?? [:], before = seen[i - 1].body ?? [:], after = seen[i + 1].body ?? [:]
            let ys = body.values.map(\.y)
            let tall = max(40, (ys.max() ?? 0) - (ys.min() ?? 0))
            var joints: Set<BodyJoint> = [], lost = false
            for m in Self.markable {
                let name = m.joint.rawValue
                guard let a = before[name], let b = after[name] else { continue }
                guard let q = body[name] else { joints.insert(m.joint); lost = true; continue }
                if simd_distance(q, (a + b) / 2) > tall / 8 && simd_distance(a, b) < tall / 6 { joints.insert(m.joint) }
            }
            if !joints.isEmpty { flagged.append((t, joints, lost)) }
        }
        // (Frames a few apart run together into one stretch.)
        var out: [(time: Double, end: Double, joints: [BodyJoint], lost: Bool)] = []
        var run: (time: Double, end: Double, joints: Set<BodyJoint>, lost: Bool)?
        for f in flagged {
            if var r = run, f.time - r.end < 0.1 {
                r.end = f.time; r.joints.formUnion(f.joints); r.lost = r.lost || f.lost; run = r
            } else {
                if let r = run { out.append((r.time, r.end, Self.markable.map(\.joint).filter(r.joints.contains), r.lost)) }
                run = (f.time, f.time, f.joints, f.lost)
            }
        }
        if let r = run { out.append((r.time, r.end, Self.markable.map(\.joint).filter(r.joints.contains), r.lost)) }
        return out
    }

    /// The stretches to check, each to go to (its joints in question named).
    @ViewBuilder private func fixBodyCheckList(_ clip: Clip, _ checks: [(time: Double, end: Double, joints: [BodyJoint], lost: Bool)]) -> some View {
        let t = fixTime(clip), half = halfFrame(clip)
        if checks.isEmpty {
            Text("The AI saw every joint smoothly on the frames you haven't marked. Still look over the swing on the video.")
                .font(.caption2).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        } else {
            Text("Where the AI may have joints wrong: one lost for a moment, or one that jumps. Click to go there, drag what's wrong; a frame drops off once you've marked it.")
                .font(.caption2).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(checks, id: \.time) { check in
                        Button { fixSeek(clip, to: check.time) } label: {
                            HStack(spacing: 6) {
                                Circle().fill(check.lost ? Color.red : Color.orange).frame(width: 6, height: 6)
                                Text(check.end - check.time < half ? String(format: "%.2f s", check.time) : String(format: "%.2f–%.2f s", check.time, check.end))
                                    .font(.caption.monospacedDigit())
                                Text(check.joints.prefix(3).map { Self.jointShort($0) }.joined(separator: ", ") + (check.joints.count > 3 ? " +\(check.joints.count - 3)" : "")
                                     + (check.lost ? " · lost" : " · jumps"))
                                    .font(.caption2).foregroundStyle(Theme.secondary).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(t > check.time - half && t < check.end + half ? Theme.accent.opacity(0.25) : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Go to the start of this stretch to check the joints there on the video.")
                    }
                }
            }
            .frame(maxHeight: 180)
        }
    }

    /// A joint marked on the video at `t` (nil: unmarked), kept as put.
    private func fixSetBodyMark(_ clip: Clip, at t: Double, _ joint: String, _ point: SIMD2<Float>?) {
        let half = halfFrame(clip)
        var all = clip.bodyDrafts
        let key = all.keys.first { abs($0 - t) < half } ?? t
        var marks = all[key] ?? [:]
        marks[joint] = point
        all[key] = marks.isEmpty ? nil : marks
        clip.bodyDrafts = all
    }

    /// The joints that move with `joint` when it's turned on the video: the rest of its limb (a shoulder,
    /// elbow, knee) or, for a hip, the whole body above it.
    static func hangingFrom(_ joint: BodyJoint) -> [BodyJoint] {
        switch joint {
        case .leftShoulder: [.leftElbow, .leftWrist]
        case .rightShoulder: [.rightElbow, .rightWrist]
        case .leftElbow: [.leftWrist]
        case .rightElbow: [.rightWrist]
        case .leftKnee: [.leftAnkle]
        case .rightKnee: [.rightAnkle]
        case .leftHip, .rightHip: [.centerHead, .leftShoulder, .rightShoulder, .leftElbow, .rightElbow, .leftWrist, .rightWrist]
        default: []
        }
    }

    /// A joint's short name, by its dot on the video ("L elbow").
    static func jointShort(_ joint: BodyJoint) -> String {
        let words = jointWords(joint)
        return words.replacingOccurrences(of: "Left ", with: "L ").replacingOccurrences(of: "Right ", with: "R ")
    }

    /// Body on the video: the skeleton at the frame shown, each joint where you marked it, else where
    /// Finish worked it out between marks, else where the 3D body is; the AI's joints as rings it snaps to.
    /// Click a joint to choose it (or in Body's list): its name shows, and a turning handle if anything
    /// hangs from it (turn a hip: the body above it turns; an elbow: the wrist). Drag a joint to mark it
    /// where it is; double-click a marked one to unmark it.
    @ViewBuilder private func fixBodyLayer(_ clip: Clip, size: CGSize, raw: @escaping (SIMD3<Double>) -> SIMD2<Double>, zoom: CGFloat) -> some View {
        let t = fixTime(clip), half = halfFrame(clip)
        if let index = fixing, let character = BodyCharacter.mannequin, let pose = pose(clip, at: t) {
            let side = grips[index], edits = clip.edits(at: t)
            let v = travel(clip, at: t), by = SIMD3<Float>(Float(v.x), Float(v.y), Float(v.z))
            let marks = clip.bodyDrafts.first { abs($0.key - t) < half }?.value ?? [:]
            let between = fixBodyBetween.first { abs($0.key - t) < half }?.value ?? [:]
            let seen = fixSeenBody(clip, t)
            let places = character.places(pose, grip: side, hold: clip.hold, edits: edits)
            let still: [String: SIMD2<Float>] = Dictionary(uniqueKeysWithValues: Self.markable.compactMap { m -> (String, SIMD2<Float>)? in
                let name = m.joint.rawValue
                // (Yours; else worked out between yours; else where the AI saw it: what you put right.)
                if let q = marks[name] ?? between[name] ?? seen[name] { return (name, q) }
                guard let p = places[m.skeleton] else { return nil }
                let q = raw(SIMD3<Double>(p + by))
                return (name, SIMD2(Float(q.x), Float(q.y)))
            })
            // (As it's being dragged or turned.)
            let points: [String: SIMD2<Float>] = {
                var out = still
                if let drag = fixBodyDrag { out[drag.joint] = drag.at }
                if let turn = fixBodyTurn, let pivot = still[turn.joint], let joint = BodyJoint(rawValue: turn.joint) {
                    let c = cos(turn.angle), s = sin(turn.angle)
                    for j in Self.hangingFrom(joint) {
                        guard let q = still[j.rawValue] else { continue }
                        let d = q - pivot
                        out[j.rawValue] = pivot + SIMD2(d.x * c - d.y * s, d.x * s + d.y * c)
                    }
                }
                return out
            }()
            let picked = fixBodyPick.flatMap(BodyJoint.init(rawValue:))
            GeometryReader { geo in
                let box = geo.size
                let scale = min(box.width / size.width, box.height / size.height)
                let ox = (box.width - size.width * scale) / 2, oy = (box.height - size.height * scale) / 2
                let view = { (q: SIMD2<Float>) -> CGPoint in CGPoint(x: ox + CGFloat(q.x) * scale, y: oy - CGFloat(q.y) * scale) }
                let picture = { (p: CGPoint) -> SIMD2<Float> in SIMD2(Float((p.x - ox) / scale), Float(-(p.y - oy) / scale)) }
                let unit = 1 / max(1, zoom)
                ZStack {
                    // (Drawn as big as it's zoomed to, then shrunk back: the video's zoom then enlarges it
                    // to its own size, so the names and lines stay sharp instead of a small drawing blown up.)
                    let sharp = max(1, zoom)
                    Canvas { context, _ in
                        context.scaleBy(x: sharp, y: sharp)
                        // The bones, and the AI's joints as rings.
                        var bones: [(String, String)] = Self.markable.compactMap { m in m.from.map { (m.joint.rawValue, $0.rawValue) } }
                        bones.append((BodyJoint.leftHip.rawValue, BodyJoint.rightHip.rawValue))
                        for (a, b) in bones {
                            guard let qa = points[a], let qb = points[b] else { continue }
                            var line = Path(); line.move(to: view(qa)); line.addLine(to: view(qb))
                            context.stroke(line, with: .color(Self.bodyMark.opacity(0.8)), lineWidth: 1.5 * unit)
                        }
                        for (_, q) in seen {
                            let p = view(q), r = 6 * unit
                            context.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(.yellow.opacity(0.6)),
                                           style: StrokeStyle(lineWidth: unit, dash: [2 * unit, 2 * unit]))
                        }
                        // The names by the dots (the chosen one's always).
                        for m in Self.markable {
                            guard let q = points[m.joint.rawValue], fixBodyNames || m.joint == picked else { continue }
                            let p = view(q)
                            let chosen = m.joint == picked
                            let words = chosen ? Self.jointWords(m.joint) : Self.jointShort(m.joint)
                            let font = Font.system(size: (chosen ? 13 : 11) * unit, weight: .semibold)
                            let right = !m.joint.rawValue.hasPrefix("left")
                            let at = CGPoint(x: p.x + (right ? 10 : -10) * unit, y: p.y - 8 * unit)
                            // (On a dark label of its own, so it reads sharp over any picture: no soft outline.)
                            let label = context.resolve(Text(words).font(font).foregroundStyle(chosen ? Color.yellow : Color.white))
                            let size = label.measure(in: CGSize(width: 400, height: 100))
                            let pad = CGSize(width: 4 * unit, height: 1.5 * unit)
                            let box = CGRect(x: right ? at.x - pad.width : at.x - size.width - pad.width, y: at.y - size.height / 2 - pad.height,
                                             width: size.width + 2 * pad.width, height: size.height + 2 * pad.height)
                            context.fill(Path(roundedRect: box, cornerRadius: 4 * unit), with: .color(.black.opacity(0.78)))
                            if chosen { context.stroke(Path(roundedRect: box, cornerRadius: 4 * unit), with: .color(.yellow), lineWidth: unit) }
                            context.draw(label, at: at, anchor: right ? .leading : .trailing)
                        }
                    }
                    .frame(width: box.width * sharp, height: box.height * sharp)
                    .scaleEffect(1 / sharp, anchor: .topLeading)
                    .frame(width: box.width, height: box.height, alignment: .topLeading)
                    .allowsHitTesting(false)
                    ForEach(Self.markable, id: \.joint) { m in
                        let name = m.joint.rawValue
                        if let q = points[name] {
                            let marked = marks[name] != nil, chosen = m.joint == picked
                            Circle()
                                .fill(marked ? Self.bodyMark : Color.black.opacity(0.35))
                                .overlay(Circle().stroke(chosen ? Color.yellow : marked ? Color.white : Self.bodyMark, lineWidth: (chosen ? 2.5 : 1.5) * unit))
                                .frame(width: (chosen ? 14 : 11) * unit, height: (chosen ? 14 : 11) * unit)
                                .contentShape(Circle().scale(1.8))
                                .position(view(q))
                                .onTapGesture(count: 2) { if marked { fixSetBodyMark(clip, at: t, name, nil) } }
                                .onTapGesture { fixBodyPick = name }
                                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("fixBody"))
                                    .onChanged { g in fixBodyPick = name; fixBodyDrag = (name, picture(g.location)) }
                                    .onEnded { g in
                                        var at = picture(g.location)
                                        // (Near where the AI saw it: onto it.)
                                        if let s = seen[name], simd_distance(s, at) * Float(scale * zoom) < 9 { at = s }
                                        fixBodyDrag = nil
                                        fixSetBodyMark(clip, at: t, name, at)
                                    })
                                .help("\(Self.jointWords(m.joint)): click to choose it, drag to where it really is in the picture" + (marked ? " (marked: double-click to unmark)." : "."))
                        }
                    }
                    // (A joint's name, clicked: that joint chosen.)
                    ForEach(Self.markable, id: \.joint) { m in
                        if let q = points[m.joint.rawValue], fixBodyNames || m.joint == picked {
                            let p = view(q), chosen = m.joint == picked
                            let words = chosen ? Self.jointWords(m.joint) : Self.jointShort(m.joint)
                            let right = !m.joint.rawValue.hasPrefix("left")
                            let w = CGFloat(words.count) * (chosen ? 8.5 : 7.5) * unit + 6 * unit, h = 16 * unit
                            Color.clear
                                .frame(width: w, height: h)
                                .contentShape(Rectangle())
                                .position(x: p.x + (right ? 10 * unit + w / 2 - 3 * unit : -10 * unit - w / 2 + 3 * unit), y: p.y - 8 * unit)
                                .onTapGesture { fixBodyPick = m.joint.rawValue }
                                // (Dragged by its name: the joint moves as by its dot.)
                                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("fixBody"))
                                    .onChanged { g in
                                        let name = m.joint.rawValue
                                        fixBodyPick = name
                                        let o = view(still[name] ?? q), off = CGPoint(x: g.startLocation.x - o.x, y: g.startLocation.y - o.y)
                                        fixBodyDrag = (name, picture(CGPoint(x: g.location.x - off.x, y: g.location.y - off.y)))
                                    }
                                    .onEnded { g in
                                        let name = m.joint.rawValue
                                        let o = view(still[name] ?? q), off = CGPoint(x: g.startLocation.x - o.x, y: g.startLocation.y - o.y)
                                        var at = picture(CGPoint(x: g.location.x - off.x, y: g.location.y - off.y))
                                        if let s = seen[name], simd_distance(s, at) * Float(scale * zoom) < 9 { at = s }
                                        fixBodyDrag = nil
                                        fixSetBodyMark(clip, at: t, name, at)
                                    })
                                .help("The \(Self.jointWords(m.joint).lowercased()): click to choose it, drag to move it as by its dot.")
                        }
                    }
                    // The chosen joint's turning handle: turns what hangs from it round it.
                    if let picked, !Self.hangingFrom(picked).isEmpty, let q = still[picked.rawValue] {
                        let centre = view(q)
                        let knob = CGPoint(x: centre.x, y: centre.y - 46 * unit)
                        let shownKnob: CGPoint = {
                            guard let turn = fixBodyTurn else { return knob }
                            // (Picture angles are y up; the screen's y down.)
                            let a = -CGFloat(turn.angle)
                            let dx = knob.x - centre.x, dy = knob.y - centre.y
                            return CGPoint(x: centre.x + dx * cos(a) - dy * sin(a), y: centre.y + dx * sin(a) + dy * cos(a))
                        }()
                        Path { p in p.move(to: centre); p.addLine(to: shownKnob) }
                            .stroke(Color.yellow.opacity(0.8), style: StrokeStyle(lineWidth: 1.2 * unit, dash: [3 * unit, 2 * unit]))
                            .allowsHitTesting(false)
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11 * unit, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 20 * unit, height: 20 * unit)
                            .background(Circle().fill(Color.yellow))
                            .contentShape(Circle().scale(1.4))
                            .position(shownKnob)
                            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("fixBody"))
                                .onChanged { g in
                                    let from = atan2(g.startLocation.y - centre.y, g.startLocation.x - centre.x)
                                    let to = atan2(g.location.y - centre.y, g.location.x - centre.x)
                                    fixBodyTurn = (picked.rawValue, -Float(to - from))
                                }
                                .onEnded { _ in
                                    // Everything turned is marked where it's now (kept as put).
                                    let turned = Self.hangingFrom(picked).map(\.rawValue)
                                    var all = clip.bodyDrafts
                                    let key = all.keys.first { abs($0 - t) < half } ?? t
                                    var here = all[key] ?? [:]
                                    for name in turned { if let q = points[name] { here[name] = q } }
                                    all[key] = here
                                    fixBodyTurn = nil
                                    clip.bodyDrafts = all
                                })
                            .help("Turn the \(Self.jointWords(picked).lowercased()): " + (picked == .leftHip || picked == .rightHip ? "the whole body above it turns round it" : "the rest of the \(picked.rawValue.contains("Knee") ? "leg" : "arm") turns round it") + ". What moves is marked where it ends up.")
                    }
                }
                .coordinateSpace(name: "fixBody")
            }
        }
    }

    /// A joint in words ("Left elbow").
    static func jointWords(_ joint: BodyJoint) -> String {
        let raw = joint.rawValue
        if raw == "centerHead" { return "Head" }
        let side = raw.hasPrefix("left") ? "Left " : raw.hasPrefix("right") ? "Right " : ""
        let rest = raw.replacingOccurrences(of: "left", with: "").replacingOccurrences(of: "right", with: "").lowercased()
        return side + rest
    }

    /// The camera's projection at `t`: the stage's space to the picture.
    private func fixRawFit(_ clip: Clip, at t: Double) -> ((SIMD3<Double>) -> SIMD2<Double>)? {
        let near = clip.racketSeen.filter { $0.body != nil && abs($0.time - t) <= 0.75 }
        let samples: [(pose: Pose3D, shift: SIMD3<Double>, body: [String: SIMD2<Float>], weight: Double)] = near.compactMap { m in
            guard let p = pose(clip, at: m.time), let body = m.body else { return nil }
            let d = (m.time - t) / 0.3, v = travel(clip, at: m.time)
            return (p, SIMD3(v.x, v.y, v.z), body, exp(-d * d / 2))
        }
        return Self.fitPicture(samples, size: clip.engine.player?.currentItem?.presentationSize, url: clip.url)
    }

    private func fixPictureFit(_ clip: Clip, at t: Double) -> PictureFit? {
        guard let raw = fixRawFit(clip, at: t) else { return nil }
        let fit = fixFit(raw, clip, at: t)
        return fit.usable ? fit : nil
    }

    /// What changes what's drawn while playing: when it does, it's worked out again.
    private func fixPlayKey(_ clip: Clip) -> String {
        "\(clip.racketDrafts.hashValue)|\(clip.racket2DFollow)|\(fixInBetween.count)|\(clip.foundRacket.count)|\(clip.racketKeys.hashValue)|\(fixSpan(clip))|\(clip.racketMarks.count)"
            + "|\(clip.bodyDrafts.hashValue)|\(fixBodyBetween.count)|\(clip.layers.hashValue)|\(fixVideoRacket)|\(fixVideoBody)|\(fixCameraCount)"
    }

    /// The racket and body on the picture at every frame of the swing, for playing: your 2D keys as
    /// drawn, the frames between as Finish worked them out, the rest as the 3D has it. Once, till
    /// something changes.
    private func fixPreparePlayback(_ clip: Clip) {
        let key = fixPlayKey(clip)
        guard key != fixPlayStamp, let index = fixing else { return }
        let span = fixSpan(clip), half = halfFrame(clip)
        let character = BodyCharacter.mannequin, side = grips[index]
        var frames: [FixPlayFrames.Frame] = []
        for t in fixTimes(clip) where span.contains(t) {
            var frame = FixPlayFrames.Frame(time: t)
            let raw = fixRawFit(clip, at: t)
            if fixVideoRacket {
                switch fixHeadDraft(clip, at: t) {
                case let .rig(r, _)?: frame.racket = r; frame.racketKey = true
                case .hidden?: break
                default:
                    if Self.isOut(clip.racketMarks.first { abs($0.time - t) < half && !$0.kind.isBeside }?.kind) { break }
                    if let r = fixInBetweenAt(clip, t) { frame.racket = r; break }
                    if !clip.showsFoundRacket { break }
                    if let raw {
                        let fit = fixFit(raw, clip, at: t), v = travel(clip, at: t)
                        if fit.usable { frame.racket = fixRigBase(clip, at: t, fit: fit, shift: SIMD3(v.x, v.y, v.z))?.rig }
                    }
                }
            }
            if fixVideoBody {
                let marks = clip.bodyDrafts.first { abs($0.key - t) < half }?.value ?? [:]
                let between = fixBodyBetween.first { abs($0.key - t) < half }?.value ?? [:]
                let seen = fixSeenBody(clip, t)
                var places: [String: SIMD3<Float>] = [:]
                if let character, let pose = pose(clip, at: t) { places = character.places(pose, grip: side, hold: clip.hold, edits: clip.edits(at: t)) }
                let v = travel(clip, at: t), by = SIMD3<Float>(Float(v.x), Float(v.y), Float(v.z))
                for m in Self.markable {
                    let name = m.joint.rawValue
                    if let q = marks[name] ?? between[name] ?? seen[name] { frame.body[name] = q; continue }
                    if let raw, let p = places[m.skeleton] { let q = raw(SIMD3<Double>(p + by)); frame.body[name] = SIMD2(Float(q.x), Float(q.y)) }
                }
                frame.bodyKey = !marks.isEmpty
            }
            frames.append(frame)
        }
        var bones = Self.markable.compactMap { m in m.from.map { (m.joint.rawValue, $0.rawValue) } }
        bones.append((BodyJoint.leftHip.rawValue, BodyJoint.rightHip.rawValue))
        let duration = clip.engine.player?.currentItem?.duration.seconds ?? 0
        fixPlay = FixPlayFrames(frames: frames, bones: bones, duration: duration.isFinite && duration > 0 ? duration : (frames.last?.time ?? 0) + 1,
                                showsRacket: fixVideoRacket, showsBody: fixVideoBody)
        fixPlayStamp = key
    }

    /// The 3D as it is now drawn over the clip's video (Fix mode): the body fitted to where Vision saw it
    /// in the picture at this moment (a straight projection, the camera taken as far off), the racket and
    /// its path drawn with the same fit, and the head the finder saw, to see what to put right.
    @ViewBuilder private func fixVideoOverlay(_ item: (index: Int, clip: Clip)) -> some View {
        let clip = item.clip
        if fixing == item.index, fixHeadEditing || showing(.video), grips[item.index] != nil,
           let size = clip.engine.player?.currentItem?.presentationSize, size.width > 0, size.height > 0 {
            let t = now(clip)
            // (The body as Vision saw it over ±0.75 s, each where it had travelled: the camera taken as still.)
            let near = fixHeadEditing && clip.engine.isPlaying ? [] : clip.racketSeen.filter { $0.body != nil && abs($0.time - t) <= 0.75 }
            let shifted = { (at: Double) -> SIMD3<Double> in let v = travel(clip, at: at); return SIMD3(v.x, v.y, v.z) }
            let samples: [(pose: Pose3D, shift: SIMD3<Double>, body: [String: SIMD2<Float>], weight: Double)] = near.compactMap { m in
                guard let p = pose(clip, at: m.time), let body = m.body else { return nil }
                let d = (m.time - t) / 0.3
                return (p, shifted(m.time), body, exp(-d * d / 2))
            }
            let here = shifted(t)
            let playing = fixHeadEditing && clip.engine.isPlaying
            let fit = playing ? nil : Self.fitPicture(samples, size: size, url: clip.url)
            let _ = fixCameraCount
            if playing {
                // Playing: the racket drawn from each frame's as worked out before, in step with the frame
                // the video shows (nothing worked out while it plays).
                if let playerItem = clip.engine.player?.currentItem {
                    FixPlayView(item: playerItem, play: fixPlay, picture: size)
                        .allowsHitTesting(false)
                        .onAppear { fixPreparePlayback(clip) }
                        // (Racket or Body switched on or off while it plays: what plays changes with it.)
                        .onChange(of: fixVideoRacket) { fixPreparePlayback(clip) }
                        .onChange(of: fixVideoBody) { fixPreparePlayback(clip) }
                }
            } else if fixHeadEditing {
                if fixVideoRacket { fixHeadLayer(clip, size: size, fit: fit, shifted: shifted, zoom: videoZooms[item.index]) }
                if fixVideoBody, let fit { fixBodyLayer(clip, size: size, raw: fit, zoom: videoZooms[item.index]) }
            } else if let pose = pose(clip, at: t), let fit {
                // (No racket on the video, nor its choices: only the body and the path of its head.)
                let range = fixRange(clip)
                let path = fixTrail.filter { range.contains($0.time) }.map { f -> SIMD3<Float> in
                    let by = shifted(f.time) - here
                    return f.head + SIMD3(Float(by.x), Float(by.y), Float(by.z))
                }
                Canvas { context, box in
                    // Picture pixels (y up from the top edge: below it, negative) to the view (the picture fitted in it).
                    let scale = min(box.width / size.width, box.height / size.height)
                    let ox = (box.width - size.width * scale) / 2, oy = (box.height - size.height * scale) / 2
                    // (The finder's points are mirrored with the clip already, as the picture shows.)
                    func view(_ q: SIMD2<Double>) -> CGPoint { CGPoint(x: ox + q.x * scale, y: oy - q.y * scale) }
                    func at(_ p: SIMD3<Float>) -> CGPoint { view(fit(SIMD3<Double>(Double(p.x), Double(p.y), Double(p.z)) + here)) }
                    func joint(_ j: BodyJoint) -> CGPoint? { pose.joints[j].map { view(fit(SIMD3($0.x, $0.y, $0.z) + here)) } }
                    var bones = Path()
                    for (a, b) in Self.fixBones { if let p = joint(a), let q = joint(b) { bones.move(to: p); bones.addLine(to: q) } }
                    context.stroke(bones, with: .color(.white.opacity(0.7)), lineWidth: 1.2)
                    if path.count > 1 {
                        var line = Path()
                        line.addLines(path.map(at))
                        context.stroke(line, with: .color(.yellow.opacity(0.8)), style: StrokeStyle(lineWidth: 1.2, dash: [3, 2]))
                    }
                }
                .allowsHitTesting(false)
            }
        }
    }

    /// A frame's racket as the 3D has it now (through its keys), over the picture by `fit` (the stage's
    /// space moved by `shift`, where the body had travelled then).
    private func fixRigBase(_ clip: Clip, at u: Double, fit: PictureFit, shift: SIMD3<Double>, edits given: JointEdits? = nil) -> RigBase? {
        guard let index = fixing, let character = BodyCharacter.mannequin, let side = grips[index], let pose = pose(clip, at: u) else { return nil }
        let placed = RacketPlacement.at(u, keys: clip.foundRacket)
        let around = fixAround(clip, at: u), edits = given ?? clip.edits(at: u)
        guard let held = character.racketHead(pose, side: side, hold: clip.hold, placed: placed, edits: edits, clear: true, around: around),
              let r = character.racket(pose, side: side, hold: clip.hold, placed: placed, edits: edits, clear: true, around: around) else { return nil }
        let by = SIMD3<Float>(Float(shift.x), Float(shift.y), Float(shift.z))
        let rig = RacketRig2D.head(grip: fit.point(held.grip + by), centre: held.head + by, along: r.along, face: r.face, size: r.size, fit: fit)
        return RigBase(rig: rig, along: r.along, face: r.face, reach: simd_distance(held.head, held.grip), size: r.size)
    }

    /// The racket in the hand that sits as `rig` shows it on the picture: turned the way its head's oval
    /// says, its strings faced so, and moved from the hand as far as the handle's been moved (worked over
    /// a few times, as the racket's kept out of the body after).
    private func fixRigPlacement(_ clip: Clip, _ rig: RacketRig2D, fit: PictureFit, at u: Double, edits given: JointEdits? = nil) -> RacketPlacement? {
        guard let index = fixing, let character = BodyCharacter.mannequin, let side = grips[index], let pose = pose(clip, at: u) else { return nil }
        let t = travel(clip, at: u), shift = SIMD3<Double>(t.x, t.y, t.z)
        guard let base = fixRigBase(clip, at: u, fit: fit, shift: shift, edits: given) else {
            Self.fixLog.error("Finish: no racket in the hand at \(u, format: .fixed(precision: 3)) s to start from")
            return nil
        }
        // (The rim drawn so no racket fits it, an oval no head of its size makes: its way from the handle to
        // the head's middle as drawn, its strings faced as the racket was.)
        let solved = rig.solve(fit, size: base.size) ?? {
            Self.fixLog.notice("Finish: the rim at \(u, format: .fixed(precision: 3)) s fits no racket head; its way taken from handle to head, its face kept")
            let flat = fit.lifted(rig.centre - rig.grip)
            return RacketRig2D.Solved(along: simd_length(flat) > 1e-4 ? simd_normalize(flat) : base.along, across: .zero, face: base.face, near: 1)
        }()
        let around = fixAround(clip, at: u), edits = given ?? clip.edits(at: u), hold = clip.hold
        let by = SIMD3<Float>(Float(shift.x), Float(shift.y), Float(shift.z))
        // Its way: from the handle to the middle of the head as drawn, leaning out of the picture (the way
        // the head's oval says) as far as a racket of its length must to look that long: so both land where
        // they were put. (Drawn longer than it is, as the oval has it, from the handle.) Its strings: as the
        // oval has them, square to that.
        let flat = fit.lifted(rig.centre - rig.grip), length = simd_length(flat)
        let out: Float = simd_dot(solved.along, fit.depth) < 0 ? -1 : 1
        let along = length > 1e-4 && length < base.reach
            ? simd_normalize(flat + fit.depth * out * (base.reach * base.reach - length * length).squareRoot())
            : solved.along
        var face = solved.face - along * simd_dot(solved.face, along)
        face = simd_length(face) > 1e-4 ? simd_normalize(face) : solved.face
        guard let turn = character.racketTurn(pose, side: side, hold: hold, along: along, face: face, edits: edits) else {
            Self.fixLog.error("Finish: the racket at \(u, format: .fixed(precision: 3)) s can't be turned in the hand that way")
            return nil
        }
        // In the hand, always: pointing as drawn, held where the hand is. (Moving it off the hand to where
        // the drawn handle falls in 3D only followed the camera's fit, which misses by a hand's width or
        // more: the racket floated off the hand, or the arm was pulled out to it. Where the hand is, the
        // body marks say.)
        _ = around; _ = by
        return RacketPlacement(turn: turn, size: base.size, lift: .zero)
    }

    /// What's been put right at a frame and not applied yet.
    private func fixHeadDraft(_ clip: Clip, at t: Double) -> RigDraft? {
        let half = halfFrame(clip)
        return fixHeadDrafts.first { abs($0.key - t) < half }?.value
    }

    /// Put right at a frame (not applied yet).
    private func fixSetHeadDraft(_ clip: Clip, at t: Double, _ draft: RigDraft?) {
        // (A step to undo: each press, each drag as a whole.)
        if !(fixRigDragging && fixRigStepTaken) { fixDraftStep() }
        let half = halfFrame(clip)
        for key in fixHeadDrafts.keys where abs(key - t) < half { fixHeadDrafts[key] = nil }
        if let draft { fixHeadDrafts[t] = draft }
        fixHeadApplied = false
    }

    /// A step to undo: what's set on the video now, kept.
    private func fixDraftStep() {
        fixDraftPast.append(fixHeadDrafts)
        if fixDraftPast.count > 200 { fixDraftPast.removeFirst() }
        fixDraftFuture = []
        if fixRigDragging { fixRigStepTaken = true }
    }

    /// Undo (or redo) what's been set on the video and not applied: true when there was a step to take.
    private func fixDraftUndo(redo: Bool) -> Bool {
        guard fixHeadEditing else { return false }
        if redo {
            guard let next = fixDraftFuture.popLast() else { return false }
            fixDraftPast.append(fixHeadDrafts)
            fixHeadDrafts = next
        } else {
            guard let last = fixDraftPast.popLast() else { return false }
            fixDraftFuture.append(fixHeadDrafts)
            fixHeadDrafts = last
        }
        fixHeadApplied = false
        return true
    }

    /// A drag of the racket on the video begun or ended (one step to undo).
    private func fixRigDrag(_ on: Bool) {
        fixRigDragging = on
        if !on { fixRigStepTaken = false }
    }

    /// On (or back) `by` frames: stopping at a key on the way.
    private func fixHeadStep(_ clip: Clip, by: Int) {
        let t = fixTime(clip), half = halfFrame(clip)
        let times = fixTimes(clip)
        let ahead = by > 0 ? times.filter { $0 > t + half } : times.filter { $0 < t - half }.reversed()
        guard !ahead.isEmpty else { return }
        let n = min(abs(by), ahead.count)
        let keyed = Array(ahead.prefix(n)).first { fixKeyAt(clip, $0) != nil }
        fixSeek(clip, to: keyed ?? ahead[n - 1])
    }

    /// Where the work's got to, as four steps: the body found in 3D, the racket found by the AI, what's
    /// set by hand, and worked in (Finish).
    private func fixSteps(_ clip: Clip) -> some View {
        let body = clip.motion?.motion != nil, racket = !clip.racketSeen.isEmpty
        let set = clip.racketKeys.count + fixHeadDrafts.count + fixBodyTimes(clip).count
        let waiting = fixWaiting(clip), waiting3D = fix3DWaiting(clip), keys2D = fix2DKeys(clip).count
        func step(_ n: Int, _ name: String, done: Bool, note: String = "", warn: Bool = false, help: String) -> some View {
            HStack(spacing: 3) {
                Image(systemName: done ? "checkmark.circle.fill" : warn ? "exclamationmark.circle.fill" : "\(n).circle")
                    .foregroundStyle(warn ? .orange : done ? Theme.accent : Theme.secondary)
                Text(name + note).lineLimit(1)
            }
            .font(.caption2.weight(.semibold))
            .help(help)
        }
        return HStack(spacing: 6) {
            step(1, "Body", done: body, help: "The body found in 3D (Find 3D).")
            Image(systemName: "chevron.right").font(.system(size: 7)).foregroundStyle(Theme.secondary)
            step(2, "Racket by AI", done: racket, help: "The racket found in the video by the AI (Find racket).")
            Image(systemName: "chevron.right").font(.system(size: 7)).foregroundStyle(Theme.secondary)
            Button { fixFinish2D(clip) } label: { step(3, "2D", done: keys2D > 0 && waiting == 0, note: keys2D > 0 ? " \(keys2D)" : "", warn: waiting > 0,
                                                       help: "Your 2D keys (the racket drawn on the video), and Finish: the frames between them worked out on the video (⌘↩). Orange: some changed since. Repeat till it's right.") }
                .buttonStyle(.plain)
                .disabled(keys2D == 0)
            Image(systemName: "chevron.right").font(.system(size: 7)).foregroundStyle(Theme.secondary)
            Button { fixMake3D(clip) } label: { step(4, "3D", done: waiting3D == 0 && set > 0, note: waiting3D > 0 ? " \(waiting3D)" : "", warn: waiting3D > 0,
                                                     help: "Make 3D: the racket in 3D from your 2D keys, with the body as set (the 2D keys stay as drawn). Orange: changed since it was made.") }
                .buttonStyle(.plain)
                .disabled(set == 0)
        }
        .padding(.vertical, 4)
    }


    /// The frames with joints set by hand (any layer that's on, not the hands' own stretches).
    private func fixBodyTimes(_ clip: Clip) -> [Double] {
        var seen: [Double] = []
        for layer in clip.userLayers where layer.on {
            for span in layer.spans where span.ownEnds {
                for t in span.times where !seen.contains(where: { abs($0 - t) < 0.017 }) { seen.append(t) }
            }
        }
        return seen.sorted()
    }

    /// The body as it's set now counted as worked into the racket's path.
    private func fixBodyWorkedIn(_ clip: Clip) {
        clip.fixBodyDone = fixBodyTimes(clip)
        fixBodyStamp = clip.userLayers.hashValue
    }

    /// The 2D keys (the racket drawn on the video), as drawn.
    private func fix2DKeys(_ clip: Clip) -> [(time: Double, rig: RacketRig2D)] {
        clip.racketDrafts.compactMap { if case let .rig(r, _) = $0.value { return ($0.key, r) } else { return nil } }.sorted { $0.time < $1.time }
    }

    /// How many 2D keys changed (or came, or went) since `done`.
    private func fixChanged(_ clip: Clip, since done: [Double: RigDraft]) -> Int {
        Set(clip.racketDrafts.keys).union(done.keys).filter { clip.racketDrafts[$0] != done[$0] }.count
    }

    /// How many frames of body marks changed since `done`.
    private func fixBodyChanged(_ clip: Clip, since done: [Double: [String: SIMD2<Float>]]) -> Int {
        Set(clip.bodyDrafts.keys).union(done.keys).filter { clip.bodyDrafts[$0] != done[$0] }.count
    }

    /// Waiting for Finish (the 2D pass): the 2D keys (racket and body) changed since it was last done.
    private func fixWaiting(_ clip: Clip) -> Int { fixChanged(clip, since: clip.fix2DDone) + fixBodyChanged(clip, since: clip.fix2DBodyDone) }

    /// Waiting for Make 3D: the 2D keys changed since the 3D was last made, and the body if it's changed
    /// (counted once).
    private func fix3DWaiting(_ clip: Clip) -> Int {
        fixChanged(clip, since: clip.fix3DDone) + fixBodyChanged(clip, since: clip.fix3DBodyDone) + (clip.userLayers.hashValue != fixBodyStamp ? 1 : 0)
    }

    /// The racket on the picture between the 2D keys, as last worked out (Finish), at the frame nearest `t`.
    private func fixInBetweenAt(_ clip: Clip, _ t: Double) -> RacketRig2D? {
        guard !fixInBetween.isEmpty else { return nil }
        let half = halfFrame(clip)
        return fixInBetween.first { abs($0.key - t) < half }?.value
    }

    /// Finish, the 2D pass: the racket on the picture worked out at every frame between the 2D keys (a
    /// smooth curve through them, or what was detected bent through them, stretch by stretch). The keys
    /// stay just as drawn; nothing in 3D changes; the stage stays on the video.
    private func fixFinish2D(_ clip: Clip) {
        fixFinishRacket(clip, quiet: true)
        fixFinishBody(clip, quiet: true)
        let keys = fix2DKeys(clip).count, frames = clip.bodyDrafts.count
        say2D("Finished in 2D: the frames between your \(keys) racket key\(keys == 1 ? "" : "s") and \(frames) body key\(frames == 1 ? "" : "s") worked out, the keys as you drew them. Make 3D when it's right.")
    }

    /// Finish for the body alone: its joints worked out between your marks on the video.
    private func fixFinishBody(_ clip: Clip, quiet: Bool = false) {
        fixBodyBetween = fixWorkBodyBetween(clip)
        clip.fix2DBodyDone = clip.bodyDrafts
        fixPlayStamp = ""
        fixPreparePlayback(clip)
        let joints = Set(clip.bodyDrafts.values.flatMap(\.keys)).count
        Self.fixLog.notice("Finish body (2D): \(clip.bodyDrafts.count) frames marked, \(fixBodyBetween.count) frames worked out between them")
        if !quiet {
            say2D(clip.bodyDrafts.count < 2 ? "Body finished: mark joints at two frames or more to work out the frames between."
                                           : "Body finished in 2D: \(fixBodyBetween.count) frames between your marks at \(clip.bodyDrafts.count) frames (\(joints) joint\(joints == 1 ? "" : "s")), the marks as you put them.")
        }
    }

    /// Finish for the racket alone: the racket on the picture worked out between your 2D keys.
    private func fixFinishRacket(_ clip: Clip, quiet: Bool = false) {
        let keys = fix2DKeys(clip)
        let follow = Set(clip.racket2DFollow)
        var fit: PictureFit?
        for draft in clip.racketDrafts.values { if case let .rig(_, f) = draft { fit = f; break } }
        var cache: [Double: RacketRig2D] = [:]
        let base = { (u: Double) -> RacketRig2D? in
            guard let fit else { return nil }
            let t = travel(clip, at: u)
            return fixRigBase(clip, at: u, fit: fit, shift: SIMD3(t.x, t.y, t.z))?.rig
        }
        if let first = keys.first?.time, let last = keys.last?.time {
            for t in fixTimes(clip) where t >= first && t <= last {
                if let r = RacketRig2D.between(keys, follow: follow, at: t, base: base) { cache[t] = r }
            }
        }
        fixInBetween = cache
        clip.fix2DDone = clip.racketDrafts
        fixPlayStamp = ""
        fixPreparePlayback(clip)
        Self.fixLog.notice("Finish racket (2D): \(keys.count) keys, \(cache.count) frames worked out between them")
        if !quiet { say2D(keys.count < 2 ? "Finished: \(keys.count) 2D key\(keys.count == 1 ? "" : "s") — two or more to work out the frames between."
                             : "Racket finished in 2D: \(cache.count) frames between your \(keys.count) keys, the keys as you drew them. Step through to check; Make 3D when it's right.") }
    }

    /// Make 3D's body: at each frame with joints marked on the video, the 3D body turned so each lands on
    /// its mark: from the body out (head, shoulders, elbows, wrists, knees, ankles), each by swinging the
    /// part before it, bones kept their length, each joint kept at its distance from the camera (moved
    /// only across the picture), a few times over. Then the constraints: an elbow or knee that would bend
    /// the other way than it did is left as it was; a foot that's planted (barely moving in the tracking)
    /// and not marked stays where it was. The turns go into Make 3D's layer, on top of yours. Then how far
    /// each frame's joints land from their marks (`fix3DBodyError`).
    private func fixSolveBody(_ clip: Clip) -> (frames: Int, flipped: [Double], hips: Int) {
        clip.fix3DBodyError = [:]
        guard fixing != nil, !clip.bodyDrafts.isEmpty else { return (0, [], 0) }
        let still = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        var made: [String: [TurnKey]] = [:]
        var frames = 0, flipped: [Double] = [], hips = 0
        // (Your marked frames, and the frames between them as Finish body worked them out on the video:
        // the 3D follows your corrections frame by frame, not only at your marks.)
        let half = halfFrame(clip)
        var frameMarks = clip.bodyDrafts
        for (u, between) in fixBodyBetween where !frameMarks.keys.contains(where: { abs($0 - u) < half }) { frameMarks[u] = between }
        for (u, marks) in frameMarks.sorted(by: { $0.key < $1.key }) {
            let before = clip.edits(at: u)
            guard let solved = fixBodyFrame(clip, at: u, marks: marks, before: before) else { continue }
            let e = solved.edits
            if solved.flipped { flipped.append(u) }
            if marks[BodyJoint.leftHip.rawValue] != nil || marks[BodyJoint.rightHip.rawValue] != nil { hips += 1 }
            for (name, total) in e where total != before[name] {
                made[name, default: []].append(TurnKey(time: u, turn: simd_normalize((before[name] ?? still).inverse * total)))
            }
            clip.fix3DBodyError[u] = solved.worst
            frames += 1
        }
        if !made.isEmpty {
            let span = JointSpan(start: clip.trimStart, end: max(clip.trimStart + 0.01, clip.end), fade: 0.25, joints: made, ownEnds: true)
            clip.layers.append(EditLayer(name: Clip.madeLayer, spans: [span]))
        }
        Self.fixLog.notice("Make 3D body: \(frames) frames on their marks, worst \(clip.fix3DBodyError.values.max() ?? 0, format: .fixed(precision: 1)) px, \(flipped.count) bends kept, \(hips) with hips not moved")
        return (frames, flipped, hips)
    }

    /// One frame of Make 3D's body: the body's edits (`before`, and on them) turned so each joint marked
    /// lands on its mark, the constraints kept (bends, planted feet); whether a bend was kept, and how far
    /// the marked joints land from their marks (pixels).
    private func fixBodyFrame(_ clip: Clip, at u: Double, marks: [String: SIMD2<Float>], before: JointEdits) -> (edits: JointEdits, flipped: Bool, worst: Float)? {
        guard let index = fixing, let character = BodyCharacter.mannequin, let pose = pose(clip, at: u), let raw = fixRawFit(clip, at: u) else { return nil }
        let side = grips[index], hold = clip.hold
        let chains = [("LeftArm", "LeftForeArm", "LeftHand"), ("RightArm", "RightForeArm", "RightHand"),
                      ("LeftUpLeg", "LeftLeg", "LeftFoot"), ("RightUpLeg", "RightLeg", "RightFoot")]
        let v = travel(clip, at: u), by = SIMD3<Float>(Float(v.x), Float(v.y), Float(v.z))
        var e = before, flipped = false
        let order = Self.markable.filter { marks[$0.joint.rawValue] != nil && $0.joint != .leftHip && $0.joint != .rightHip }
        // Each joint moved only as far as you moved its dot from where the AI saw it on the picture: a dot
        // left where the AI put it leaves the joint where the 3D has it. (Not to the mark through the 3D's
        // camera, which misses by a hand's width or more: every joint was dragged by the camera's error,
        // the posture bent though you'd hardly moved a thing.) Where the AI saw nothing: to the mark.
        let seen = fixSeenBody(clip, u)
        var targets: [String: SIMD3<Float>] = [:], moves: [String: SIMD2<Float>] = [:]
        for m in order {
            let name = m.joint.rawValue
            guard let mark = marks[name], let at = character.place(of: m.skeleton, pose, grip: side, hold: hold, edits: before) else { continue }
            let local = PictureFit(raw, at: SIMD3<Double>(at + by))
            let move = seen[name].map { mark - $0 } ?? (mark - local.point(at + by))
            moves[name] = move
            targets[name] = simd_length(move) < 1.5 ? at : at + local.lifted(move)
        }
        for _ in 0..<3 {
            for m in order {
                guard let target = targets[m.joint.rawValue] else { continue }
                e = character.swing(m.skeleton, to: target, pose, grip: side, hold: hold, edits: e) ?? e
            }
        }
        // An elbow or knee bent the other way than it was: left as it was.
        for (top, middle, end) in chains {
            func bend(_ edits: JointEdits) -> SIMD3<Float>? {
                guard let a = character.place(of: top, pose, grip: side, hold: hold, edits: edits),
                      let b = character.place(of: middle, pose, grip: side, hold: hold, edits: edits),
                      let c = character.place(of: end, pose, grip: side, hold: hold, edits: edits) else { return nil }
                return simd_cross(b - a, c - b)
            }
            if let was = bend(before), let now = bend(e), simd_length(was) > 0.01, simd_dot(was, now) < 0 {
                e[top] = before[top]; e[middle] = before[middle]
                flipped = true
            }
        }
        // A planted foot, not marked: where it was.
        for (ankle, foot) in [(BodyJoint.leftAnkle, "LeftFoot"), (BodyJoint.rightAnkle, "RightFoot")] where marks[ankle.rawValue] == nil {
            guard let a = pose.joints[ankle], let b = self.pose(clip, at: u + 1.0 / 30)?.joints[ankle] else { continue }
            let speed = simd_distance(SIMD3<Float>(Float(a.x), Float(a.y), Float(a.z)), SIMD3<Float>(Float(b.x), Float(b.y), Float(b.z))) * 30
            guard speed < 0.25, let was = character.place(of: foot, pose, grip: side, hold: hold, edits: before),
                  let now = character.place(of: foot, pose, grip: side, hold: hold, edits: e), simd_distance(was, now) > 0.005 else { continue }
            e = character.moveJoint(foot, to: was, pose, grip: side, hold: hold, edits: e) ?? e
        }
        // How far the joints moved on the picture from how far you moved their dots.
        var worst: Float = 0
        for m in order {
            guard let move = moves[m.joint.rawValue], let was = character.place(of: m.skeleton, pose, grip: side, hold: hold, edits: before),
                  let at = character.place(of: m.skeleton, pose, grip: side, hold: hold, edits: e) else { continue }
            let a = raw(SIMD3<Double>(was + by)), b = raw(SIMD3<Double>(at + by))
            worst = max(worst, simd_distance(SIMD2(Float(b.x - a.x), Float(b.y - a.y)), move))
        }
        return (e, flipped, worst)
    }

    /// Make 3D's arm: at each 2D key made a racket key (`times`), the gripping arm turned so the hand
    /// holds the handle where it was drawn (`handToRacket`), the racket's own move off the hand taken back
    /// by as much; what the arm can't reach stays as a gap. A joint of that arm set by hand at that frame
    /// is yours: the arm's left as it is there. The turns go into Make 3D's own layer, on top of yours. Then
    /// how far the 3D lands from each 2D key (`fix3DError`).
    private func fixBringHands(_ clip: Clip, _ times: [Double]) -> (moved: Int, yours: [Double]) {
        clip.fix3DError = [:]
        guard let index = fixing, let character = BodyCharacter.mannequin, let side = grips[index] else { return (0, []) }
        let half = halfFrame(clip), hold = clip.hold
        let p = side == .left ? "Left" : "Right"
        let arm = [p + "Arm", p + "ForeArm", p + "Hand"]
        let still = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        var keys = clip.racketKeys
        var made: [String: [TurnKey]] = [:]
        var moved = 0, yours: [Double] = []
        for u in times.sorted() {
            guard let k = keys.firstIndex(where: { abs($0.time - u) < half }), let pose = pose(clip, at: u) else { continue }
            let key = keys[k]
            let placed = RacketPlacement(turn: key.quaternion, size: key.size, lift: key.offset)
            // (An arm joint you set here: yours, left as it is.)
            let setByHand = clip.userLayers.contains { layer in
                arm.contains { name in
                    (layer.joints[name]?.contains { abs($0.time - u) < half } ?? false)
                        || layer.spans.contains { $0.joints[name]?.contains { abs($0.time - u) < half } ?? false }
                }
            }
            // (The racket hand's wrist or elbow marked on the video here: the body's put there, kept.)
            let wrist: BodyJoint = side == .left ? .leftWrist : .rightWrist, elbow: BodyJoint = side == .left ? .leftElbow : .rightElbow
            let marked = clip.bodyDrafts.first { abs($0.key - u) < half }.map { $0.value[wrist.rawValue] != nil || $0.value[elbow.rawValue] != nil } ?? false
            // (Yours: the arm stays, the racket put in its hand.)
            if setByHand || marked {
                yours.append(u)
                if simd_length(key.offset) > 0.002 { keys[k] = RacketKey(time: key.time, turn: key.quaternion, size: key.size, lift: .zero) }
                continue
            }
            let edits = clip.edits(at: u)
            guard let (reached, held) = character.handToRacket(pose, side: side, hold: hold, placed: placed, edits: edits) else { continue }
            for name in arm {
                guard let total = reached[name] else { continue }
                // (On top of yours: what's needed beyond them.)
                let delta = simd_normalize((edits[name] ?? still).inverse * total)
                made[name, default: []].append(TurnKey(time: u, turn: delta))
            }
            keys[k] = RacketKey(time: key.time, turn: held.turn, size: held.size, lift: held.lift)
            moved += 1
        }
        if !made.isEmpty {
            let span = JointSpan(start: clip.trimStart, end: max(clip.trimStart + 0.01, clip.end), fade: 0.25, joints: made, ownEnds: true)
            clip.layers.append(EditLayer(name: Clip.madeLayer, spans: [span]))
        }
        if keys != clip.racketKeys { clip.racketKeys = keys }
        // How far the 3D lands from each 2D key, on the picture; and the hand's gap from the handle.
        for u in times {
            guard case let .rig(drawn, fit)? = fixHeadDraft(clip, at: u) else { continue }
            let t = travel(clip, at: u)
            guard let made = fixRigBase(clip, at: u, fit: fit, shift: SIMD3(t.x, t.y, t.z))?.rig else { continue }
            let pixels = [simd_distance(made.grip, drawn.grip), simd_distance(made.top, drawn.top), simd_distance(made.bottom, drawn.bottom)].max() ?? 0
            let gap = clip.racketKeys.first { abs($0.time - u) < half }.map { simd_length($0.offset) } ?? 0
            clip.fix3DError[u] = (pixels, gap)
        }
        Self.fixLog.notice("Make 3D: hand onto the handle at \(moved) keys, \(yours.count) left as set; worst \(clip.fix3DError.values.map(\.pixels).max() ?? 0, format: .fixed(precision: 1)) px")
        return (moved, yours)
    }

    /// The body on the picture at every frame between its marks, joint by joint: where the AI saw it,
    /// moved as the marks either side move it (eased from one to the next); straight between the marks
    /// where the AI saw nothing.
    private func fixWorkBodyBetween(_ clip: Clip) -> [Double: [String: SIMD2<Float>]] {
        var out: [Double: [String: SIMD2<Float>]] = [:]
        let times = fixTimes(clip), half = halfFrame(clip)
        for m in Self.markable {
            let name = m.joint.rawValue
            let keys = clip.bodyDrafts.compactMap { k, v in v[name].map { (time: k, at: $0) } }.sorted { $0.time < $1.time }
            guard keys.count >= 2 else { continue }
            for (a, b) in zip(keys, keys.dropFirst()) {
                let seenA = fixSeenBody(clip, a.time)[name], seenB = fixSeenBody(clip, b.time)[name]
                for t in times where t > a.time + half && t < b.time - half {
                    let s = Float((t - a.time) / (b.time - a.time)), w = s * s * (3 - 2 * s)
                    let q: SIMD2<Float>
                    if let here = fixSeenBody(clip, t)[name], let seenA, let seenB {
                        q = here + (a.at - seenA) * (1 - w) + (b.at - seenB) * w
                    } else {
                        q = a.at + (b.at - a.at) * s
                    }
                    out[t, default: [:]][name] = q
                }
            }
        }
        return out
    }

    private func say2D(_ text: String) {
        findNote = text
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(8))
            if findNote == text { findNote = nil }
        }
    }

    /// Make 3D (for now: each 2D key turned into a racket key in the hand, then the racket worked out
    /// again with the body as set). The 2D keys aren't touched; a key you set in 3D at a frame is kept, not
    /// replaced. (To come: the body and hands solved to the racket, with how far the 3D lands from each 2D
    /// key.)
    /// Detected's Finish racket, Finish body and Make 3D: each Finish works the frames between its own 2D
    /// keys out on the video (the keys as drawn); Make 3D makes the 3D from both.
    private func fixFinishRow(_ clip: Clip) -> some View {
        let racketWaiting = fixChanged(clip, since: clip.fix2DDone), bodyWaiting = fixBodyChanged(clip, since: clip.fix2DBodyDone)
        let waiting3D = fix3DWaiting(clip)
        // (On one line where the panel's wide enough, else Make 3D under the two Finish buttons: never
        // wider than the panel.)
        @ViewBuilder func finishes() -> some View {
            Button { fixFinishRacket(clip) } label: {
                Label(racketWaiting == 0 ? "Racket finished" : "Finish racket \(racketWaiting)", systemImage: "tennis.racket")
            }
            .buttonStyle(ChipStyle(active: racketWaiting > 0))
            .fixedSize()
            .disabled(fix2DKeys(clip).isEmpty)
            .keyboardShortcut(.return, modifiers: [.command])
            .help("Finish racket (⌘↩), in 2D: the racket worked out on the video at the frames between your racket keys. Your keys stay just as drawn; nothing in 3D changes.")
            Button { fixFinishBody(clip) } label: {
                Label(bodyWaiting == 0 ? "Body finished" : "Finish body \(bodyWaiting)", systemImage: "figure.stand")
            }
            .buttonStyle(ChipStyle(active: bodyWaiting > 0))
            .fixedSize()
            .disabled(clip.bodyDrafts.isEmpty)
            .keyboardShortcut(.return, modifiers: [.command, .option])
            .help("Finish body (⌥⌘↩), in 2D: the joints worked out on the video at the frames between your body marks. Your marks stay just as put; nothing in 3D changes.")
        }
        @ViewBuilder func make() -> some View {
            let bodyWaiting3D = fixBodyChanged(clip, since: clip.fix3DBodyDone) + (clip.userLayers.hashValue != fixBodyStamp ? 1 : 0)
            Button { fixMake3DBody(clip) } label: { Label(bodyWaiting3D == 0 && (fixBodyOnly || waiting3D == 0) ? "3D body made" : "Make 3D body", systemImage: "figure.stand") }
                .buttonStyle(ChipStyle(active: bodyWaiting3D > 0))
                .fixedSize()
                .disabled(clip.bodyDrafts.isEmpty && clip.userLayers.hashValue == fixBodyStamp)
                .keyboardShortcut(.return, modifiers: [.command, .shift, .option])
                .help("Make 3D body (⌥⇧⌘↩): the 3D mannequin alone, from your body marks (Finish body first if it's waiting), no racket. Each joint moves only as far as you moved its dot; the rest is as the AI had it. Then Make 3D + racket puts the racket in its hand.")
            Button { fixMake3D(clip) } label: { Label(waiting3D == 0 && !fixBodyOnly ? "3D + racket made" : "Make 3D + racket", systemImage: "tennis.racket") }
                .buttonStyle(ChipStyle(active: waiting3D > 0 || fixBodyOnly))
                .fixedSize()
                .disabled(fix2DKeys(clip).isEmpty && clip.bodyDrafts.isEmpty && clip.userLayers.hashValue == fixBodyStamp)
                .keyboardShortcut(.return, modifiers: [.command, .shift])
                .help("Make 3D + racket (⇧⌘↩): the 3D body from your marks as Make 3D body makes it, then the racket from your 2D racket keys put in its hand (the body moved no more than a touch to hold it). Finishes the body and racket on the video first if they're waiting. Your 2D keys stay as drawn, and what you set in 3D yourself is kept.")
            if fixWorking { ProgressView().controlSize(.mini) }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { finishes(); make() }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) { finishes() }
                HStack(spacing: 6) { make() }
            }
        }
    }

    /// Whether Finish or Make 3D left anything worked out.
    private func fixHasMade(_ clip: Clip) -> Bool {
        clip.layers.contains { $0.name == Clip.madeLayer } || !clip.racketVideoKeys.isEmpty || (clip.showsFoundRacket && !clip.foundRacket.isEmpty) || !fixInBetween.isEmpty || !fixBodyBetween.isEmpty
            || !clip.fix2DDone.isEmpty || !clip.fix2DBodyDone.isEmpty
    }

    /// Clear results: Make 3D's layer and the racket keys it made from 2D keys gone (the body as the AI
    /// found it, the racket as detected), and Finish's in-betweens. Your 2D keys, and your own 3D keys
    /// and layers, kept.
    private func fixClearMade(_ clip: Clip) {
        let half = halfFrame(clip)
        if clip.layers.contains(where: { $0.name == Clip.madeLayer }) {
            let chosen = clip.layers.indices.contains(clip.layer) ? clip.layers[clip.layer].id : nil
            clip.layers.removeAll { $0.name == Clip.madeLayer }
            clip.layer = chosen.flatMap { id in clip.layers.firstIndex { $0.id == id } } ?? 0
        }
        let made = clip.racketVideoKeys
        if !made.isEmpty {
            clip.racketKeys.removeAll { key in made.contains { abs($0 - key.time) < half } }
            clip.racketSmoothFrom.removeAll { t in made.contains { abs($0 - t) < half } }
            clip.racketVideoKeys = []
        }
        clip.fix2DDone = [:]; clip.fix3DDone = [:]; clip.fix2DBodyDone = [:]; clip.fix3DBodyDone = [:]
        clip.fix3DError = [:]; clip.fix3DBodyError = [:]
        fixInBetween = [:]; fixBodyBetween = [:]
        fixPlayStamp = ""
        // (The racket taken away: the 3D's body as the AI found it with your own edits, the other hand not
        // reaching for a racket; on the video only your 2D keys. Make 3D brings it back.)
        clip.showsFoundRacket = false
        if !clip.racketSeen.isEmpty { resolveRacket() } else { fixRetrail() }
        Self.fixLog.notice("Clear results: Make 3D's layer and \(made.count) racket keys made from 2D gone; 2D keys kept")
        say2D("Cleared what was worked out: the racket taken away, the body as the AI found it (with your own edits). Your 2D keys stay; Make 3D brings the racket back.")
    }

    /// The racket's 3D movement from the racket on the video (your 2D keys and the frames Finish racket
    /// worked out between them) alone, the body left out: through the video's lens.
    private func fixMakeRacketPath(_ clip: Clip) {
        if fixChanged(clip, since: clip.fix2DDone) > 0 { fixFinishRacket(clip, quiet: true) }
        guard let size = clip.engine.player?.currentItem?.presentationSize, size.width > 0 else { return }
        let half = halfFrame(clip)
        let keys = fix2DKeys(clip)
        var drawn: [(time: Double, rig: RacketRig2D, key: Bool)] = keys.map { ($0.time, $0.rig, true) }
        for (t, r) in fixInBetween where !keys.contains(where: { abs($0.time - t) < half }) { drawn.append((t, r, false)) }
        guard drawn.count >= 2 else { say2D("Draw the racket at two frames or more on the video first."); return }
        var mm = 26.0, from = "the usual phone lens (the video doesn't say)"
        if let url = clip.url {
            if let said = FixLens.mm35[url] ?? nil { mm = said; from = "the video's own lens" }
            else if let camera = FixLens.cameras[url] ?? nil {
                mm = camera.focal / (Double(size.width * size.width + size.height * size.height)).squareRoot() * 43.27
                from = "the lens that best fits the body"
            }
        }
        // (The way out of the body at the hand, from the AI's body: chest to the racket hand, as the
        // camera sees it. Only to tell which way the head points; the racket isn't put on the body.)
        let hand: BodyJoint = grips[fixing ?? 0] == .left ? .leftWrist : .rightWrist
        let outward = { (t: Double) -> SIMD3<Double>? in
            guard let pose = pose(clip, at: t), let raw = fixRawFit(clip, at: t),
                  let w = pose.joints[hand], let chest = pose.joints[.centerShoulder] else { return nil }
            let fit = PictureFit(raw)
            guard fit.usable else { return nil }
            let d = SIMD3<Float>(Float(w.x - chest.x), Float(w.y - chest.y), Float(w.z - chest.z))
            let way = fit.way(d), m = Float(fit.perMetre)
            return SIMD3(Double(way.x / m), Double(way.y / m), Double(simd_dot(d, fit.depth)))
        }
        var stage = clip.url.flatMap { FixLens.cameras[$0] ?? nil }
        // (No camera fitted to the body: one made from how the body shows in the picture mid-swing, its
        // ways across and up the picture, the lens chosen, the body as far off as its size there says.)
        if stage == nil, let mid = drawn.map(\.time).sorted().dropFirst(drawn.count / 2).first,
           let raw = fixRawFit(clip, at: mid), let pose = pose(clip, at: mid), let w = pose.joints[hand] {
            let fit = PictureFit(raw)
            let focal = PictureCamera.focal(mm35: mm, size: size), centre = SIMD2(Double(size.width) / 2, -Double(size.height) / 2)
            let x = simd_normalize(fit.rx), y0 = fit.ry - x * simd_dot(fit.ry, x)
            if fit.usable, simd_length(y0) > 1e-9 {
                let y = simd_normalize(y0), z = simd_cross(x, y)
                let turn = simd_double3x3(rows: [x, y, z])
                let v = travel(clip, at: mid)
                let at = SIMD3(Double(w.x) + v.x, Double(w.y) + v.y, Double(w.z) + v.z)
                let q = fit(at), depth = focal / fit.perMetre
                let c = SIMD3((q.x - centre.x) / focal, (q.y - centre.y) / focal, -1) * depth
                stage = PictureCamera(focal: focal, centre: centre, turn: turn, place: c - turn * at)
            }
        }
        // (Without the body's camera: held round where the racket hand is, on average.)
        var anchor: SIMD3<Double>?
        if stage == nil {
            let hands = drawn.compactMap { d -> SIMD3<Double>? in
                guard let pose = pose(clip, at: d.time), let w = pose.joints[hand] else { return nil }
                let v = travel(clip, at: d.time)
                return SIMD3(Double(w.x) + v.x, Double(w.y) + v.y, Double(w.z) + v.z)
            }
            if !hands.isEmpty { anchor = hands.reduce(.zero, +) / Double(hands.count) }
        }
        fixFreeSet = fixFreeSet.filter { set in clip.racketDrafts.keys.contains { abs($0 - set.key) < 1e-4 } }
        guard let path = RacketPath3D.make(drawn, outward: outward, size: size, mm35: mm, lensFrom: from, stage: stage, anchor: anchor, fixed: fixFreeSet) else { say2D("The racket couldn't be worked out in 3D from these drawings."); return }
        fixRacketPath = path
        let worst = path.poses.max { $0.miss < $1.miss }
        Self.fixLog.notice("Racket alone 3D: \(path.poses.count) frames, \(mm, format: .fixed(precision: 0)) mm, mean miss \(path.meanMiss, format: .fixed(precision: 1)) px")
        say2D(String(format: "The racket alone in 3D at %d frames, through a %.0f mm lens (%@): it lands %.1f px from your drawings on average (most %.1f px at %.2f s).",
                     path.poses.count, mm, from, path.meanMiss, worst?.miss ?? 0, worst?.time ?? 0))
    }

    /// The racket's own 3D pose at `t` (the one being dragged, else the path's), the stage's space.
    private func fixFreePose(_ clip: Clip, _ t: Double) -> RacketPath3D.Pose? {
        if let p = fixFreePreview, abs(p.time - t) < halfFrame(clip) { return p }
        return fixRacketPath?.pose(at: t, half: halfFrame(clip))
    }

    /// That pose in the figure's own space (the stage's less where the body had travelled).
    private func fixFreeAt(_ clip: Clip, _ t: Double) -> FreeRacket? {
        guard let p = fixFreePose(clip, t) else { return nil }
        let v = travel(clip, at: t), by = SIMD3<Double>(v.x, v.y, v.z)
        func f(_ d: SIMD3<Double>) -> SIMD3<Float> { SIMD3(Float(d.x), Float(d.y), Float(d.z)) }
        return FreeRacket(butt: f(p.butt - by), along: f(p.along), face: f(p.face))
    }

    /// The handle on the racket's own movement: the arrows and dot slide it, the arcs turn it about where
    /// it's held (its own axes: across, along, the strings' way). Let go: set there (`fixFreeSet`).
    private func fixFreeGizmo(_ clip: Clip) -> StageGizmo? {
        let t = fixTime(clip)
        guard let p = fixFreePose(clip, t) else { return nil }
        let v = travel(clip, at: t), by = SIMD3<Double>(v.x, v.y, v.z)
        func f(_ d: SIMD3<Double>) -> SIMD3<Float> { SIMD3(Float(d.x), Float(d.y), Float(d.z)) }
        return StageGizmo(origin: f(p.grip - by), axes: [f(p.across), f(p.along), f(p.face)], moves: true, turns: true, scales: .none,
                          size: CGFloat(gizmoSize)) { change, ended in
            let start = fixFreeStart ?? p
            fixFreeStart = ended ? nil : start
            var moved = start
            switch change {
            case .move(let d):
                moved.grip = start.grip + SIMD3(Double(d.x), Double(d.y), Double(d.z))
            case .turn(let axis, let angle):
                let a = SIMD3(Double(axis.x), Double(axis.y), Double(axis.z))
                guard simd_length(a) > 1e-9 else { return }
                let q = simd_quatd(angle: Double(angle), axis: simd_normalize(a))
                moved.along = simd_normalize(q.act(start.along))
                let x = q.act(start.across)
                moved.across = simd_normalize(x - moved.along * simd_dot(x, moved.along))
            case .scale:
                return
            }
            fixFreePreview = ended ? nil : moved
            if ended { fixFreeEdit(clip, moved) }
        }
    }

    /// A frame of the racket's own movement set in 3D: kept as set, drawn on the video there as the
    /// camera shows it (that frame's 2D key, replacing the one drawn), the frames round it worked out again.
    private func fixFreeEdit(_ clip: Clip, _ pose: RacketPath3D.Pose) {
        guard let path = fixRacketPath else { return }
        let half = halfFrame(clip), t = pose.time
        var set = pose
        set.lean = 0
        let cam = path.camera
        func f(_ d: SIMD3<Double>) -> SIMD3<Float> { SIMD3(Float(d.x), Float(d.y), Float(d.z)) }
        guard let grip = cam.project(pose.grip) else { return }
        let fit = PictureFit({ cam.project($0) ?? .zero }, at: pose.head)
        let rig = RacketRig2D.head(grip: SIMD2(Float(grip.x), Float(grip.y)), centre: f(pose.head), along: f(pose.along), face: f(pose.face), size: 1, fit: fit)
        set.lean = rig.lean
        for k in clip.racketDrafts.keys where abs(k - t) < half && k != t { clip.racketDrafts[k] = nil }
        clip.racketDrafts[t] = .rig(rig, fit)
        fixFreeSet = fixFreeSet.filter { abs($0.key - t) >= half }
        fixFreeSet[t] = set
        fixMakeRacketPath(clip)
        say2D(String(format: "Racket set in 3D at %.2f s, and drawn there on the video; the frames round it worked out again.", t))
    }

    /// The racket alone in 3D: made from the video's racket, shown turning round with its path.
    @ViewBuilder private func fixRacketAlone(_ clip: Clip) -> some View {
        let waiting = fixRacketPath == nil || fixChanged(clip, since: clip.fix2DDone) > 0
        Text("The racket's 3D movement from your racket on the video alone, the body left out: its known size through the video's lens says how far it is and how it's turned, the swing kept smooth.")
            .font(.caption2).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        WrapLayout(spacing: 6) {
            Button { fixMakeRacketPath(clip) } label: { Label(waiting ? "Make racket 3D" : "Racket 3D made", systemImage: "tennis.racket") }
                .buttonStyle(ChipStyle(active: waiting))
                .disabled(clip.racketDrafts.isEmpty)
                .help("Make racket 3D: the racket's 3D movement from your 2D racket (Finish racket first if it's waiting), not attached to the body. Shown here, and with On the stage beside the body.")
            if fixRacketPath != nil {
                Toggle("On the stage", isOn: $fixRacketFree).toggleStyle(.button).buttonStyle(ChipStyle(active: fixRacketFree))
                    .help("Show the racket's own movement on the 3D stage beside the body, not held (the body as the AI had it). Its handle moves and turns it at the frame shown; let go and it's set there in 3D and drawn on the video.")
                Button { fixPathYaw = 0; fixPathPitch = 0 } label: { Text("Camera") }.buttonStyle(ChipStyle(active: fixPathYaw == 0 && fixPathPitch == 0))
                    .help("Look from where the camera was: it shows as on the video.")
                Button { fixPathYaw = .pi / 2; fixPathPitch = 0 } label: { Text("Side") }.buttonStyle(ChipStyle(active: fixPathYaw == .pi / 2 && fixPathPitch == 0))
                    .help("Look from the side: how far towards and away from the camera the racket goes.")
                Button { fixPathYaw = 0; fixPathPitch = .pi / 2 } label: { Text("Top") }.buttonStyle(ChipStyle(active: fixPathYaw == 0 && fixPathPitch == .pi / 2))
                    .help("Look from above.")
            }
        }
        if let path = fixRacketPath {
            fixRacketPathView(path, at: fixTime(clip), half: halfFrame(clip))
                .frame(height: 280)
            Text(String(format: "%.0f mm lens (%@) · %.1f px off your drawings on average · drag to turn", path.mm35, path.lensFrom, path.meanMiss))
                .font(.caption2).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The racket's path drawn in 3D, turned by `fixPathYaw`/`fixPathPitch` (and a drag): the head's
    /// path, the grip's, the racket now, and the camera (a small mark) where it is.
    private func fixRacketPathView(_ path: RacketPath3D, at t: Double, half: Double) -> some View {
        let yaw = fixPathYaw + Double(fixPathDrag.width) / 120, pitch = min(.pi / 2, max(-.pi / 2, fixPathPitch + Double(fixPathDrag.height) / 120))
        let points = path.poses.flatMap { [$0.grip, $0.head, $0.butt] }
        let middle = points.reduce(SIMD3<Double>.zero, +) / Double(max(1, points.count))
        let extent = max(0.5, points.map { simd_distance($0, middle) }.max() ?? 1)
        let now = path.pose(at: t, half: half)
        return Canvas { context, box in
            let scale = min(box.width, box.height) / 2 / CGFloat(extent * 1.25)
            func view(_ p: SIMD3<Double>) -> CGPoint {
                let d = p - middle
                let x1 = d.x * cos(yaw) - d.z * sin(yaw), z1 = d.x * sin(yaw) + d.z * cos(yaw)
                let y2 = d.y * cos(pitch) - z1 * sin(pitch)
                return CGPoint(x: box.width / 2 + CGFloat(x1) * scale, y: box.height / 2 - CGFloat(y2) * scale)
            }
            func line(_ ps: [SIMD3<Double>]) -> Path { var p = Path(); p.addLines(ps.map(view)); return p }
            context.fill(Path(roundedRect: CGRect(origin: .zero, size: box), cornerRadius: 8), with: .color(.black.opacity(0.35)))
            // The level ground's way: a line under the path.
            let low = points.map(\.y).min() ?? 0
            for k in -4...4 {
                let x = Double(k) * extent / 4
                context.stroke(line([middle + SIMD3(x, low - middle.y, -extent), middle + SIMD3(x, low - middle.y, extent)]), with: .color(.white.opacity(0.06)))
                context.stroke(line([middle + SIMD3(-extent, low - middle.y, x), middle + SIMD3(extent, low - middle.y, x)]), with: .color(.white.opacity(0.06)))
            }
            context.stroke(line(path.poses.map(\.head)), with: .color(Theme.accent.opacity(0.8)), lineWidth: 1.5)
            context.stroke(line(path.poses.map(\.grip)), with: .color(.white.opacity(0.45)), lineWidth: 1)
            // The camera's way (towards it), from the path's middle.
            let toCamera = simd_normalize(-middle) * extent * 0.9
            context.stroke(line([middle, middle + toCamera]), with: .color(.yellow.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            let eye = view(middle + toCamera)
            context.draw(Text("camera").font(.caption2).foregroundStyle(.yellow.opacity(0.8)), at: CGPoint(x: eye.x, y: eye.y - 8))
            if let p = now {
                let c = p.head
                let rim = (0...32).map { k -> SIMD3<Double> in
                    let a = Double(k) / 32 * 2 * .pi
                    return c + p.along * RacketPath3D.headAlong * cos(a) + p.across * RacketPath3D.headAcross * sin(a)
                }
                context.stroke(line([p.butt, c - p.along * RacketPath3D.headAlong]), with: .color(.white), lineWidth: 3)
                context.stroke(line(rim), with: .color(.white), lineWidth: 2)
                context.stroke(line([c, c + p.face * 0.15]), with: .color(Theme.accent), lineWidth: 2)
                context.draw(Text(String(format: "%.2f s · %.1f px off", p.time, p.miss)).font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.8)),
                             at: CGPoint(x: 8, y: 8), anchor: .topLeading)
            }
        }
        .gesture(DragGesture()
            .onChanged { fixPathDrag = $0.translation }
            .onEnded { d in
                fixPathYaw += Double(d.translation.width) / 120
                fixPathPitch = min(.pi / 2, max(-.pi / 2, fixPathPitch + Double(d.translation.height) / 120))
                fixPathDrag = .zero
            })
        .help("The racket alone in 3D: its head's path (red), the grip's (white), the racket now with the way its strings face, and the way to the camera (yellow). Drag to turn it round.")
    }

    /// Make 3D body: the 3D mannequin alone from your body marks (Finish body first if waiting), no
    /// racket: to see the body right before the racket's put in its hand (Make 3D + racket).
    private func fixMake3DBody(_ clip: Clip) {
        if fixBodyChanged(clip, since: clip.fix2DBodyDone) > 0, !clip.bodyDrafts.isEmpty { fixFinishBody(clip, quiet: true) }
        if clip.layers.contains(where: { $0.name == Clip.madeLayer }) {
            let chosen = clip.layers.indices.contains(clip.layer) ? clip.layers[clip.layer].id : nil
            clip.layers.removeAll { $0.name == Clip.madeLayer }
            clip.layer = chosen.flatMap { id in clip.layers.firstIndex { $0.id == id } } ?? 0
        }
        let body = fixSolveBody(clip)
        clip.fix3DBodyDone = clip.bodyDrafts
        fixBodyWorkedIn(clip)
        clip.showsFoundRacket = false
        fixBodyOnly = true
        var said = [body.frames > 0
            ? String(format: "Made the 3D body at %d frame%@: each joint moved as you moved its dot (within %.0f px), the rest as the AI had it", body.frames, body.frames == 1 ? "" : "s", clip.fix3DBodyError.values.max() ?? 0)
            : "No body marks yet: the 3D body is as the AI found it"]
        if !body.flipped.isEmpty { said.append("an elbow or knee would have bent the wrong way at " + body.flipped.map { String(format: "%.2f s", $0) }.joined(separator: ", ") + ": left as it was") }
        said.append("no racket yet: Make 3D + racket puts it in the hand")
        say2D(said.joined(separator: "; ") + ".")
        if fixHeadEditing { fixHeadEditing = false }
    }

    private func fixMake3D(_ clip: Clip) {
        fixBodyOnly = false
        // One go: the body and the racket finished on the video first where they're waiting (the frames
        // between your keys worked out), then the 3D from all of it.
        if fixBodyChanged(clip, since: clip.fix2DBodyDone) > 0, !clip.bodyDrafts.isEmpty { fixFinishBody(clip, quiet: true) }
        if fixChanged(clip, since: clip.fix2DDone) > 0, !fix2DKeys(clip).isEmpty { fixFinishRacket(clip, quiet: true) }
        let frames = fix2DKeys(clip).count, bodyChanged = clip.userLayers.hashValue != fixBodyStamp
        fixMissed = []
        fixKept3D = []
        // (Make 3D's own layer made again from nothing: worked out on the body as you set it.)
        if clip.layers.contains(where: { $0.name == Clip.madeLayer }) {
            let chosen = clip.layers.indices.contains(clip.layer) ? clip.layers[clip.layer].id : nil
            clip.layers.removeAll { $0.name == Clip.madeLayer }
            clip.layer = chosen.flatMap { id in clip.layers.firstIndex { $0.id == id } } ?? 0
        }
        clip.showsFoundRacket = true
        let body = fixSolveBody(clip)
        clip.fix3DBodyDone = clip.bodyDrafts
        fixApplyHeads(clip)
        let hands = fixBringHands(clip, Array(fixRigApplied.keys))
        let missed = fixMissed, kept = fixKept3D
        fixBodyWorkedIn(clip)
        clip.fix3DDone = clip.racketDrafts
        if !clip.racketSeen.isEmpty { resolveRacket() } else { fixRetrail() }
        Self.fixLog.notice("Make 3D: \(frames) 2D keys, \(missed.count) not placed, \(kept.count) 3D keys kept, body changed: \(bodyChanged)")
        var said = ["Made 3D from \(frames - missed.count - kept.count) of your \(frames) 2D keys (they stay as drawn)"]
        if !kept.isEmpty { said.append("your 3D key\(kept.count == 1 ? "" : "s") at " + kept.map { String(format: "%.2f s", $0) }.joined(separator: ", ") + " kept") }
        if !missed.isEmpty { said.append("\(missed.count) couldn't be placed in the hand (" + missed.map { String(format: "%.2f s", $0) }.joined(separator: ", ") + ")") }
        if body.frames > 0 { said.append(String(format: "the body moved as you moved its dots at %d frame%@ (within %.0f px), the rest as the AI had it", body.frames, body.frames == 1 ? "" : "s", clip.fix3DBodyError.values.max() ?? 0)) }
        if !body.flipped.isEmpty { said.append("an elbow or knee would have bent the wrong way at " + body.flipped.map { String(format: "%.2f s", $0) }.joined(separator: ", ") + ": left as it was") }
        if body.hips > 0 { said.append("hips marked but not moved yet") }
        if hands.moved > 0 { said.append("the hand brought onto the handle at \(hands.moved)") }
        if !hands.yours.isEmpty { said.append("arm left as you set it at " + hands.yours.map { String(format: "%.2f s", $0) }.joined(separator: ", ")) }
        let worst = clip.fix3DError.values.map(\.pixels).max() ?? 0
        if !clip.fix3DError.isEmpty { said.append(String(format: "the 3D lands within %.0f px of your keys", worst)) }
        if bodyChanged { said.append("with the body as set") }
        say2D(said.joined(separator: "; ") + ".")
        if fixHeadEditing { fixHeadEditing = false }
    }

    /// The rackets put right on the video taken: each a key just as drawn (hidden ones left out, those
    /// put back as detected), the keys and marks each changed at once, one step to undo.
    private func fixApplyHeads(_ clip: Clip) {
        guard !fixHeadDrafts.isEmpty else { return }
        let half = halfFrame(clip)
        var keys = clip.racketKeys, marks = clip.racketMarks
        var applied: [Double: RacketRig2D] = [:]
        for (u, draft) in fixHeadDrafts.sorted(by: { $0.key < $1.key }) {
            switch draft {
            case let .rig(rig, fit):
                // (A key you set in 3D here is yours: kept, not replaced.)
                if keys.contains(where: { abs($0.time - u) < half }) && !clip.racketVideoKeys.contains(where: { abs($0 - u) < half }) { fixKept3D.append(u); continue }
                guard let placed = fixRigPlacement(clip, rig, fit: fit, at: u) else { fixMissed.append(u); continue }
                keys.removeAll { abs($0.time - u) < half }
                keys.append(RacketKey(time: u, turn: placed.turn, size: placed.size, lift: placed.lift))
                applied[u] = rig
            case .hidden:
                keys.removeAll { abs($0.time - u) < half }
                marks.removeAll { abs($0.time - u) < half && !$0.kind.isBeside }
                marks.append(RacketMark(time: u, kind: .wrong))
            case .detected:
                keys.removeAll { abs($0.time - u) < half }
                marks.removeAll { abs($0.time - u) < half && !$0.kind.isBeside }
            }
        }
        keys.sort { $0.time < $1.time }
        marks.sort { $0.time < $1.time }
        if clip.racketMarks != marks { clip.racketMarks = marks }
        if clip.racketKeys != keys { clip.racketKeys = keys }
        // (Made on the video: marked so on the timeline.)
        var video = clip.racketVideoKeys.filter { t in !fixHeadDrafts.keys.contains { abs($0 - t) < half } }
        video += applied.keys
        video.sort()
        if clip.racketVideoKeys != video { clip.racketVideoKeys = video }
        // (The stretches between keys made from the video go as the 2D ones do.)
        let follow = clip.racket2DFollow
        var smooth = clip.racketSmoothFrom.filter { t in !applied.keys.contains { abs($0 - t) < half } }
        smooth += applied.keys.filter { t in !follow.contains { abs($0 - t) < half } }
        smooth.sort()
        if clip.racketSmoothFrom != smooth { clip.racketSmoothFrom = smooth }
        // (The 2D keys stay just as drawn: the 3D's made from them, never over them.)
        fixRigApplied = applied
        fixHeadApplied = true
    }

    /// Edit on video: the path of the top of the racket's head over the picture (as much of it as View
    /// shows), and the racket at the frame shown, to put right by hand: its handle (cyan, where the hand
    /// holds it) and its head by four points on its rim (the top yellow, the bottom orange, the sides
    /// pink), fitted onto the real head: the head's oval gives the racket's way, how its strings face
    /// and how near the camera it is. The arrow out of the strings (click: the racket leaning the other
    /// way, which looks the same). By its shaft, the whole of it. With the racket hidden, the path alone
    /// (its point at this frame moves the head). The frames either side faint; what the AI found (the
    /// head, the wrist) as rings it snaps to. Nothing's worked out till Apply.
    @ViewBuilder private func fixHeadLayer(_ clip: Clip, size: CGSize, fit raw: ((SIMD3<Double>) -> SIMD2<Double>)?,
                                           shifted: @escaping (Double) -> SIMD3<Double>, zoom: CGFloat) -> some View {
        if let raw, case let fit = fixFit(raw, clip, at: fixTime(clip)), fit.usable {
            let t = fixTime(clip), half = halfFrame(clip)
            let times = fixTimes(clip)
            let k = times.firstIndex { abs($0 - t) < half }
            let showsRacket = fixRigShowsRacket
            let near: [Double] = !showsRacket || !fixRigNeighbours ? [] : k.map { k in (max(0, k - 2)...min(times.count - 1, k + 2)).map { times[$0] }.filter { abs($0 - t) >= half } } ?? []
            let base = fixRigBase(clip, at: t, fit: fit, shift: shifted(t))
            let draft = fixHeadDraft(clip, at: t)
            let hidden: Bool = { if case .hidden? = draft { return true }; return Self.isOut(clip.racketMarks.first { abs($0.time - t) < half && !$0.kind.isBeside }?.kind) && draft == nil }()
            let rig: RacketRig2D? = { if case let .rig(r, _)? = draft { return r }; return fixInBetweenAt(clip, t) ?? base?.rig }()
            let edited: Bool = { if case .rig? = draft { return true }; return false }()
            // (Racket taken away (Clear results): where there's no key or in-between, the 3D's racket only
            // faint, to start a key from.)
            let ghost = !edited && !clip.showsFoundRacket && fixInBetweenAt(clip, t) == nil
            let others: [RacketRig2D] = near.compactMap { u in
                if case let .rig(r, _)? = fixHeadDraft(clip, at: u) { return r }
                if let r = fixInBetweenAt(clip, u) { return r }
                return clip.showsFoundRacket ? fixRigBase(clip, at: u, fit: fit, shift: shifted(u))?.rig : nil
            }
            // The path: the top of the head at each frame View shows (as set and not applied, where it is).
            let range = fixRange(clip), size3 = base?.size ?? 1
            let path: [(time: Double, at: SIMD2<Float>?, edited: Bool, key: Bool)] = fixTrail.filter { range.contains($0.time) }.map { f in
                let d = fixHeadDraft(clip, at: f.time)
                if case let .rig(r, _)? = d { return (f.time, r.top, true, true) }
                if let r = fixInBetweenAt(clip, f.time) { return (f.time, r.top, false, false) }
                if case .hidden? = d { return (f.time, nil, true, false) }
                if Self.isOut(clip.racketMarks.first { abs($0.time - f.time) < half && !$0.kind.isBeside }?.kind) { return (f.time, nil, false, false) }
                let tip = f.head + simd_normalize(f.head - f.grip) * RacketRig2D.headAlong * size3
                let by = shifted(f.time)
                return (f.time, fit.point(tip + SIMD3(Float(by.x), Float(by.y), Float(by.z))), false, fixKeyAt(clip, f.time) != nil)
            }
            let side = grips[fixing ?? 0] ?? clip.racketHand
            let seen = clip.racketSeen.filter { abs($0.time - t) < half }.min { abs($0.time - t) < abs($1.time - t) }
            // (What the AI found is the middle of the head: its top, by the racket's way now.)
            let found: SIMD2<Float>? = (seen?.filled == true ? nil : seen?.head).map { c in
                guard let base else { return c }
                return c + fit.way(base.along * RacketRig2D.headAlong * base.size)
            }
            let wrist = side.flatMap { seen?.body?[($0 == .left ? BodyJoint.leftWrist : .rightWrist).rawValue] }
            let solved = base.flatMap { b in rig?.solve(fit, size: b.size) }
            GeometryReader { geo in
                let box = geo.size
                let scale = min(box.width / size.width, box.height / size.height)
                let ox = (box.width - size.width * scale) / 2, oy = (box.height - size.height * scale) / 2
                let view = { (q: SIMD2<Float>) -> CGPoint in CGPoint(x: ox + CGFloat(q.x) * scale, y: oy - CGFloat(q.y) * scale) }
                let picture = { (p: CGPoint) -> SIMD2<Float> in SIMD2(Float((p.x - ox) / scale), Float(-(p.y - oy) / scale)) }
                // (Handles stay their size however far it's zoomed.)
                let unit = 1 / max(1, zoom)
                let snap = { (p: SIMD2<Float>, to: SIMD2<Float>?) -> SIMD2<Float> in
                    guard let to, simd_distance(p, to) * Float(scale * zoom) < 9 else { return p }
                    return to
                }
                ZStack {
                    Canvas { context, _ in
                        func racket(_ r: RacketRig2D, color: Color, width: CGFloat, dash: [CGFloat] = []) {
                            let style = StrokeStyle(lineWidth: width * unit, dash: dash.map { $0 * unit })
                            var rim = Path(); rim.addLines(r.rim().map(view))
                            context.stroke(rim, with: .color(color), style: style)
                            var shaft = Path()
                            shaft.move(to: view(r.grip))
                            shaft.addLine(to: view(r.bottom))
                            context.stroke(shaft, with: .color(color), style: style)
                        }
                        func ring(_ p: CGPoint, _ r: CGFloat, _ color: Color, dashed: Bool = true) {
                            context.stroke(Path(ellipseIn: CGRect(x: p.x - r * unit, y: p.y - r * unit, width: 2 * r * unit, height: 2 * r * unit)),
                                           with: .color(color), style: StrokeStyle(lineWidth: 1 * unit, dash: dashed ? [2 * unit, 2 * unit] : []))
                        }
                        // The path: a dashed line through the top of the head, a dot each frame (keys: diamonds).
                        let line = path.compactMap { $0.at.map(view) }
                        if line.count > 1 {
                            var p = Path(); p.addLines(line)
                            context.stroke(p, with: .color(.yellow.opacity(0.55)), style: StrokeStyle(lineWidth: 1 * unit, dash: [3 * unit, 2 * unit]))
                        }
                        for f in path where abs(f.time - t) >= half {
                            guard let at = f.at else { continue }
                            let p = view(at), r: CGFloat = (f.key ? 4 : 2.6) * unit
                            let color: Color = f.edited || f.key ? Theme.accent : .yellow
                            if f.key {
                                var d = Path()
                                d.move(to: CGPoint(x: p.x, y: p.y - r)); d.addLine(to: CGPoint(x: p.x + r, y: p.y))
                                d.addLine(to: CGPoint(x: p.x, y: p.y + r)); d.addLine(to: CGPoint(x: p.x - r, y: p.y)); d.closeSubpath()
                                context.fill(d, with: .color(color))
                            } else {
                                context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(color.opacity(0.9)))
                            }
                        }
                        // The frames either side, faint.
                        for o in others { racket(o, color: .white.opacity(0.28), width: 1) }
                        // What the AI found here: the head (its top) and the wrist, as rings.
                        if let found { ring(view(found), 7, .yellow.opacity(0.75)) }
                        if let wrist, showsRacket { ring(view(wrist), 7, .cyan.opacity(0.75)) }
                        guard let rig, let base, !hidden, showsRacket else { return }
                        // The strings, faint: lines across the oval both ways.
                        let c = rig.centre, u = rig.halfAlong, v = rig.side
                        var strings = Path()
                        for f in stride(from: Float(-0.6), through: 0.6, by: 0.3) {
                            let w = (1 - f * f).squareRoot()
                            strings.move(to: view(c + u * f - v * w)); strings.addLine(to: view(c + u * f + v * w))
                            strings.move(to: view(c + v * f - u * w)); strings.addLine(to: view(c + v * f + u * w))
                        }
                        context.stroke(strings, with: .color(.white.opacity(0.35)), lineWidth: 0.6 * unit)
                        let off = solved.map { rig.handleOff(fit, solved: $0, reach: base.reach) } ?? true
                        racket(rig, color: ghost ? .white.opacity(0.3) : solved == nil ? .red : edited ? Theme.accent : .white, width: ghost ? 1 : 2)
                        // Where this head puts the handle, when the one drawn is far from it.
                        if off, let solved {
                            var dash = Path()
                            dash.move(to: view(rig.bottom))
                            dash.addLine(to: view(rig.handleFor(fit, solved: solved, reach: base.reach)))
                            context.stroke(dash, with: .color(.orange.opacity(0.8)), style: StrokeStyle(lineWidth: 1.2 * unit, dash: [3 * unit, 3 * unit]))
                        }
                        // The arrow out of the strings: which side they face, of the two the picture can't tell apart.
                        guard let solved else { return }
                        let arrow = rig.faceArrow(fit, solved: solved, length: 0.14 * base.size)
                        let from = view(c), to = view(c + arrow)
                        var shaftLine = Path(); shaftLine.move(to: from); shaftLine.addLine(to: to)
                        context.stroke(shaftLine, with: .color(.pink), lineWidth: 2 * unit)
                        let dx = to.x - from.x, dy = to.y - from.y, l = max(1, hypot(dx, dy)), ux = dx / l, uy = dy / l
                        var tri = Path()
                        tri.move(to: CGPoint(x: to.x + ux * 7 * unit, y: to.y + uy * 7 * unit))
                        tri.addLine(to: CGPoint(x: to.x - uy * 5 * unit, y: to.y + ux * 5 * unit))
                        tri.addLine(to: CGPoint(x: to.x + uy * 5 * unit, y: to.y - ux * 5 * unit))
                        tri.closeSubpath()
                        context.fill(tri, with: .color(.pink))
                    }
                    .allowsHitTesting(false)
                    // The other frames' path points: click to go there.
                    ForEach(path.filter { $0.at != nil && abs($0.time - t) >= half }, id: \.time) { f in
                        Color.clear
                            .frame(width: 12 * unit, height: 12 * unit)
                            .contentShape(Circle())
                            .position(view(f.at!))
                            .onTapGesture { fixSeek(clip, to: f.time) }
                            .help(String(format: "%.3f s: click to go to this frame.", f.time))
                    }
                    if let rig, let base, !hidden {
                        let set = { (r: RacketRig2D) in fixSetHeadDraft(clip, at: t, .rig(r, fit)) }
                        // A handle that's dragged: `change` makes the rig from where the pointer is.
                        let dragging = { (handle: RigHandle, change: @escaping (SIMD2<Float>) -> RacketRig2D) in
                            DragGesture(minimumDistance: 0).onChanged { drag in
                                if !fixRigDragging { fixRigDrag(true) }
                                fixRigHandle = handle
                                set(change(picture(drag.location)))
                            }.onEnded { _ in fixRigDrag(false) }
                        }
                        if showsRacket {
                            // The whole racket, by its shaft: moved as one.
                            Capsule()
                                .fill(Color.white.opacity(0.001))
                                .frame(width: max(10, CGFloat(simd_distance(rig.grip, rig.bottom)) * scale * 0.7), height: 14 * unit)
                                .rotationEffect(.radians(Double(atan2(-(rig.bottom.y - rig.grip.y), rig.bottom.x - rig.grip.x))))
                                .position(view((rig.grip + rig.bottom) / 2))
                                .gesture(DragGesture(minimumDistance: 1).onChanged { drag in
                                    if !fixRigDragging { fixRigDrag(true) }
                                    let from = fixRigDragFrom ?? (rig, drag.startLocation)
                                    fixRigDragFrom = from
                                    fixRigHandle = .whole
                                    let by = picture(drag.location) - picture(from.at)
                                    var r = from.rig; r.grip += by; r.top += by; r.bottom += by
                                    set(r)
                                }.onEnded { _ in fixRigDragFrom = nil; fixRigDrag(false) })
                                .help("The racket's shaft: drag to move the whole racket.")
                            fixRigDot(.grip, at: view(rig.grip), color: .cyan, unit: unit)
                                .gesture(dragging(.grip) { p in var r = rig; r.grip = snap(p, wrist); return r })
                                .help("The handle, where the hand holds it (cyan): drag it to where the hand holds the racket. It snaps to the wrist the AI found (the cyan ring). Far from where the head puts it, a dashed orange line shows where that is.")
                            fixRigDot(.bottom, at: view(rig.bottom), color: .orange, unit: unit)
                                .gesture(dragging(.bottom) { p in var r = rig; r.bottom = p; return r })
                                .help("The bottom of the head, where the shaft comes in (orange): drag it onto the real one.")
                            fixRigDot(.right, at: view(rig.centre + rig.side), color: .pink, unit: unit)
                                .gesture(dragging(.right) { p in var r = rig; r.side = p - rig.centre; return r })
                                .help("A side of the head (pink): drag it onto the edge of the real head. The other side follows, so the outline's as wide as the head looks: that's how its strings face, and with the top and bottom, how near the camera it is.")
                            fixRigDot(.left, at: view(rig.centre - rig.side), color: .pink, unit: unit)
                                .gesture(dragging(.left) { p in var r = rig; r.side = rig.centre - p; return r })
                                .help("A side of the head (pink): drag it onto the edge of the real head. The other side follows, so the outline's as wide as the head looks: that's how its strings face, and with the top and bottom, how near the camera it is.")
                            // The arrow's point: click, and the racket leans the other way (its arrow to the other side).
                            if let solved {
                                let arrow = rig.faceArrow(fit, solved: solved, length: 0.14 * base.size)
                                Circle()
                                    .fill(Color.white.opacity(0.001))
                                    .frame(width: 22 * unit, height: 22 * unit)
                                    .contentShape(Circle())
                                    .position(view(rig.centre + arrow))
                                    .onTapGesture { set(rig.flipped) }
                                    .help("Which way the strings face. The picture can't tell this from the racket leaning the other way, with its arrow on the other side: click (or F) to flip it, and check the 3D after Apply.")
                            }
                        }
                        // The top of the head: with the racket shown, the top alone; the path alone, the whole head.
                        fixRigDot(.head, at: view(rig.top), color: .yellow, unit: unit)
                            .gesture(dragging(.head) { p in
                                var r = rig
                                let to = snap(p, found)
                                if showsRacket { r.top = to } else { let by = to - rig.top; r.top += by; r.bottom += by }
                                return r
                            })
                            .help(showsRacket ? "The top of the racket's head (yellow): drag it onto the top of the real head. It snaps to where the AI saw the head (the yellow ring)."
                                              : "The top of the racket's head (yellow): drag it onto the top of the real head; the head moves with it, as it's shaped. It snaps to where the AI saw the head (the yellow ring).")
                        if showsRacket, solved == nil {
                            Text("Can't make a racket of this head")
                                .font(.caption2.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.red.opacity(0.85), in: Capsule())
                                .fixedSize()
                                .scaleEffect(unit)
                                .position(x: view(rig.top).x, y: view(rig.top).y - 30 * unit)
                                .allowsHitTesting(false)
                        }
                    }
                    // Keys: ← → a frame, , . ten (stopping at keys); ⌥ and the arrows nudge the handle last
                    // taken a pixel; F flips the lean.
                    Group {
                        Button("") { fixHeadStep(clip, by: -1) }.keyboardShortcut(.leftArrow, modifiers: [])
                        Button("") { fixHeadStep(clip, by: 1) }.keyboardShortcut(.rightArrow, modifiers: [])
                        Button("") { fixHeadStep(clip, by: -10) }.keyboardShortcut(",", modifiers: [])
                        Button("") { fixHeadStep(clip, by: 10) }.keyboardShortcut(".", modifiers: [])
                        if let rig, !hidden {
                            let nudge = { (dx: Float, dy: Float) in
                                var r = rig
                                let by = SIMD2(dx, dy)
                                switch fixRigHandle {
                                case .grip: r.grip += by
                                case .head: r.top += by
                                case .bottom: r.bottom += by
                                case .right: r.side += by
                                case .left: r.side -= by
                                case .whole: r.grip += by; r.top += by; r.bottom += by
                                }
                                fixSetHeadDraft(clip, at: t, .rig(r, fit))
                            }
                            Button("") { nudge(-1, 0) }.keyboardShortcut(.leftArrow, modifiers: [.option])
                            Button("") { nudge(1, 0) }.keyboardShortcut(.rightArrow, modifiers: [.option])
                            Button("") { nudge(0, 1) }.keyboardShortcut(.upArrow, modifiers: [.option])
                            Button("") { nudge(0, -1) }.keyboardShortcut(.downArrow, modifiers: [.option])
                            Button("") { fixSetHeadDraft(clip, at: t, .rig(rig.flipped, fit)) }.keyboardShortcut("f", modifiers: [])
                        }
                    }
                    .opacity(0).allowsHitTesting(false)
                    .help("← → a frame, , . ten frames, ⌥ arrows nudge, F flips the lean.")
                }
            }
        } else {
            Text("The body isn't found well enough here to draw the racket over the picture.")
                .font(.caption).foregroundStyle(.white)
                .padding(6).background(Color.black.opacity(0.7), in: Capsule())
                .frame(maxHeight: .infinity, alignment: .bottom).padding(8)
        }
    }

    /// A handle of the racket on the video.
    private func fixRigDot(_ handle: RigHandle, at p: CGPoint, color: Color, unit: CGFloat) -> some View {
        let taken = fixRigHandle == handle
        let ring: Color = taken ? .white : .black.opacity(0.7)
        let line: CGFloat = (taken ? 2 : 1) * unit
        let small = handle == .left || handle == .right || handle == .bottom
        let dot: CGFloat = (small ? 10 : 13) * unit, grab: CGFloat = 26 * unit, glow: CGFloat = 2 * unit
        return Circle()
            .fill(color)
            .overlay(Circle().stroke(ring, lineWidth: line))
            .frame(width: dot, height: dot)
            .shadow(color: .black.opacity(0.6), radius: glow)
            .frame(width: grab, height: grab)
            .contentShape(Circle())
            .position(p)
    }

    // MARK: The other hand on the racket

    /// The other hand comes onto the racket at the frame shown: the stretch it's in starts here, else a
    /// new one from here to the next (or the clip's end).
    private func fixSupportTakes(_ clip: Clip) {
        let t = fixTime(clip), half = halfFrame(clip)
        var all = clip.supports
        if let at = all.firstIndex(where: { t >= $0.start - half && t <= $0.end }) {
            all[at].start = t
        } else {
            let next = all.filter { $0.start > t }.map(\.start).min().map { $0 - 2 * half } ?? clip.end
            all.append(SupportStretch(start: t, end: max(t, next)))
        }
        clip.supports = all.sorted { $0.start < $1.start }
    }

    /// The other hand lets go of the racket at the frame shown: the stretch it's in ends here; with none
    /// yet, it's been on from the clip's start (as it mostly is); else the one before runs on to here.
    private func fixSupportLetsGo(_ clip: Clip) {
        let t = fixTime(clip), half = halfFrame(clip)
        var all = clip.supports
        if let at = all.firstIndex(where: { t >= $0.start && t <= $0.end + half }) {
            all[at].end = t
            if all[at].end - all[at].start < half { all.remove(at: at) }
        } else if let at = all.lastIndex(where: { $0.end < t }) {
            all[at].end = t
        } else {
            all.append(SupportStretch(start: clip.trimStart, end: t))
        }
        clip.supports = all.sorted { $0.start < $1.start }
    }

    /// Takes it here / Lets go here, for the frame shown.
    @ViewBuilder private func fixSupportButtons(_ clip: Clip) -> some View {
        let on = clip.supports.holding(fixTime(clip)) != nil
        Button { fixSupportTakes(clip) } label: { Image(systemName: "hand.raised.fill") }
            .help(on ? "The other hand takes the racket here: its stretch on the racket starts at this frame."
                     : "The other hand takes the racket here (on till the next time it's marked, or the clip's end): where it holds and how its fingers sit are taken from this frame.")
        Button { fixSupportLetsGo(clip) } label: { Image(systemName: "hand.raised.slash") }
            .help(clip.supports.isEmpty ? "The other hand lets go of the racket here: on it from the clip's start till this frame."
                  : on ? "The other hand lets go of the racket here: its stretch on the racket ends at this frame." : "The other hand lets go here: its last stretch on the racket runs on to this frame.")
        Text(on ? "On" : "Off")
            .font(.caption2.weight(.bold))
            .foregroundStyle(on ? Theme.accent : .white.opacity(0.5))
            .help(on ? "The other hand's on the racket at this frame." : "The other hand's off the racket at this frame.")
    }

    /// The clip along a strip: where the other hand's on the racket (the stretches), and the frame shown.
    /// Click to go there.
    private func fixSupportStrip(_ clip: Clip) -> some View {
        let from = clip.trimStart, to = max(clip.end, from + 0.01), t = fixTime(clip)
        return GeometryReader { geo in
            let x = { (u: Double) -> CGFloat in CGFloat((u - from) / (to - from)) * geo.size.width }
            ZStack(alignment: .leading) {
                Capsule().fill(Color.black.opacity(0.6))
                ForEach(clip.supports) { stretch in
                    Capsule().fill(Theme.accent.opacity(0.85))
                        .frame(width: max(3, x(stretch.end) - x(stretch.start)), height: 8)
                        .offset(x: x(stretch.start))
                }
                Rectangle().fill(Color.white).frame(width: 2, height: geo.size.height).offset(x: x(t) - 1)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let u = from + Double(max(0, min(1, drag.location.x / max(1, geo.size.width)))) * (to - from)
                fixSeek(clip, to: u)
            })
        }
        .help("Where the other hand's on the racket (orange) over the clip, and the frame shown (white). Click or drag to go to a frame.")
    }

    /// The other hand's stretches on the racket: each from when to when (click to go there), its
    /// fingers' shape, where on the racket it holds, and to take it away.
    @ViewBuilder private func fixSupports(_ clip: Clip) -> some View {
        Text("Where the hand that doesn't hold the racket is on it (at the throat, between strokes). Mark from when to when; where it holds and how it's turned are taken from the first frame and kept as the racket moves.")
            .font(.caption).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 6) {
            Button { fixSupportTakes(clip) } label: { Label("Takes it here", systemImage: "hand.raised.fill").font(.caption.weight(.semibold)) }
                .buttonStyle(ChipStyle(active: false)).fixedSize()
                .help("The other hand takes the racket at the frame shown.")
            Button { fixSupportLetsGo(clip) } label: { Label("Lets go here", systemImage: "hand.raised.slash").font(.caption.weight(.semibold)) }
                .buttonStyle(ChipStyle(active: false)).fixedSize()
                .help(clip.supports.isEmpty ? "The other hand lets go at the frame shown: on the racket from the clip's start till here." : "The other hand lets go at the frame shown.")
        }
        let shapes: [(HandGesture, String)] = [(.wrap, "Round it"), (.cupped, "Cupped"), (.open, "Flat"), (.pinch, "Pinch"), (.fist, "Fist"), (.spread, "Spread"),
                                               (.point, "Point"), (.thumbUp, "Thumb up"), (.rest, "Rest")]
        // The hand's shapes, as Body's hand has them: on the racket (a stretch here), the stretch's
        // fingers; off it, the hand shaped at this frame.
        if let index = fixing, let grip = grips[index] {
            let other: BodySide = grip == .left ? .right : .left
            let t = fixTime(clip)
            let here = clip.supports.firstIndex { $0.start <= t && t <= $0.end }
            let current = here.map { clip.supports[$0].gesture }
            Text(here == nil ? "Shape the \(other == .left ? "left" : "right") hand at this frame:" : "Its fingers on the racket, this stretch:")
                .font(.caption2).foregroundStyle(Theme.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
                ForEach(shapes, id: \.1) { gesture, name in
                    Button {
                        if let here { clip.supports[here].shape = gesture.rawValue } else { applyGesture(gesture, clip: clip, hand: other, grip: grip) }
                    } label: { Text(name).font(.caption).frame(maxWidth: .infinity) }
                    .buttonStyle(ChipStyle(active: current == gesture))
                    .help(here == nil ? "\(name): the \(other == .left ? "left" : "right") hand shaped so at this frame (Body's hand shapes)."
                                      : "\(name): the fingers on the racket so for the whole stretch it's on it here.")
                }
            }
        }
        let places: [(Float?, String)] = [(nil, "As at its start"), (0.24, "Throat"), (0.31, "Bottom of the head"), (0.14, "Top of the handle")]
        ForEach(clip.supports) { stretch in
            let index = clip.supports.firstIndex { $0.id == stretch.id }
            HStack(spacing: 6) {
                Button { fixSeek(clip, to: stretch.start) } label: {
                    Text(String(format: "%.2f–%.2f s", stretch.start - clip.trimStart, stretch.end - clip.trimStart)).font(.caption.monospacedDigit())
                }
                .buttonStyle(.plain)
                .help("Go to where the other hand takes the racket (its hold's taken from this frame).")
                Spacer()
                Menu {
                    ForEach(shapes, id: \.1) { shape, name in
                        Button(name) { if let index { clip.supports[index].shape = shape.rawValue } }
                    }
                } label: { Text(shapes.first { $0.0 == stretch.gesture }?.1 ?? "Round it").font(.caption) }
                .menuStyle(.borderlessButton).fixedSize()
                .help("How the fingers sit on the racket the whole stretch: Round it (the usual: closed round the throat till they touch it), or one of the hand's shapes.")
                Menu {
                    ForEach(places, id: \.1) { along, name in
                        Button(name) { if let index { clip.supports[index].along = along } }
                    }
                } label: { Text(places.first { $0.0 == stretch.along }?.1 ?? String(format: "%.0f cm up", (stretch.along ?? 0) * 100)).font(.caption) }
                .menuStyle(.borderlessButton).fixedSize()
                .help("Where on the racket it holds: as the wrist was at the stretch's first frame, or a usual place.")
                Button { if let index { clip.supports[index].along = max(0.05, (stretch.along ?? 0.24) - 0.02) } } label: { Image(systemName: "arrow.down") }
                    .buttonStyle(.plain)
                    .help("Hold 2 cm further down the racket (towards the racket hand).")
                Button { if let index { clip.supports[index].along = min(0.4, (stretch.along ?? 0.24) + 0.02) } } label: { Image(systemName: "arrow.up") }
                    .buttonStyle(.plain)
                    .help("Hold 2 cm further up the racket (towards the head).")
                Button { clip.supports.removeAll { $0.id == stretch.id } } label: { Image(systemName: "trash") }
                    .buttonStyle(.plain)
                    .help("Take this stretch away: the other hand as the video has it here.")
            }
        }
    }

    /// Editing on the video: its controls in a panel that floats over the picture. Drag it by its handle
    /// (left) to wherever it's out of the way; it stays there next time.
    private func fixFloatingBar(_ clip: Clip, zoom: CGFloat, zoomed: @escaping (CGFloat) -> Void, in box: CGSize) -> some View {
        // (Kept wholly on the picture and above the timeline, which runs under the bottom of it.)
        let maxX = max(0, box.width - fixBarSize.width - 4)
        let maxY = max(0, box.height - Self.timelineInset - 28 - fixBarSize.height - 8)
        let x = min(max(0, fixBarX + fixBarDrag.width), maxX)
        let y = min(max(0, fixBarY + fixBarDrag.height), maxY)
        let drag = DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { fixBarDrag = $0.translation }
            .onEnded { drag in
                fixBarX = min(max(0, fixBarX + drag.translation.width), maxX)
                fixBarY = min(max(0, fixBarY + drag.translation.height), maxY)
                fixBarDrag = .zero
            }
        return HStack(alignment: .center, spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 12, weight: .bold))
                .frame(width: 18, height: 44)
                .contentShape(Rectangle())
                .help("Drag the panel by any empty part of it to wherever it's out of the way (it stays there).")
            VStack(alignment: .leading, spacing: 6) {
                fixHeadBar(clip)
                HStack(spacing: 10) {
                    fixSupportStrip(clip)
                        .frame(height: 14)
                    Button { zoomed(zoom / 1.5) } label: { Image(systemName: "minus.magnifyingglass") }
                        .disabled(zoom <= 1)
                        .help("Zoom out of the video.")
                    Button { zoomed(zoom * 1.5) } label: { Image(systemName: "plus.magnifyingglass") }
                        .disabled(zoom >= 6)
                        .help("Zoom into the video (or pinch it). Zoomed in, drag the empty picture to look round it.")
                }
            }
        }
        .buttonStyle(.plain)
        .font(.caption.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .fixedSize()
        .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .gesture(drag)
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.15)))
        .shadow(radius: 6)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { fixBarSize = $0 }
        .offset(x: x, y: y)
    }

    /// The bar over the video while editing on it: a frame back or on, the frame hidden or back to what
    /// was detected, and Discard, Apply or Done.
    private func fixHeadBar(_ clip: Clip) -> some View {
        let t = fixTime(clip), count = fixHeadDrafts.count, half = halfFrame(clip)
        let draft = fixHeadDraft(clip, at: t)
        let hidden: Bool = {
            if case .hidden? = draft { return true }
            return draft == nil && Self.isOut(clip.racketMarks.first { abs($0.time - t) < half && !$0.kind.isBeside }?.kind)
        }()
        let edited = draft != nil
        return VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 10) {
            Text("Edit on video").font(.caption.weight(.heavy)).foregroundStyle(Theme.accent).fixedSize()
            Divider().frame(height: 14)
            Button { fixVideoRacket.toggle() } label: { Text("Racket").font(.caption.weight(.semibold)).fixedSize() }
                .buttonStyle(ChipStyle(active: fixVideoRacket))
                .help(fixVideoRacket ? "Hide the racket: on the video, in the 3D and in a reel alike (the body stays as it is)."
                                     : "Show the racket: on the video (to put it right, its handle and rim), in the 3D and in a reel.")
            Button { fixVideoBody.toggle() } label: { Text("Body").font(.caption.weight(.semibold)).fixedSize() }
                .buttonStyle(ChipStyle(active: fixVideoBody))
                .help(fixVideoBody ? "Hide the body's joints on the video (the racket stays as it is)."
                                   : "Show the body's joints on the video: click one to choose it (or in Body's list), drag it to where it really is (it snaps to where the AI saw it, the yellow ring), turn it with its yellow handle. Kept just as you put it. Double-click a marked joint to unmark it.")
            if fixVideoBody {
                Button { fixBodyNames.toggle() } label: { Image(systemName: fixBodyNames ? "tag.fill" : "tag") }
                    .foregroundStyle(fixBodyNames ? Theme.accent : .white)
                    .help(fixBodyNames ? "Hide the joints' names by their dots (the chosen one's still shows)." : "Show each joint's name by its dot.")
            }
            Divider().frame(height: 14)
            Button { fixLive3D.toggle() } label: { Text("Live 3D").font(.caption.weight(.semibold)).fixedSize() }
                .buttonStyle(ChipStyle(active: fixLive3D))
                .help(fixLive3D ? "Stop working the 3D out as you draw: it waits for Make 3D (your edits on the video change nothing in 3D till then)."
                                : "Work the 3D out at once from what you draw on the video (a preview: Make 3D makes it). Off, the 3D stays as it is while you edit.")
            Divider().frame(height: 14)
            Button { fixRigShowsRacket.toggle() } label: {
                Label(fixRigShowsRacket ? "Racket" : "Path only", systemImage: fixRigShowsRacket ? "tennis.racket" : "point.topleft.down.to.point.bottomright.curvepath")
            }
            .fixedSize()
            .help(fixRigShowsRacket ? "Hide the racket: the path alone, to put the top of its head right frame by frame first."
                                    : "Show the racket again: its handle, face and lean to put right.")
            Button { fixRigNeighbours.toggle() } label: { Image(systemName: fixRigNeighbours ? "square.stack.3d.down.right.fill" : "square.stack.3d.down.right") }
                .foregroundStyle(fixRigNeighbours ? Theme.accent : .white)
                .help(fixRigNeighbours ? "Hide the rackets of the frames either side." : "Show the rackets of the frames either side, faint.")
            Spacer(minLength: 10)
            if count > 0 {
                Text("\(count) set").font(.caption2.weight(.bold)).foregroundStyle(.orange).fixedSize()
                    .help("Frames set on the video and not finished yet: they're kept as you go from frame to frame (orange on the path and the timeline). Finish racket (in Detected, ⌘↩) works them all in at once.")
            }
          }
          HStack(spacing: 10) {
            Button { fixHeadStep(clip, by: -10) } label: { Image(systemName: "chevron.left.2") }
                .help("Ten frames back, stopping at a key on the way (,).")
            Button { fixHeadStep(clip, by: -1) } label: { Image(systemName: "chevron.left") }
                .help("The frame before (←).")
            Button { fixHeadStep(clip, by: 1) } label: { Image(systemName: "chevron.right") }
                .help("The next frame (→).")
            Button { fixHeadStep(clip, by: 10) } label: { Image(systemName: "chevron.right.2") }
                .help("Ten frames on, stopping at a key on the way (.).")
            Divider().frame(height: 14)
            fixSupportButtons(clip)
            Divider().frame(height: 14)
            Button { fixJump(clip, forward: true) } label: { Image(systemName: "exclamationmark.triangle") }
                .disabled(!(fixSolve?.frames ?? []).contains { $0.unsure })
                .help("The next frame the solver's unsure of: the ones worth a look.")
            Divider().frame(height: 14)
            Button { fixSetHeadDraft(clip, at: t, hidden ? .detected : .hidden) } label: { Image(systemName: hidden ? "eye.slash" : "eye") }
                .help(hidden ? "Show the racket at this frame again: as detected." : "Hide the racket at this frame: what was found here isn't the racket; the path goes by it.")
            Button { fixSetHeadDraft(clip, at: t, fixHeadDraft(clip, at: t) == nil ? .detected : nil) } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(!edited && fixKeyAt(clip, t) == nil && !hidden)
                .help(fixHeadDraft(clip, at: t) == nil ? "Restore this frame to what was detected (its key taken away, on Apply)." : "Undo what's been set at this frame and not applied yet.")
          }
        }
        .buttonStyle(.plain)
        .font(.caption.weight(.semibold))
        .foregroundStyle(.white)
    }

    private static let fixBones: [(BodyJoint, BodyJoint)] = [
        (.leftShoulder, .rightShoulder), (.leftHip, .rightHip), (.leftShoulder, .leftHip), (.rightShoulder, .rightHip),
        (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist), (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
        (.leftHip, .leftKnee), (.leftKnee, .leftAnkle), (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
        (.centerShoulder, .centerHead),
    ]

    /// The body's 3D joints to where Vision saw them in the picture: the straight projection (an affine
    /// map from 3D to the picture) that puts them nearest, by least squares.
    private static func fitPicture(_ samples: [(pose: Pose3D, shift: SIMD3<Double>, body: [String: SIMD2<Float>], weight: Double)],
                                   size: CGSize? = nil, url: URL? = nil) -> ((SIMD3<Double>) -> SIMD2<Double>)? {
        var a = simd_double4x4(), bx = SIMD4<Double>.zero, by = SIMD4<Double>.zero
        var points: [(p: SIMD3<Double>, q: SIMD2<Double>, w: Double)] = []
        for sample in samples {
            for (name, q) in sample.body {
                guard let joint = BodyJoint(rawValue: name), let j = sample.pose.joints[joint] else { continue }
                let p = SIMD3(j.x, j.y, j.z) + sample.shift
                let row = SIMD4(p.x, p.y, p.z, 1), w = sample.weight
                a += simd_double4x4(columns: (row * row.x * w, row * row.y * w, row * row.z * w, row * row.w * w))
                bx += row * Double(q.x) * w; by += row * Double(q.y) * w
                points.append((p, SIMD2(Double(q.x), Double(q.y)), w))
            }
        }
        guard points.count >= 6, abs(a.determinant) > 1e-12 else { return nil }
        let inv = a.inverse, fx = inv * bx, fy = inv * by
        let straight = { (p: SIMD3<Double>) in SIMD2(simd_dot(fx, SIMD4(p, 1)), simd_dot(fy, SIMD4(p, 1))) }
        // The clip's real camera, where there is one (fitted once for the clip: `fixCamera`).
        guard let url, let camera = FixLens.cameras[url] ?? nil else { return straight }
        _ = size
        return { p in camera.project(p) ?? straight(p) }
    }

    /// Fits the clip's camera to its points, away from the screen.
    nonisolated static func fitCamera(_ points: [(p: SIMD3<Double>, q: SIMD2<Double>, w: Double)], size: CGSize, lens: Double?) async -> (PictureCamera?, String) {
        var a = simd_double4x4(), bx = SIMD4<Double>.zero, by = SIMD4<Double>.zero
        for point in points {
            let row = SIMD4(point.p, 1)
            a += simd_double4x4(columns: (row * row.x, row * row.y, row * row.z, row * row.w))
            bx += row * point.q.x; by += row * point.q.y
        }
        guard abs(a.determinant) > 1e-12 else { return (nil, "too few points") }
        let fx = a.inverse * bx, fy = a.inverse * by
        let straightMiss = points.reduce(0) { $0 + simd_distance(SIMD2(simd_dot(fx, SIMD4($1.p, 1)), simd_dot(fy, SIMD4($1.p, 1))), $1.q) } / Double(points.count)
        let lines = (origin: SIMD2(fx.w, fy.w), rx: SIMD3(fx.x, fx.y, fx.z), ry: SIMD3(fy.x, fy.y, fy.z))
        var best: (camera: PictureCamera, miss: Double, mm: Double)?
        for mm in lens.map({ [$0] }) ?? [13, 18, 26, 35, 52, 77, 120, 200, 400] {
            guard let f = PictureCamera.fit(points, focal: PictureCamera.focal(mm35: mm, size: size), size: size, straight: lines) else { continue }
            if best == nil || f.miss < best!.miss { best = (f.camera, f.miss, mm) }
        }
        guard let best, best.miss < straightMiss * 0.97 else {
            return (nil, String(format: "the far-off fit kept (it misses the body by %.1f px over the clip; a real camera by %.1f)", straightMiss, best?.miss ?? -1))
        }
        return (best.camera, String(format: "a real camera, %.0f mm lens%@, misses the body by %.1f px over the clip (the far-off fit: %.1f)",
                                    best.mm, lens != nil ? " (from the video)" : " (the best fit)", best.miss, straightMiss))
    }

    /// The clip's camera, fitted once (the camera stays still for 3D): to where the AI saw the body over
    /// the whole swing against the 3D body, its lens as the video says or the usual one that fits best.
    /// Nil (and the far-off fit, frame by frame, used) where it doesn't fit better. Worked out away from
    /// the screen, once; the picture uses it when it's ready.
    private func fixCamera(_ clip: Clip) {
        guard let url = clip.url, FixLens.cameras[url] == nil, !FixLens.working.contains(url),
              let size = clip.engine.player?.currentItem?.presentationSize, size.width > 0 else { return }
        // (Up to 80 frames the AI saw the body in, spread over the clip.)
        let seen = clip.racketSeen.filter { $0.body != nil }
        guard seen.count >= 3 else { return }
        let step = max(1, seen.count / 80)
        var points: [(p: SIMD3<Double>, q: SIMD2<Double>, w: Double)] = []
        for m in stride(from: 0, to: seen.count, by: step).map({ seen[$0] }) {
            guard let pose = pose(clip, at: m.time), let body = m.body else { continue }
            let v = travel(clip, at: m.time)
            for (name, q) in body {
                guard let joint = BodyJoint(rawValue: name), let j = pose.joints[joint] else { continue }
                points.append((SIMD3(j.x, j.y, j.z) + SIMD3(v.x, v.y, v.z), SIMD2(Double(q.x), Double(q.y)), 1))
            }
        }
        guard points.count >= 12 else { return }
        FixLens.working.insert(url)
        let lens = FixLens.mm35[url] ?? nil
        Task { @MainActor in
            let found = await Self.fitCamera(points, size: size, lens: lens)
            FixLens.working.remove(url)
            FixLens.cameras[url] = .some(found.0)
            FixLens.say(url, found.1)
            fixCameraCount += 1
        }
    }

    /// The straight fit for the racket at `t`, taken round where its hand is (a real camera shows parts
    /// nearer it bigger: matched closely there).
    private func fixFit(_ raw: (SIMD3<Double>) -> SIMD2<Double>, _ clip: Clip, at t: Double) -> PictureFit {
        guard let index = fixing, let side = grips[index], let pose = pose(clip, at: t),
              let wrist = pose.joints[side == .left ? .leftWrist : .rightWrist] else { return PictureFit(raw) }
        let v = travel(clip, at: t)
        return PictureFit(raw, at: SIMD3(wrist.x, wrist.y, wrist.z) + SIMD3(v.x, v.y, v.z))
    }

    private func loadFixPicture(_ clip: Clip, at t: Double) async {
        guard let url = clip.url else { return }
        // (Not every frame while it plays: once it's stopped a moment.)
        try? await Task.sleep(for: .milliseconds(80))
        guard !Task.isCancelled else { return }
        // (The video opened once and kept: opening it for every frame is slow.)
        let asset: AVURLAsset
        if let kept = fixCache.assets[url] { asset = kept } else {
            asset = AVURLAsset(url: url)
            fixCache.assets[url] = asset
        }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        guard let image = try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)).image, !Task.isCancelled else { return }
        fixPicture = (t, image)
    }

    /// A section of the Fix panel, folded to its title (and a word on what's in it) until opened, as the
    /// reel panel's are.
    private func fixSection<Content: View>(_ title: String, summary: String = "", @ViewBuilder content: () -> Content) -> some View {
        let open = fixOpened.contains(title)
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.snappy) { if open { fixOpened.remove(title) } else { fixOpened.insert(title) } }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .heavy))
                        .rotationEffect(.degrees(open ? 90 : 0))
                    Text(title.uppercased()).font(.system(size: 10, weight: .heavy)).tracking(1.2)
                    Spacer()
                    if !open && !summary.isEmpty { Text(summary).font(.caption2).lineLimit(1) }
                }
                .foregroundStyle(Theme.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(open ? "Fold this section away." : "Open this section.")
            if open { content() }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.white.opacity(0.08)))
    }

    private func fixCard(_ clip: Clip, index: Int) -> some View {
        let t = now(clip)
        let frame = fixFrame(clip)
        let half = halfFrame(clip)
        let mark = clip.racketMarks.first { abs($0.time - fixTime(clip)) < half && !$0.kind.isBeside }?.kind
        let twisted: Float? = clip.racketMarks.compactMap { m -> Float? in
            if case let .twist(by) = m.kind, abs(m.time - fixTime(clip)) < half { return by } else { return nil }
        }.first
        let unsureCount = (fixSolve?.frames ?? []).filter(\.unsure).count
        let set = clip.layers.racket(at: t) != nil
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.accent)
                Text("Fix · \(index == 0 ? "A" : "B")").font(.system(size: 13, weight: .bold))
                if fixWorking { ProgressView().controlSize(.mini) }
                Spacer()
                Text("\(clip.racketMarks.count) marked · \(unsureCount) unsure").font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                Button { fixHandles.toggle(); if !fixHandles { fixDrawing = false } } label: {
                    Image(systemName: fixHandles ? "eye" : "eye.slash")
                }
                .buttonStyle(.plain)
                .keyboardShortcut("h", modifiers: [])
                .help(fixHandles ? "Hide the editing (rings, path, ghosts): only the 3D as worked out (H)." : "Show the editing again: rings, path, ghosts (H).")
                Button { endFix() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .help("Leave Fix mode (the marks are kept with the clip).")
            }
            fixSteps(clip)
            fixSection("Player and grip", summary: "\(grips[index] == .left ? "Lefty" : "Righty") · \(clip.hold.style.name)") {
            HStack(spacing: 4) {
                Text("Player").font(.caption).foregroundStyle(Theme.secondary)
                ForEach([BodySide.left, .right], id: \.self) { side in
                    Button { fixHand(side, clip: clip, index: index) } label: { Text(side == .left ? "Lefty" : "Righty").font(.caption.weight(.semibold)) }
                        .buttonStyle(ChipStyle(active: grips[index] == side))
                        .fixedSize()
                        .help(side == .left ? "The player holds the racket in the left hand: the racket's worked out again in it." : "The player holds the racket in the right hand: the racket's worked out again in it.")
                }
            }
            fixGrip(clip, index: index)
            }
            fixSection("View", summary: fixPath.rawValue) {
            HStack(spacing: 4) {
                Text("Path").font(.caption).foregroundStyle(Theme.secondary)
                ForEach(FixPath.allCases, id: \.self) { path in
                    Button { fixPath = path } label: { Text(path.rawValue).font(.caption.weight(.semibold)) }
                        .buttonStyle(ChipStyle(active: fixPath == path))
                        .fixedSize()
                        .help(path == .none ? "No path: only the racket at the frame shown." : path == .near ? "The racket's path 0.4 s either side of the frame shown." : path == .swing ? "The racket's path a second either side of the frame shown, with the body faint along it." : "The racket's path from the start to the end set below (the segment, unless set), with the body faint along it.")
                }
            }
            fixSpanRow(clip)
            if fixHandles {
                // Which of the editing shows over the stage.
                LazyVGrid(columns: [GridItem(.fixed(34), alignment: .leading)] + Array(repeating: GridItem(.flexible(), alignment: .leading), count: 4), alignment: .leading, spacing: 4) {
                    Text("Show").font(.caption).foregroundStyle(Theme.secondary)
                    ForEach(Array(FixShow.allCases.enumerated()), id: \.element) { n, what in
                        if n == 4 { Color.clear.frame(width: 1, height: 1) }
                        Button {
                            if fixShows.contains(what) { fixShows.remove(what) } else { fixShows.insert(what) }
                        } label: {
                            Label(what.rawValue, systemImage: fixShows.contains(what) ? "checkmark.square.fill" : "square")
                                .font(.caption2.weight(.semibold))
                                .labelStyle(.titleAndIcon)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(fixShows.contains(what) ? .white : Theme.secondary)
                        .fixedSize()
                        .help({
                            switch what {
                            case .head: return "The racket's head at each frame (dots: white the frame shown, orange unsure, red yours)."
                            case .path: return "The dashed line through the racket's head."
                            case .detected: return "The racket's head as detected, frame by frame (grey dots; red: left out). Click one to edit it with the gizmo, drag it to move the head there (that makes a key), right-click to leave it out. They're listed in Detected too."
                            case .rackets: return "The racket faint every few frames along the path."
                            case .bodies: return "The body faint along the swing (Swing and Whole)."
                            case .choices: return "The other ways the racket could lie at this frame, numbered to click."
                            case .rings: return "The rings round the hand, to key the racket."
                            case .video: return "The 3D drawn over the floating video: the body (white) and the path of the racket's head (yellow). No racket is drawn there."
                            }
                        }())
                    }
                }
            }
            }
            fixSection("Detected", summary: "\(clip.racketMarks.count) corrected · \(unsureCount) unsure") {
            if fixDrawing {
                Text("Turn the view to where the swing shows best (Option-drag, or the cube), then drag along the dots of the racket's head, from where it should start to where it should end. , and . step a frame.")
                    .font(.caption).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(fixStatus(frame, mark: mark, at: t)).font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                HStack(spacing: 4) {
                    Button { fixDrawing = false } label: { Label("Done drawing", systemImage: "checkmark") }
                        .buttonStyle(ChipStyle(active: true))
                        .fixedSize()
                        .keyboardShortcut("d", modifiers: [])
                        .help("Stop drawing (D): drags turn the view again, and the frame's picture and choices come back.")
                    Button { fixMark(nil, clip: clip) } label: { Label("Clear", systemImage: "arrow.counterclockwise") }
                        .buttonStyle(ChipStyle(active: false))
                        .fixedSize()
                        .disabled(mark == nil)
                        .help("Take this frame's mark away (0).")
                }
            } else {
            HStack(spacing: 6) {
                Button {
                    fixHeadEditing.toggle()
                    if fixHeadEditing { fixHeadApplied = false; showsVideo = true }
                } label: { Label(fixHeadEditing ? "Editing on video" : "Edit on video", systemImage: "scope") }
                    .buttonStyle(ChipStyle(active: fixHeadEditing))
                    .fixedSize()
                    .help(fixHeadEditing ? "Back to the 3D (what's not applied stays till you Apply or Discard)."
                                         : "Put the racket right on the video, frame by frame: the video takes the stage, the racket's drawn over the picture with handles for where the hand holds it, the middle of its head and the edge of its head (its face). Nothing's worked out till Apply.")
                Button { fixAsk = .clearMade } label: { Label("Clear results", systemImage: "eraser") }
                    .buttonStyle(ChipStyle(active: false))
                    .fixedSize()
                    .disabled(!fixHasMade(clip))
                    .help("Clear what Finish and Make 3D worked out and take the racket away: the 3D body back to as the AI found it (with your own edits), on the video only your 2D keys. Make 3D brings the racket back. Your 2D keys on the video (racket and body) and what you set in 3D yourself stay. Asks first.")
                if !fixHeadDrafts.isEmpty {
                    Text("\(fixHeadDrafts.count) to update").font(.caption2.weight(.semibold)).foregroundStyle(.orange)
                        .help("Frames put right on the video: Finish (at the top, by Fix) makes them keys.")
                }
            }
            fixFinishRow(clip)
            if set {
                Text("A racket set by hand (Adjust) is here too: it's hidden while fixing, and shows over what's worked out again after.")
                    .font(.caption2).foregroundStyle(.orange)
            }
            HStack(spacing: 4) {
                if let frame, !frame.choices.isEmpty {
                    ForEach(Array(frame.choices.enumerated()), id: \.offset) { i, choice in
                        let marked: Bool = {
                            if case let .choice(towards, flipped) = mark { return towards == choice.towards && (choice.flipped == nil || choice.flipped == flipped) }
                            return false
                        }()
                        Button {
                            fixMark(.choice(towards: choice.towards, flipped: choice.flipped ?? false), clip: clip)
                        } label: {
                            Text("\(i + 1) \(choice.towards ? "Towards" : "Away")\(choice.flipped == true ? " ⟲" : "")\(marked ? " ✓" : "")")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(ChipStyle(active: frame.picked == i))
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [])
                        .help("Choice \(i + 1): the racket leaning \(choice.towards ? "towards" : "away from") the camera\(choice.flipped == nil ? "" : choice.flipped! ? ", its strings turned the other way from how its points showed" : ", its strings as its points showed"). Click (or \(i + 1)) to mark it right: the frames round it are worked out again to fit.")
                    }
                } else {
                    Text(frame == nil ? "Nothing found at this frame." : "No choices here: carried from the frames round it.")
                        .font(.caption).foregroundStyle(Theme.secondary)
                }
            }
            }
            if let turning = fixTwistDrag {
                Text("Turning: \(Int((turning * 180 / .pi).rounded()))°").font(.caption.monospacedDigit()).foregroundStyle(Color.cyan)
            } else if let twisted {
                HStack(spacing: 6) {
                    Text("Strings turned \(Int((twisted * 180 / .pi).rounded()))° here").font(.caption.monospacedDigit()).foregroundStyle(Color.cyan)
                    Button { fixTwist(nil, clip: clip) } label: { Label("Untwist", systemImage: "arrow.counterclockwise") }
                        .buttonStyle(ChipStyle(active: false))
                        .fixedSize()
                        .help("Take the turn of the strings at this frame away.")
                }
            }
            fixCorrections(clip)
            // (Not while editing on video: the arrow keys nudge the racket there.)
            if !fixDrawing && !fixHeadEditing { fixDetectedList(clip) }
            }
            fixSection("At this frame", summary: fixPick == StageEditing.racket ? "racket" : Self.label(BodyCharacter.mannequin?.parent(of: fixPick) ?? fixPick).lowercased()) {
            let keyHere = fixKeyAt(clip, fixTime(clip)) != nil
            let racketChosen = fixPick == StageEditing.racket
            HStack(spacing: 6) {
                Text("At this frame").font(.caption.weight(.bold))
                if racketChosen {
                    Text(keyHere ? "editing the key" : "editing the detected point")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(keyHere ? Theme.accent : Theme.secondary)
                }
                Spacer()
                Button { fixChoose(StageEditing.racket); showsJoints = false } label: { Label("Racket", systemImage: "tennis.racket").font(.caption2.weight(.semibold)) }
                    .buttonStyle(ChipStyle(active: racketChosen && !showsJoints))
                    .fixedSize()
                    .help("Racket mode: put the racket right (its handle on the stage, its direction and its path spot below); the body's dots hidden. (Or click the racket on the stage.)")
                Button { showsJoints = true } label: { Label("Body", systemImage: "figure.stand").font(.caption2.weight(.semibold)) }
                    .buttonStyle(ChipStyle(active: showsJoints))
                    .fixedSize()
                    .help("Body mode: the body's joints show as dots: click one to turn it with its handle, or drag it. To show only some, tick them in Body's list (the eyes).")
                if !racketChosen {
                    Text(Self.label(BodyCharacter.mannequin?.parent(of: fixPick) ?? fixPick)).font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Theme.accent.opacity(0.45), in: Capsule())
                        .help("The joint chosen (in Body's list, or by its dot on the body). Racket goes back to the racket.")
                }
            }
            .help(!racketChosen ? "A joint's turn by hand at this frame: the frames round it are worked out smoothly from what's set."
                  : keyHere ? "This frame is a key: the handle, direction and spot change the key, and the frames between keys follow at once."
                  : "This frame isn't a key: turning the racket puts what was detected right here (worked out again round it); sliding or sizing it makes a key. Add key to make it a key.")
            gizmoControlsRow
            if racketChosen {
                fixAngles(clip, index: index)
                fixSpot(clip, index: index)
            } else {
                fixJointFields(clip, point: fixPick, side: grips[index])
            }
            }
            fixSection("Other hand", summary: clip.supports.isEmpty ? "off the racket" : "on the racket ×\(clip.supports.count)") {
            fixSupports(clip)
            }
            fixSection("Keys", summary: "\(fixKeyRows(clip).count)") {
            fixKeys(clip)
            }
            let checks = fixBodyChecks(clip)
            fixSection("Check the body", summary: checks.isEmpty ? "all seen" : "\(checks.count) to look at") {
            fixBodyCheckList(clip, checks)
            }
            fixSection("Racket alone in 3D", summary: fixRacketPath.map { "\($0.poses.count) frames" } ?? "") {
            fixRacketAlone(clip)
            }
            fixSection("Body", summary: clip.bodySmooth == 0 ? "" : "smoothed ×\(clip.bodySmooth)") {
            Text("Joints").font(.callout.weight(.semibold))
            jointTree(clip, side: grips[index], edited: editedJoints(clip, side: grips[index]))
            Divider().overlay(Color.white.opacity(0.15))
            handControls(clip, side: grips[index])
            Divider().overlay(Color.white.opacity(0.15))
            bodySmoothControls(clip)
            Divider().overlay(Color.white.opacity(0.15))
            markControls
            }
            fixSection("Racket look", summary: "") {
            lookControls(clip)
            }
            fixSection("Cut-out", summary: showsReference ? "on" : "") {
            referenceControls(clip)
            }
            Text("On the timeline: diamonds are keys, dots your corrections to what was detected, orange ticks frames the solver's unsure of. On the stage: diamonds are keys (drag one to move the head), dots the path, the grey dashes what was detected where keys bend it.")
                .font(.caption2).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(width: 356)
        .background(Color.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.12)))
        .foregroundStyle(.white)
        .task(id: Int((t * 1000).rounded())) { await loadFixPicture(clip, at: t) }
    }

    private func fixStatus(_ frame: RacketSolve.Frame?, mark: RacketMark.Kind?, at t: Double) -> String {
        var words = [String(format: "%.3f s", t)]
        if let frame {
            switch frame.source {
            case .seen: words.append(frame.choices.count == 4 ? "seen, its face too" : frame.choices.isEmpty ? "seen" : "seen, its length only")
            case .filled: words.append("filled in (a guess)")
            case .added: words.append("its head shown by you")
            }
            if let picked = frame.picked { words.append("choice \(picked + 1) of \(frame.choices.count)") }
            if frame.unsure { words.append("unsure") }
        } else {
            words.append("nothing found")
        }
        switch mark {
        case .choice?: words.append("marked by you")
        case .wrong?: words.append("marked wrong")
        case .head?: words.append("head marked")
        case .aim?: words.append("drawn by you")
        case .twist?, .smooth?: break
        case nil: break
        }
        return words.joined(separator: " · ")
    }

    /// The frame big, with what the finder saw over it (the body's joints, the racket's head, the hand to
    /// it) and what's marked; a click shows the racket's head there.
    @ViewBuilder private func fixPictureView(_ clip: Clip, mark: RacketMark.Kind?) -> some View {
        let w: CGFloat = 336
        if let picture = fixPicture {
            let iw = CGFloat(picture.image.width), ih = CGFloat(picture.image.height)
            let h = min(300, w * ih / max(1, iw))
            let width = h * iw / max(1, ih), scale = iw / width
            let mirrored = clip.engine.mirroredHorizontally
            let half = halfFrame(clip)
            let seen = clip.racketSeen.filter { abs($0.time - picture.time) < half }.min { abs($0.time - picture.time) < abs($1.time - picture.time) }
            let side = grips[fixing ?? 0] ?? clip.racketHand
            ZStack {
                Image(decorative: picture.image, scale: 1)
                    .resizable()
                    .frame(width: width, height: h)
                    .scaleEffect(x: mirrored ? -1 : 1, y: 1)
                Canvas { context, _ in
                    // (Seen in the picture as the finder looked at it, mirrored with the clip; y up from the top.)
                    func at(_ p: SIMD2<Float>) -> CGPoint { CGPoint(x: CGFloat(p.x) / scale, y: -CGFloat(p.y) / scale) }
                    func dot(_ p: CGPoint, _ r: CGFloat, _ color: Color) {
                        context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(color))
                    }
                    if let seen {
                        for (name, p) in seen.body ?? [:] { dot(at(p), 2.5, .white.opacity(name.contains("Wrist") ? 1 : 0.6)) }
                        let wrist = side.flatMap { seen.body?[($0 == .left ? BodyJoint.leftWrist : .rightWrist).rawValue] }
                        if let head = seen.head {
                            if let wrist {
                                var line = Path(); line.move(to: at(wrist)); line.addLine(to: at(head))
                                context.stroke(line, with: .color(seen.filled ? .gray : .yellow), style: StrokeStyle(lineWidth: 2, dash: seen.filled ? [4, 3] : []))
                            }
                            dot(at(head), 4, seen.filled ? .gray : .yellow)
                        }
                    }
                    if case let .head(x, y)? = mark { dot(at(SIMD2(x, y)), 5, .green) }
                    if mark == .wrong {
                        context.draw(Text("WRONG").font(.system(size: 22, weight: .black)).foregroundStyle(.red), at: CGPoint(x: width / 2, y: h / 2))
                    }
                }
                .frame(width: width, height: h)
                .allowsHitTesting(false)
            }
            .frame(width: width, height: h)
            .contentShape(Rectangle())
            .onTapGesture { p in
                // (Back into the picture's pixels as the finder had them: y up, from the top.)
                fixMark(.head(x: Float(p.x * scale), y: Float(-p.y * scale)), clip: clip)
            }
            .help("The frame as the finder saw it: the body's joints (white), the racket's head and the hand to it (yellow; grey where it was filled in), the head you showed (green). Click the racket's head to show it here (where it's a blur and nothing was found). , and . step a frame.")
            .frame(width: w)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else {
            Color.black.frame(width: w, height: 180).overlay(ProgressView().controlSize(.small))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    #endif

    // MARK: Hand and movement

    /// Shapes for the hand that doesn't hold the racket (either hand, with no racket), set at the frame
    /// shown in the stretch (one is made from this frame when there's none here).
    @ViewBuilder private func handControls(_ clip: Clip, side: BodySide?) -> some View {
        let free: [BodySide] = side.map { [$0 == .left ? .right : .left] } ?? [.left, .right]
        let hand = free.contains(gestureHand) ? gestureHand : free[0]
        HStack {
            Text("Hand shape").font(.callout.weight(.semibold))
            Spacer()
            if free.count > 1 {
                Picker("Hand", selection: $gestureHand) {
                    Text("Left").tag(BodySide.left)
                    Text("Right").tag(BodySide.right)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("The hand the shape goes to.")
            } else {
                Text(hand == .left ? "Left hand" : "Right hand").font(.caption).foregroundStyle(.secondary)
            }
        }
        let shapes: [(HandGesture, String, String)] = [
            (.rest, "Rest", "The hand as it rests: every finger joint set on it here taken back."),
            (.open, "Flat", "Open and flat, the fingers together."),
            (.spread, "Spread", "Open, the fingers spread apart."),
            (.cupped, "Cupped", "Cupped, as to catch."),
            (.fist, "Fist", "A fist, the thumb across the fingers."),
            (.point, "Point", "Pointing with the first finger (at the ball)."),
            (.thumbUp, "Thumb up", "A fist with the thumb up."),
            (.pinch, "Pinch", "The thumb and first finger pinched together (holding a ball to toss)."),
        ]
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
            ForEach(shapes, id: \.1) { gesture, name, said in
                Button { applyGesture(gesture, clip: clip, hand: hand, grip: side) } label: {
                    Text(name).font(.caption).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .help("\(said) Set on the \(hand == .left ? "left" : "right") hand at this frame (in the stretch here, or a new one from this frame); Edit is turned on.")
            }
        }
        .controlSize(.small)
    }

    /// A hand shaped at the frame shown: Edit on, in the chosen stretch if the frame's in it, else a new
    /// one from this frame.
    private func applyGesture(_ gesture: HandGesture, clip: Clip, hand: BodySide, grip: BodySide?) {
        guard let character = BodyCharacter.mannequin else { return }
        if fixing == nil, !canSetJoints(clip) { newStretch(clip) }
        let shaped = character.gesture(gesture, side: hand, grip: grip)
        let at = layer(clip), span = spanHere(clip), t = now(clip)
        for (name, turn) in shaped.sorted(by: { $0.key < $1.key }) {
            clip.layers = clip.layers.setting(name, total: turn, at: t, in: at, span: span, near: Self.near)
        }
    }

    /// The body's movement smoothed more (or less) by hand, on top of how it's steadied: all through the
    /// clip, the joints set by hand on top of it.
    @ViewBuilder private func bodySmoothControls(_ clip: Clip) -> some View {
        HStack(spacing: 6) {
            Text("Movement").font(.callout.weight(.semibold))
            Text(clip.bodySmooth == 0 ? "as found" : "smoothed ×\(clip.bodySmooth)").font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
        HStack(spacing: 6) {
            Button {
                clip.bodySmooth = min(5, clip.bodySmooth + 1)
            } label: { Label("Smooth the movement", systemImage: "wand.and.rays") }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .disabled(clip.bodySmooth >= 5)
            .help("Smooth the body's movement all through the clip: each part's turn averaged over the frames either side, so jitter from the video goes (press again for smoother, up to 5; a fast swing slows a little each time). The joints you set stay on top.")
            Button("Less") { clip.bodySmooth = max(0, clip.bodySmooth - 1) }
                .disabled(clip.bodySmooth == 0)
                .help("Smooth the movement a step less.")
            Button("As found") { clip.bodySmooth = 0 }
                .disabled(clip.bodySmooth == 0)
                .help("The movement as found from the video (steadied as usual), with no smoothing added.")
            Spacer(minLength: 0)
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
            // Filmed with a camera that moved: not made 3D (the body would slide and turn with the
            // camera). Checked once for each stretch.
            let key = "\(url.path)|\(Int(range.lowerBound * 100))|\(Int(range.upperBound * 100))"
            let index = item.index
            let fps = Double(clip.engine.fps > 0 ? clip.engine.fps : 30)
            Task { @MainActor in
                let moving: Bool
                // (Found before and kept: shown as it is.)
                if MotionTrack.hasKept(url: url) { moving = false } else if let known = Self.cameraMoved[key] { moving = known } else {
                    cameraChecking[index] = true
                    moving = await CameraMotion.check(url: url, range: range)?.moving ?? false
                    cameraChecking[index] = false
                    Self.cameraMoved[key] = moving
                }
                cameraMoving[index] = moving
                // (Still the same video and stretch, and nothing made for it meanwhile.)
                guard !moving, clip.url == url, clip.motion == nil || clip.motion?.range != range else { return }
                clip.motion?.cancel()
                clip.motion = MotionTrack(url: url, range: range, fps: fps, mirrored: mirrored)
            }
        }
        #endif
    }

    /// Whether the camera moved through each stretch of video checked (its path and stretch): asked once.
    @MainActor private static var cameraMoved: [String: Bool] = [:]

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
        HStack(spacing: 1) {
            MotionStage(figures: figures(items), camera: $camera, editing: fixEditing, slides: slides, floor: look.floor,
                        floorTurn: look.courtTurn * .pi / 180, floorSpot: look.courtSpot, court: look.court, overlay: fixTrailOverlay, overlayTaps: fixTrailOverlay != nil)
                .background(Color(red: 0.02, green: 0.04, blue: 0.09))
                // While a clip is set by hand: its player cut out over the stage, to set against.
                .overlay {
                    if let index = fixing, let item = items.first(where: { $0.index == index }) { reference(item.clip) }
                }
                .clipped()
            // The same bodies from another angle, turned by itself.
            if stageLayout == .twoViews {
                MotionStage(figures: figures(items), camera: $camera2, slides: slides, showsCube: false, floor: look.floor,
                            floorTurn: look.courtTurn * .pi / 180, floorSpot: look.courtSpot, court: look.court)
                    .background(Color(red: 0.02, green: 0.04, blue: 0.09))
                    .overlay(alignment: .bottom) { angleBar($camera2).padding(.bottom, 12) }
                    .clipped()
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
    }

    /// Where a view looks from: the front, the side, behind, above.
    private func angleBar(_ camera: Binding<StageCamera>, saved: [ReelAngle] = [], pick: ((ReelAngle) -> Void)? = nil) -> some View {
        HStack(spacing: 2) {
            ForEach(ReelPanel.presets, id: \.name) { preset in
                let on = abs(camera.wrappedValue.yaw - preset.camera.yaw) < 0.01 && abs(camera.wrappedValue.pitch - preset.camera.pitch) < 0.01
                Button {
                    withAnimation(.easeOut(duration: 0.25)) {
                        camera.wrappedValue = StageCamera(yaw: preset.camera.yaw, pitch: preset.camera.pitch, distance: camera.wrappedValue.distance)
                    }
                } label: {
                    Text(preset.name)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(on ? Theme.onAccent : Color.white.opacity(0.8))
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(on ? Theme.accent : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Look at the body from \(preset.said) in this view (or drag the view to turn it; pinch or scroll to come closer).")
            }
            if !saved.isEmpty {
                Menu {
                    ForEach(saved) { angle in
                        Button(angle.name) {
                            if let pick { pick(angle) } else { withAnimation(.easeOut(duration: 0.25)) { camera.wrappedValue = angle.camera.camera } }
                        }
                    }
                } label: {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(saved.contains { $0.matches(camera.wrappedValue) } ? Theme.accent : Color.white.opacity(0.8))
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Look from one of the reel's camera angles here, linked: change the angle in the panel's Camera angles and this follows.")
            }
        }
        .padding(2)
        .background(.ultraThinMaterial.opacity(0.6), in: Capsule())
        .background(Color.black.opacity(0.35), in: Capsule())
        .fixedSize()
    }

    // MARK: The reel

    /// The song under the reel being made.
    private var reelMusic: ReelMusic? {
        guard let index = reelClip, comparison.clips.indices.contains(index) else { return nil }
        return comparison.clips[index].reel?.music
    }

    /// The sound effects in the reel being made.
    private var reelEffects: [ReelEffect] {
        guard let index = reelClip, comparison.clips.indices.contains(index) else { return [] }
        return comparison.clips[index].reel?.effects ?? []
    }

    /// Starts (or goes back to) a reel made from a clip's 3D.
    private func openReel(_ index: Int) {
        let clip = comparison.clips[index]
        if clip.reel == nil { clip.reel = ReelPlan() }
        // (An opening or ending made before the clip was known goes over its whole stretch.)
        if var plan = clip.reel {
            plan.fit(to: reelRange(clip))
            if plan != clip.reel { clip.reel = plan }
        }
        reelStep = nil
        reelMark = nil
        clip.engine.pause()
        reelPlayer.pause()
        reelPlayer.seek(0)
        withAnimation(.snappy) { reelClip = index }
    }

    private func reelRange(_ clip: Clip) -> ClosedRange<Double> { clip.trimStart...max(clip.trimStart + 0.1, clip.end) }
    private func reelTimeline(_ clip: Clip) -> ReelTimeline { ReelTimeline(clip.reel ?? ReelPlan(), range: reelRange(clip)) }

    /// The timeline's keys (as on a clip, Movist's), on the reel: Space plays and pauses; , and . a frame;
    /// ← → 5 s (⌥ 30 s); Home and End its start and end; ⌘← ⌘→ the step before and after; - and = zoom
    /// the timeline out and in.
    private func reelKeys(_ clip: Clip) -> some View {
        let frame = 1.0 / 30
        func go(_ t: Double) {
            reelPlayer.seek(min(reelTimeline(clip).duration, max(0, t)))
        }
        func key(_ k: KeyEquivalent, _ mods: EventModifiers = [], _ action: @escaping () -> Void) -> some View {
            Button("", action: action).keyboardShortcut(k, modifiers: mods)
        }
        return Group {
            key(.space) { reelPlayer.toggle(length: { reelTimeline(clip).duration }) }
            key(",") { reelPlayer.pause(); go(reelPlayer.time - frame) }
            key(".") { reelPlayer.pause(); go(reelPlayer.time + frame) }
            key(.leftArrow) { go(reelPlayer.time - 5) }
            key(.rightArrow) { go(reelPlayer.time + 5) }
            key(.leftArrow, [.option]) { go(reelPlayer.time - 30) }
            key(.rightArrow, [.option]) { go(reelPlayer.time + 30) }
            key(.home) { go(0) }
            key(.end) { reelPlayer.pause(); go(reelTimeline(clip).duration) }
            key(.leftArrow, [.command]) { goStep(clip, by: -1) }
            key(.rightArrow, [.command]) { goStep(clip, by: 1) }
            key("-") { reelZoom = max(1, reelZoom / 1.6) }
            key("=") { reelZoom = min(16, reelZoom * 1.6) }
        }
        .disabled(comparison.typing)
        .hidden()
        .accessibilityHidden(true)
    }

    /// The reel's bar: play and pause, step to step, the time and an effect to add; under it the reel's
    /// tracks along its time (its steps, how the camera moves in each, its song and sound effects) with the
    /// playhead over them all. Drag along it to look through; drag an effect to move it, click it to change it.
    private func reelTransport(_ clip: Clip, width: CGFloat) -> some View {
        let timeline = reelTimeline(clip)
        let total = max(0.01, timeline.duration)
        let current = timeline.at(reelPlayer.time)?.part
        let plan = clip.reel ?? ReelPlan()
        let steps = timeline.parts.filter { if case .step = $0.part { return true }; return false }
        let labels: CGFloat = 72
        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button { goStep(clip, by: -1) } label: { Image(systemName: "backward.end.fill") }
                    .buttonStyle(ReelBarButton())
                    .help("Back to the step before (or the start of this one). ⌘←")
                Button { reelPlayer.toggle(length: { reelTimeline(clip).duration }) } label: {
                    Image(systemName: reelPlayer.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .frame(width: 32, height: 32)
                        .foregroundStyle(.white)
                        .background(Theme.accent, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(reelPlayer.playing ? "Pause the reel. (Space)" : "Play the reel as it will be: the opening, each step with its stop, the ending, with its song and sound effects. (Space; , and . a frame; ← → 5 s)")
                Button { goStep(clip, by: 1) } label: { Image(systemName: "forward.end.fill") }
                    .buttonStyle(ReelBarButton())
                    .help("On to the next step. ⌘→")
                Text("\(Self.clock(reelPlayer.time)) / \(Self.clock(timeline.duration))")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.secondary)
                    .fixedSize()
                if case .step(let i) = timeline.at(reelPlayer.time)?.part, plan.steps.indices.contains(i) {
                    let moves = plan.endCamera(of: i) != nil
                    let over = plan.steps[i].endCamera == nil ? ReelStep.MoveSpan.whole : plan.steps[i].moveOver
                    Label(moves ? (over == .whole ? "Moves throughout" : over == .end ? "Moves at the end" : "Moves part way") : "Still",
                          systemImage: moves ? "video.badge.waveform" : "camera")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                        .help("How the camera moves in this step: from its start angle to its end angle (set in the step, in the panel, or by turning the view at its start and its end).")
                }
                Spacer(minLength: 4)
                // Zoom along the tracks: to see a step's words and marks laid out.
                HStack(spacing: 4) {
                    Button { reelZoom = max(1, reelZoom / 1.6) } label: { Image(systemName: "minus.magnifyingglass") }
                        .buttonStyle(ReelBarButton())
                        .disabled(reelZoom <= 1)
                        .help("Zoom the timeline out. (-)")
                    Button { reelZoom = min(16, reelZoom * 1.6) } label: { Image(systemName: "plus.magnifyingglass") }
                        .buttonStyle(ReelBarButton())
                        .help("Zoom the timeline in, to see the steps' words, marks and camera stops laid out (scroll across it). (=)")
                    Button {
                        if let part = timeline.parts.first(where: { $0.part == current }), part.length > 0.05 {
                            reelZoom = min(16, max(1, total / part.length * 0.85))
                        }
                    } label: { Image(systemName: "arrow.left.and.right.square") }
                        .buttonStyle(ReelBarButton())
                        .help("Zoom the timeline to the part the playhead's in (its step).")
                    Button { reelZoom = 1 } label: { Image(systemName: "arrow.down.right.and.arrow.up.left") }
                        .buttonStyle(ReelBarButton())
                        .disabled(reelZoom == 1)
                        .help("The whole reel along the bar again.")
                }
                Menu {
                    ForEach(ReelEffect.Kind.allCases) { kind in
                        Button { addEffect(clip, kind) } label: { Label("\(kind.title): \(kind.use)", systemImage: kind.symbol) }
                    }
                } label: {
                    Label("Sound effect", systemImage: "plus")
                        .font(.system(size: 11, weight: .semibold))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Adds a sound effect where the playhead is. Drag it along the Sound track to move it; click it to change it.")
            }
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 4) {
                    Color.clear.frame(height: 18)
                    trackLabel("Steps", "list.number", height: 20)
                    trackLabel("Camera", "video", height: 18)
                    trackLabel("Words", "textformat", height: Self.reelWordsHeight)
                    trackLabel("Marks", "scribble", height: Self.reelMarksHeight(plan))
                    trackLabel("Sync", "arrow.left.and.right.righttriangle.left.righttriangle.right", height: 16)
                    trackLabel("Sound", "speaker.wave.2", height: 22)
                }
                .frame(width: labels, alignment: .leading)
                GeometryReader { g in
                    // (Zoomed in, the tracks are wider than the bar and scroll across under it.)
                    let w = g.size.width * reelZoom
                    let x = { (t: Double) in w * CGFloat(min(1, max(0, t / total))) }
                    ScrollViewReader { scroller in
                    ScrollView(.horizontal, showsIndicators: reelZoom > 1) {
                    VStack(alignment: .leading, spacing: 4) {
                        // The ruler: seconds along the reel; dragging on it looks through.
                        reelRuler(total: total, width: w)
                        // Steps: the opening, each step, the ending. Clicking a step picks it in the panel.
                        ZStack(alignment: .leading) {
                            ForEach(Array(timeline.parts.enumerated()), id: \.offset) { _, part in
                                let on = part.part == current
                                let chosen: Bool = { if case .step(let i) = part.part, plan.steps.indices.contains(i) { return plan.steps[i].id == reelStep }; return false }()
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Self.reelColor(plan, part.part).opacity(on ? 1 : 0.55))
                                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(.white, lineWidth: chosen ? 1.5 : 0))
                                    .overlay(alignment: .leading) { stepDetails(plan, part: part.part, length: part.length, width: w * part.length / total, total: total, w: w) }
                                    .overlay {
                                        Text(Self.reelLabel(plan, part.part) + speedNote(plan, part.part))
                                            .font(.system(size: 9, weight: .heavy))
                                            .foregroundStyle(.white.opacity(on ? 1 : 0.75))
                                            .lineLimit(1)
                                    }
                                    .frame(width: max(2, w * part.length / total - 2), height: 20)
                                    .offset(x: x(part.start))
                                    .onTapGesture {
                                        reelPlayer.pause()
                                        reelPlayer.seek(part.start + 0.001)
                                        if case .step(let i) = part.part, plan.steps.indices.contains(i) { reelStep = plan.steps[i].id }
                                    }
                                    .help({ if case .step(let i) = part.part { return String(localized: "\(plan.name(of: i)): click to go to it and change it in the panel.") }; return String(localized: "Click to go here.") }())
                            }
                        }
                        .frame(width: w, height: 20, alignment: .leading)
                        // Camera: how each step's camera moves.
                        ZStack(alignment: .leading) {
                            ForEach(Array(steps.enumerated()), id: \.offset) { _, part in
                                if case .step(let i) = part.part, plan.steps.indices.contains(i) {
                                    let partWidth = w * part.length / total
                                    let start = plan.startCamera(of: i)
                                    // The step's start angle along it; its move, a bar of its own over when the camera moves.
                                    HStack(spacing: 3) {
                                        Image(systemName: plan.steps[i].camera == nil ? "camera" : "camera.fill").font(.system(size: 8, weight: .bold))
                                        if partWidth > 70 { Text(plan.saved(plan.steps[i].startAngle)?.name ?? ReelCamera.said(start)).font(.system(size: 8, weight: .semibold).monospacedDigit()).lineLimit(1) }
                                    }
                                    .padding(.leading, 3)
                                    .foregroundStyle(.white.opacity(0.75))
                                    .frame(width: max(2, partWidth - 2), height: 18, alignment: .leading)
                                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    .offset(x: x(part.start))
                                    .onTapGesture {
                                        reelPlayer.pause()
                                        reelPlayer.seek(part.start + 0.02)
                                        reelStep = plan.steps[i].id
                                    }
                                    .help("\(plan.name(of: i))'s camera starts at \(ReelCamera.said(start))\(plan.steps[i].camera == nil ? String(localized: " (the reel's own view)") : ""). Click to go to its start: turning the view there sets it.")
                                    if let end = plan.endCamera(of: i) {
                                        let span = plan.moveSpan(i, length: part.length)
                                        let length = span.length, from = part.start + span.from
                                        HStack(spacing: 3) {
                                            Image(systemName: "arrow.right").font(.system(size: 8, weight: .black))
                                            if w * length / total > 70 { Text(plan.saved(plan.steps[i].endAngle)?.name ?? ReelCamera.said(end)).font(.system(size: 8, weight: .semibold).monospacedDigit()).lineLimit(1) }
                                        }
                                        .padding(.leading, 3)
                                        .foregroundStyle(.white)
                                        .frame(width: max(4, w * length / total - 2), height: 12, alignment: .leading)
                                        .background(Color.blue.opacity(0.55), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                                        .offset(x: x(from))
                                        .onTapGesture {
                                            reelPlayer.pause()
                                            reelPlayer.seek(part.start + part.length - 0.02)
                                            reelStep = plan.steps[i].id
                                        }
                                        .help("\(plan.name(of: i))'s camera moves here, to \(ReelCamera.said(end)). Click to go to its end: turning the view there sets where it ends.")
                                    }
                                    // Its camera stops, where the camera's arrived at each.
                                    ForEach(Array(plan.steps[i].tour.enumerated()), id: \.element.id) { j, shot in
                                        let at = part.start + plan.steps[i].arrives(at: j)
                                        Text("\(j + 1)")
                                            .font(.system(size: 8, weight: .heavy))
                                            .foregroundStyle(.black)
                                            .frame(width: 14, height: 14)
                                            .background(Circle().fill(.white))
                                            .offset(x: x(at) - 7)
                                            .onTapGesture {
                                                reelPlayer.pause()
                                                reelPlayer.seek(at + 0.6)
                                                reelStep = plan.steps[i].id
                                            }
                                            .help("\(plan.name(of: i))'s camera stop \(j + 1) (\(Int(shot.turn))° round, \(String(format: "%.1f", shot.zoom))×): click to go to it.")
                                    }
                                }
                            }
                        }
                        .frame(width: w, height: 18, alignment: .leading)
                        // Words: each part's title (with the line under it), its tip and what each camera stop says, when they show.
                        reelWordsTrack(plan, timeline: timeline, x: x, width: w)
                        // Marks: each step's marks, from when they come in to the step's end, a row each.
                        reelMarksTrack(plan, timeline: timeline, x: x, width: w)
                        // Sync: where the clip's sync points come in the reel (numbered as on the clip's own bar).
                        reelSyncTrack(clip, timeline: timeline, x: x, width: w)
                        // Sound: the song under it all, each effect at its moment.
                        ZStack(alignment: .leading) {
                            if let song = plan.music {
                                HStack(spacing: 4) {
                                    Image(systemName: "music.note").font(.system(size: 9, weight: .bold))
                                    Text(song.name).font(.system(size: 9, weight: .semibold)).lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 6)
                                .foregroundStyle(.white.opacity(0.7))
                                .frame(width: w, height: 22)
                                .background(Color.purple.opacity(0.28), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .help("The song (chosen in the panel, under Music).")
                            } else {
                                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.05))
                                    .frame(width: w, height: 22)
                                    .help("No song: choose one in the panel, under Music. Add sound effects with the button above.")
                            }
                            ForEach(plan.effects) { effect in
                                effectPill(clip, effect, x: x(effect.at), width: w, total: total)
                            }
                        }
                        .frame(width: w, height: 22, alignment: .leading)
                    }
                    .overlay(alignment: .topLeading) {
                        // The playhead: a knob on the ruler and a line down the tracks, grabbed anywhere along it.
                        reelPlayhead(height: Self.reelTracksHeight(plan))
                            .id("reelPlayhead")
                            .offset(x: x(reelPlayer.time) - 12)
                            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("reelTracks")).onChanged { drag in
                                reelPlayer.pause()
                                reelPlayer.seek(min(total, max(0, drag.location.x / max(1, w) * total)))
                            })
                            .help("The playhead: drag it to look through the reel.")
                    }
                    .background(alignment: .top) {
                        // The ground of the tracks: dragging it looks through the reel.
                        Color.white.opacity(0.001)
                            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                                reelPlayer.pause()
                                reelPlayer.seek(min(total, max(0, drag.location.x / max(1, w) * total)))
                            })
                    }
                    .coordinateSpace(name: "reelTracks")
                    .frame(width: w, alignment: .leading)
                    }
                    .scrollDisabled(reelZoom <= 1)
                    .onChange(of: reelZoom) { _, _ in
                        Task { @MainActor in withAnimation(.snappy) { scroller.scrollTo("reelPlayhead", anchor: .center) } }
                    }
                    .onChange(of: reelStep) { _, _ in
                        guard reelZoom > 1 else { return }
                        Task { @MainActor in withAnimation(.snappy) { scroller.scrollTo("reelPlayhead", anchor: .center) } }
                    }
                    // Zoomed in, the tracks follow the playhead: when it jumps, and every second while it plays.
                    .onChange(of: reelPlayer.time) { old, new in
                        guard reelZoom > 1, abs(new - old) > 0.3 || (reelPlayer.playing && Int(new) != Int(old)) else { return }
                        Task { @MainActor in withAnimation(.snappy) { scroller.scrollTo("reelPlayhead", anchor: .center) } }
                    }
                    }
                }
                .frame(height: Self.reelTracksHeight(plan))
            }
        }
        .padding(10)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .background(.ultraThinMaterial.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .frame(width: width)
    }

    /// The tracks' height: the ruler, steps, camera, words, marks, sync and sound, with the gaps.
    private static func reelTracksHeight(_ plan: ReelPlan) -> CGFloat { 18 + 20 + 18 + reelWordsHeight + reelMarksHeight(plan) + 16 + 22 + 4 * 6 }
    private static let reelWordsHeight: CGFloat = 26
    /// A row for each mark of the step with most (up to four).
    private static func reelMarkRows(_ plan: ReelPlan) -> Int { min(4, max(1, plan.steps.map(\.marks.count).max() ?? 0)) }
    private static func reelMarksHeight(_ plan: ReelPlan) -> CGFloat { CGFloat(reelMarkRows(plan)) * 12 + CGFloat(reelMarkRows(plan) - 1) * 2 }

    private func speedNote(_ plan: ReelPlan, _ part: ReelTimeline.Part) -> String {
        guard case .step(let i) = part, plan.steps.indices.contains(i), abs(plan.steps[i].speed - 1) > 0.01 else { return "" }
        return " · " + ReelStep.said(speed: plan.steps[i].speed)
    }

    /// On a step's bar: where it's stopped (lighter, striped by its camera stops) and its fade in from dark.
    @ViewBuilder private func stepDetails(_ plan: ReelPlan, part: ReelTimeline.Part, length: Double, width: CGFloat, total: Double, w: CGFloat) -> some View {
        let fades: Bool = { if case .step(let i) = part { return plan.steps.indices.contains(i) && plan.steps[i].fade }; return false }()
        ZStack(alignment: .leading) {
            if case .step(let i) = part, plan.steps.indices.contains(i), plan.steps[i].stopLength > 0.01 {
                let step = plan.steps[i]
                Rectangle().fill(Color.white.opacity(0.22))
                    .overlay(alignment: .leading) {
                        Image(systemName: "pause.fill").font(.system(size: 7, weight: .black)).foregroundStyle(.white.opacity(0.8)).padding(.leading, 2)
                    }
                    .frame(width: max(2, w * step.stopLength / total))
                    .offset(x: w * step.reachesStop / total)
                    .help("\(plan.name(of: i)) stops here for \(String(format: "%.1f", step.stopLength)) s\(step.tour.isEmpty ? "" : String(localized: ", while the camera goes to its \(step.tour.count) stops")).")
            }
            if fades {
                LinearGradient(colors: [.black.opacity(0.8), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: min(14, width * 0.3))
                    .help("Comes in from dark.")
            }
        }
        .frame(width: max(2, width - 2), height: 20, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    /// The words along the reel: the titles (and the lines under them) on top; the tips and each camera stop's words under.
    private func reelWordsTrack(_ plan: ReelPlan, timeline: ReelTimeline, x: @escaping (Double) -> CGFloat, width w: CGFloat) -> some View {
        let language = plan.language
        struct Piece { var start: Double; var end: Double; var text: String; var row: Int; var step: Int?; var symbol: String; var help: String }
        var pieces: [Piece] = []
        for part in timeline.parts {
            let end = part.start + part.length
            switch part.part {
            case .step(let i):
                guard plan.steps.indices.contains(i) else { continue }
                let step = plan.steps[i]
                let t = plan.title(of: i)[language], u = step.subtitle[language]
                if !(t + u).isEmpty { pieces.append(Piece(start: part.start, end: end, text: [t, u].filter { !$0.isEmpty }.joined(separator: " · "), row: 0, step: i, symbol: "textformat", help: String(localized: "\(plan.name(of: i))'s title and the line under it"))) }
                if !step.tip[language].isEmpty { pieces.append(Piece(start: part.start + 0.35, end: end, text: step.tip[language], row: 1, step: i, symbol: "checkmark.circle.fill", help: String(localized: "\(plan.name(of: i))'s tip"))) }
                for (j, shot) in step.tour.enumerated() where !shot.note[language].isEmpty {
                    let at = part.start + step.arrives(at: j)
                    pieces.append(Piece(start: at, end: at + shot.hold, text: shot.note[language], row: 1, step: i, symbol: "rotate.3d", help: String(localized: "What \(plan.name(of: i).lowercased())'s camera stop \(j + 1) says")))
                }
            }
        }
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.04))
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                let width = max(4, x(piece.end) - x(piece.start) - 2)
                HStack(spacing: 3) {
                    Image(systemName: piece.symbol).font(.system(size: 7, weight: .bold))
                    if width > 26 { Text(piece.text).font(.system(size: 8, weight: .semibold)).lineLimit(1) }
                }
                .padding(.horizontal, 3)
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: width, height: 12, alignment: .leading)
                .background((piece.row == 0 ? Color.teal : Color.yellow).opacity(0.3), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                .clipped()
                .offset(x: x(piece.start), y: CGFloat(piece.row) * 14)
                .onTapGesture {
                    reelPlayer.pause()
                    reelPlayer.seek(min(piece.end, piece.start + 0.6))
                    if let i = piece.step, plan.steps.indices.contains(i) { reelStep = plan.steps[i].id }
                }
                .help("\(piece.help): “\(piece.text)”. Click to go to it (change it in the panel).")
            }
        }
        .frame(width: w, height: Self.reelWordsHeight, alignment: .topLeading)
    }

    /// Each step's marks along the reel, from when each comes in to the step's end, a row each.
    private func reelMarksTrack(_ plan: ReelPlan, timeline: ReelTimeline, x: @escaping (Double) -> CGFloat, width w: CGFloat) -> some View {
        let rows = Self.reelMarkRows(plan)
        let language = plan.language
        let marks: [(step: Int, mark: ReelMark, row: Int, start: Double, end: Double)] = timeline.parts.flatMap { part -> [(step: Int, mark: ReelMark, row: Int, start: Double, end: Double)] in
            guard case .step(let i) = part.part, plan.steps.indices.contains(i) else { return [] }
            return plan.steps[i].marks.enumerated().map { j, mark in
                (i, mark, j % rows, part.start + min(part.length, max(0, mark.delay)), part.start + part.length)
            }
        }
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.04))
            if marks.isEmpty {
                Text("No marks: add them to a step in the panel.").font(.system(size: 9)).foregroundStyle(Theme.secondary).padding(.leading, 6)
            }
            ForEach(marks, id: \.mark.id) { item in
                let width = max(4, x(item.end) - x(item.start) - 2)
                let chosen = item.mark.id == reelMark
                let label = item.mark.label[language]
                HStack(spacing: 3) {
                    Image(systemName: item.mark.kind.symbol).font(.system(size: 7, weight: .bold))
                    if width > 30 { Text(label.isEmpty ? item.mark.kind.title : label).font(.system(size: 8, weight: .semibold)).lineLimit(1) }
                }
                .padding(.horizontal, 3)
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: width, height: 12, alignment: .leading)
                .background(Color.pink.opacity(chosen ? 0.75 : 0.32), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).stroke(.white, lineWidth: chosen ? 1 : 0))
                .clipped()
                .offset(x: x(item.start), y: CGFloat(item.row) * 14)
                .onTapGesture {
                    reelPlayer.pause()
                    reelPlayer.seek(min(item.end, item.start + 0.6))
                    reelStep = plan.steps[item.step].id
                    reelMark = item.mark.id
                }
                .help("\(plan.name(of: item.step))'s \(item.mark.kind.title.lowercased())\(label.isEmpty ? "" : " “\(label)”"): from \(Self.clock(item.start)) to the step's end. Click to pick it (change it in the panel).")
            }
        }
        .frame(width: w, height: Self.reelMarksHeight(plan), alignment: .topLeading)
    }

    private func reelRuler(total: Double, width: CGFloat) -> some View {
        // (Ticks about every 60 points, at a round number of seconds.)
        let seconds = 60 * total / Double(max(1, width))
        let every = [0.1, 0.2, 0.5, 1, 2, 5, 10, 15, 30, 60].first { $0 >= seconds } ?? 60
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color.white.opacity(0.06))
            ForEach(Array(stride(from: 0.0, through: total, by: every)), id: \.self) { t in
                let at = width * CGFloat(t / total)
                Rectangle().fill(Color.white.opacity(0.35)).frame(width: 1, height: 6).offset(x: at, y: 12)
                if at < width - 18 {
                    Text(every < 1 ? String(format: "%.1fs", t) : "\(Int(t.rounded()))s").font(.system(size: 8, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Theme.secondary).offset(x: at + 2, y: 0)
                }
            }
        }
        .frame(width: width, height: 18)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
            reelPlayer.pause()
            reelPlayer.seek(min(total, max(0, drag.location.x / max(1, width) * total)))
        })
        .help("The reel's seconds. Click or drag here to go anywhere in it.")
    }

    private func reelPlayhead(height: CGFloat) -> some View {
        ZStack(alignment: .top) {
            // (Wide enough to grab easily; only the line and the knob show.)
            Color.white.opacity(0.001).frame(width: 24, height: height)
            Capsule().fill(.white).frame(width: 2, height: height).shadow(color: .black.opacity(0.6), radius: 2)
            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.white)
                .frame(width: 14, height: 16)
                .overlay(Image(systemName: "line.3.horizontal").font(.system(size: 6, weight: .black)).rotationEffect(.degrees(90)).foregroundStyle(.black.opacity(0.6)))
                .shadow(color: .black.opacity(0.6), radius: 2)
        }
        .frame(width: 24, height: height)
        .contentShape(Rectangle())
    }

    /// The clip's sync points where they come in the reel: numbered diamonds in the clip's colour (once for each
    /// time the reel plays through that moment). Clicking one goes there.
    private func reelSyncTrack(_ clip: Clip, timeline: ReelTimeline, x: @escaping (Double) -> CGFloat, width: CGFloat) -> some View {
        let index = comparison.clips.firstIndex { $0 === clip } ?? 0
        let marks = clip.syncs.enumerated().flatMap { n, t in timeline.times(ofClip: t).map { (n: n, at: $0) } }
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.04))
            if marks.isEmpty {
                Text(clip.syncs.isEmpty ? "No sync points: set them on the clip's bar to line clips up." : "No sync point falls in the reel's parts.")
                    .font(.system(size: 9)).foregroundStyle(Theme.secondary).padding(.leading, 6).lineLimit(1)
            }
            ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
                Text("\(mark.n + 1)")
                    .font(.system(size: 8, weight: .heavy))
                    .foregroundStyle(.black)
                    .frame(width: 14, height: 14)
                    .background(Self.colors[min(index, Self.colors.count - 1)].rotationEffect(.degrees(45)).scaleEffect(0.72))
                    .offset(x: x(mark.at) - 7)
                    .onTapGesture { reelPlayer.pause(); reelPlayer.seek(mark.at) }
                    .help("Sync point \(mark.n + 1) of \(clip.syncs.count): click to go to it.")
            }
        }
        .frame(width: width, height: 16, alignment: .leading)
    }

    private func trackLabel(_ title: LocalizedStringKey, _ symbol: String, height: CGFloat) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Theme.secondary)
            .labelStyle(.titleAndIcon)
            .frame(height: height)
    }

    /// A sound effect on the Sound track: dragged to move it, clicked to change how loud or which, or take it away.
    private func effectPill(_ clip: Clip, _ effect: ReelEffect, x: CGFloat, width: CGFloat, total: Double) -> some View {
        let editing = Binding(get: { reelEffectEditing == effect.id }, set: { if !$0, reelEffectEditing == effect.id { reelEffectEditing = nil } })
        return Image(systemName: effect.kind.symbol)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 18)
            .background(Color.orange.opacity(0.35 + 0.65 * effect.volume), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(.white.opacity(reelEffectEditing == effect.id ? 1 : 0.3)))
            .offset(x: x - 11)
            .gesture(DragGesture(minimumDistance: 3)
                .onChanged { drag in
                    if reelEffectDrag == nil { reelEffectDrag = effect.at; reelPlayer.pause() }
                    let at = min(total, max(0, (reelEffectDrag ?? effect.at) + Double(drag.translation.width / max(1, width)) * total))
                    changeEffect(clip, effect.id) { $0.at = at }
                    reelPlayer.seek(at)
                }
                .onEnded { _ in
                    reelEffectDrag = nil
                    if let moved = (clip.reel?.effects ?? []).first(where: { $0.id == effect.id }) { reelPlayer.audition(moved) }
                })
            .onTapGesture { reelEffectEditing = effect.id }
            .popover(isPresented: editing, arrowEdge: .top) { effectEditor(clip, effect.id) }
            .help("\(effect.kind.title) at \(Self.clock(effect.at)): drag to move it, click to change it.")
    }

    private func effectEditor(_ clip: Clip, _ id: UUID) -> some View {
        let effect = (clip.reel?.effects ?? []).first { $0.id == id }
        return VStack(alignment: .leading, spacing: 10) {
            if let effect {
                Picker("Sound", selection: Binding(get: { effect.kind }, set: { kind in
                    changeEffect(clip, id) { $0.kind = kind }
                    if let changed = (clip.reel?.effects ?? []).first(where: { $0.id == id }) { reelPlayer.audition(changed) }
                })) {
                    ForEach(ReelEffect.Kind.allCases) { kind in Label(kind.title, systemImage: kind.symbol).tag(kind) }
                }
                .help("Which sound it is.")
                HStack {
                    Text("Volume").font(.system(size: 11, weight: .semibold))
                    Slider(value: Binding(get: { effect.volume }, set: { v in changeEffect(clip, id) { $0.volume = v } }), in: 0...1) { editing in
                        if !editing, let changed = (clip.reel?.effects ?? []).first(where: { $0.id == id }) { reelPlayer.audition(changed) }
                    }
                    .help("How loud it is.")
                    Text("\(Int((effect.volume * 100).rounded()))%").font(.system(size: 11).monospacedDigit()).frame(width: 36)
                }
                HStack {
                    Text("At \(Self.clock(effect.at))").font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                    Spacer()
                    Button { reelPlayer.audition(effect) } label: { Image(systemName: "play.fill") }
                        .help("Hear it.")
                    Button { changeEffect(clip, id) { $0.at = reelPlayer.time } } label: { Image(systemName: "arrow.right.to.line") }
                        .help("Moves it to the playhead.")
                    Button(role: .destructive) {
                        reelEffectEditing = nil
                        clip.reel?.effects.removeAll { $0.id == id }
                    } label: { Image(systemName: "trash") }
                    .help("Takes this sound effect away.")
                }
            }
        }
        .padding(14)
        .frame(width: 260)
    }

    private func changeEffect(_ clip: Clip, _ id: UUID, _ change: (inout ReelEffect) -> Void) {
        guard var plan = clip.reel, let i = plan.effects.firstIndex(where: { $0.id == id }) else { return }
        change(&plan.effects[i])
        clip.reel = plan
    }

    private func addEffect(_ clip: Clip, _ kind: ReelEffect.Kind) {
        let effect = ReelEffect(kind: kind, at: reelPlayer.time)
        var plan = clip.reel ?? ReelPlan()
        plan.effects.append(effect)
        plan.effects.sort { $0.at < $1.at }
        clip.reel = plan
        reelPlayer.audition(effect)
    }

    /// To the start of the step before or after the one playing (back: to this one's start if well into it).
    private func goStep(_ clip: Clip, by: Int) {
        let timeline = reelTimeline(clip)
        let starts = timeline.parts.map(\.start)
        reelPlayer.pause()
        let t = reelPlayer.time
        let target: Double? = by > 0 ? starts.first { $0 > t + 0.01 } : starts.last { $0 < t - 0.3 }
        reelPlayer.seek((target ?? (by > 0 ? t : 0)) + 0.001)
        if case .step(let i) = timeline.at(reelPlayer.time)?.part, let plan = clip.reel, plan.steps.indices.contains(i) { reelStep = plan.steps[i].id }
    }

    private static func reelColor(_ plan: ReelPlan, _ part: ReelTimeline.Part) -> Color {
        guard case .step(let i) = part, plan.steps.indices.contains(i) else { return Color(white: 0.32) }
        guard let n = plan.number(of: i) else { return Color(white: 0.32) }
        return n % 2 == 1 ? Theme.accent : Theme.accent.mix(with: .black, by: 0.3)
    }

    private static func reelLabel(_ plan: ReelPlan, _ part: ReelTimeline.Part) -> String {
        guard case .step(let i) = part, plan.steps.indices.contains(i) else { return "" }
        switch plan.steps[i].kind {
        case .opening: return "OPEN"
        case .ending: return "END"
        case .key: return "\(plan.number(of: i) ?? i + 1)"
        }
    }

    private static func clock(_ s: Double) -> String { String(format: "%d:%04.1f", Int(s) / 60, s.truncatingRemainder(dividingBy: 60)) }

    /// The reel as it will look: upright (9:16), its views of the body, the marks on it and the words over it.
    private func reelCanvas(_ clip: Clip, index: Int) -> some View {
        GeometryReader { g in
            // (Room kept under it for the reel's own bar: its tracks and the playhead.)
            let tracks = Self.reelTracksHeight(clip.reel ?? ReelPlan())
            let width = max(120, min(g.size.width - 40, (g.size.height - 130 - tracks) * 9 / 16)), height = width * 16 / 9
            let scale = width / 360
            let plan = clip.reel ?? ReelPlan()
            let moment = reelTimeline(clip).at(reelPlayer.time)
            let part = moment?.part ?? .step(0)
            let step: ReelStep? = { if case .step(let i) = part, plan.steps.indices.contains(i) { return plan.steps[i] }; return nil }()
            let local = moment?.local ?? 0
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    letter(index)
                    Text("Reel").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    angleBar(reelCamera(clip, view: 0), saved: plan.savedAngles, pick: { angle in
                        var plan = clip.reel ?? ReelPlan()
                        if let moment = reelTimeline(clip).at(reelPlayer.time), case .step(let i) = moment.part, plan.steps.indices.contains(i) {
                            plan.link(i, to: angle.id, at: moment)
                        } else {
                            plan.camera = angle.camera
                        }
                        withAnimation(.easeOut(duration: 0.25)) { clip.reel = plan }
                    })
                }
                ZStack {
                    reelViews(clip, index: index, plan: plan, step: step, local: local, scale: scale, size: CGSize(width: width, height: height))
                    splitHandles(clip, plan: plan, scale: scale)
                    // Each line of words moved by dragging it, with the apps' buttons shown meanwhile.
                    if wordsDrag != nil { appsCover(scale: scale).allowsHitTesting(false) }
                    ReelTitles(plan: plan, part: part, time: local, scale: scale, drag: { role, moved in dragWords(clip, role, moved, scale: scale) })
                    // A dip to dark between the parts.
                    Color.black.opacity(0.85 * (moment?.dip ?? 0)).allowsHitTesting(false)
                }
                .background(LinearGradient(colors: [Color(red: 0.06, green: 0.09, blue: 0.17), Color(red: 0.01, green: 0.015, blue: 0.035)],
                                           startPoint: .top, endPoint: .bottom))
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 16 * scale, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16 * scale, style: .continuous).stroke(Color.white.opacity(0.1)))
                .shadow(color: .black.opacity(0.7), radius: 30, y: 12)
                reelTransport(clip, width: max(300, g.size.width - 32))
            }
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { exportCover }
        }
        .background(RadialGradient(colors: [Color(white: 0.11), Color(white: 0.03)], center: .center, startRadius: 40, endRadius: 700))
    }

    /// The reel's view of the body (or its second view), kept in the reel.
    /// The main view moves as its step says (`ReelMove`); turned by hand, it's set where it would start.
    /// (`zoom`: nearer in a small view than as set; turned by hand, it's kept as set.)
    private func reelCamera(_ clip: Clip, view: Int, zoom: Double = 1) -> Binding<StageCamera> {
        Binding(get: {
            let plan = clip.reel ?? ReelPlan()
            var shown = view > 0 ? plan.camera(view).camera : plan.view(at: reelTimeline(clip).at(reelPlayer.time))
            shown.distance *= zoom
            return shown
        }, set: { turned in
            var camera = turned
            camera.distance /= zoom
            var plan = clip.reel ?? ReelPlan()
            if view > 0 {
                plan.setCamera(view, ReelCamera(camera))
            } else if let moment = reelTimeline(clip).at(reelPlayer.time), case .step(let i) = moment.part, plan.steps.indices.contains(i) {
                let step = plan.steps[i]
                let look = step.tourLook(at: moment.local)
                if let stop = look.stop, step.tour.indices.contains(stop) {
                    // Held at one of the step's camera stops: turning the view sets where that stop looks from.
                    let base = plan.moved(i, at: moment)
                    let set = ReelShot.Look.between(base, camera)
                    let old = step.tour[stop].turn
                    // (Kept the same way round as it was: 300 stays 300, not -60.)
                    var delta = (set.turn - old).truncatingRemainder(dividingBy: 360)
                    if delta > 180 { delta -= 360 } else if delta < -180 { delta += 360 }
                    plan.steps[i].tour[stop].turn = old + delta
                    plan.steps[i].tour[stop].tilt = set.tilt
                    plan.steps[i].tour[stop].zoom = set.zoom
                } else {
                    // The step's own view: where it starts, or where it ends up once it's more than half way there.
                    plan.setView(i, look.undo(camera), at: moment)
                }
            } else {
                plan.camera = ReelCamera(camera)
            }
            clip.reel = plan
        })
    }

    // MARK: The reel as a video

    /// Making the reel a video, where it can be (the Mac): nil elsewhere.
    private func reelExport(_ clip: Clip, index: Int) -> (([ReelLanguage]) -> Void)? {
        #if os(macOS)
        return { languages in exportReel(clip, index: index, languages: languages) }
        #else
        return nil
        #endif
    }

    #if os(macOS)
    private static let exportable = true
    #else
    private static let exportable = false
    #endif

    /// While a video's being made: how far, and a button to stop; after, what happened.
    @ViewBuilder private var exportCover: some View {
        if let exporting {
            ZStack {
                Color.black.opacity(0.35)
                VStack(spacing: 12) {
                    Text("Making the video… \(Int(exporting * 100)) %")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    ProgressView(value: exporting).progressViewStyle(.linear).frame(width: 220).tint(Theme.accent)
                    Button("Stop") { exportTask?.cancel() }
                        .buttonStyle(ChipStyle(active: false))
                        .help("Stop making the video (nothing is saved).")
                }
                .foregroundStyle(.white)
                .padding(20)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            }
        } else if let exportNote {
            VStack {
                Spacer()
                Text(exportNote)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color.black.opacity(0.7), in: Capsule())
                    .padding(.bottom, 60)
            }
            .allowsHitTesting(false)
            .task(id: exportNote) {
                try? await Task.sleep(for: .seconds(5))
                self.exportNote = nil
            }
        }
    }

    #if os(macOS)
    /// Makes the reel a video (or two, one in each language): asks where, then draws it frame by frame.
    private func exportReel(_ clip: Clip, index: Int, languages: [ReelLanguage]) {
        guard let plan = clip.reel, exporting == nil else { return }
        let name = Self.fileName(plan.header[.en].isEmpty ? plan.header[.zh] : plan.header[.en])
        func file(_ language: ReelLanguage) -> String { "\(name) \(language == .en ? "EN" : "中文").mp4" }
        var targets: [(language: ReelLanguage, url: URL)] = []
        if languages.count == 1 {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.mpeg4Movie]
            panel.nameFieldStringValue = file(languages[0])
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return }
            targets = [(languages[0], url)]
        } else {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            panel.prompt = String(localized: "Export Here")
            panel.message = String(localized: "Choose a folder for the two videos, one in English and one in Chinese.")
            guard panel.runModal() == .OK, let folder = panel.url else { return }
            targets = languages.map { ($0, folder.appendingPathComponent(file($0))) }
        }
        render(clip, index: index, plan: plan, targets: targets)
    }

    /// Draws the reel into each video asked for (one a language).
    private func render(_ clip: Clip, index: Int, plan: ReelPlan, targets: [(language: ReelLanguage, url: URL)]) {
        reelPlayer.pause()
        let kept = reelPlayer.time
        let figure = index == 0 ? "A" : "B"
        let hand = (grips[index] ?? clip.racketHand ?? .right) == .left ? "LeftHand" : "RightHand"
        exporting = 0
        exportTask = Task { @MainActor in
            defer {
                reelPlayer.exporting = nil
                reelPlayer.seek(kept)
                exporting = nil
                exportTask = nil
            }
            for (n, target) in targets.enumerated() {
                var shown = plan
                shown.language = target.language
                shown.floor = look.floor
                shown.courtTurn = look.courtTurn
                shown.courtSpot = look.courtSpot
                shown.court = look.court
                let timeline = ReelTimeline(shown, range: reelRange(clip))
                // With a song or sound effects: the picture first, then the sound laid under it.
                let music = shown.music.flatMap { FileManager.default.fileExists(atPath: $0.url.path) ? $0 : nil }
                let heard = music != nil || !shown.effects.isEmpty
                let picture = !heard ? target.url : FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
                defer { if heard { try? FileManager.default.removeItem(at: picture) } }
                do {
                    try await ReelExporter.export(plan: shown, timeline: timeline, figure: figure, hand: hand, to: picture, frame: { t in
                        // (The figures posed for this frame, without redrawing the screen.)
                        reelPlayer.exporting = t
                        guard let moment = timeline.at(t) else { return nil }
                        return ReelExporter.Frame(figures: figures([(index: index, clip: clip)]), moment: moment,
                                                  history: { seconds in history(clip, seconds) })
                    }, progress: { done in exporting = (Double(n) + done * 0.97) / Double(targets.count) })
                    if heard { try await ReelSongs.mix(video: picture, music: music, effects: shown.effects, to: target.url) }
                } catch is CancellationError {
                    exportNote = String(localized: "The video was stopped: nothing was saved.")
                    return
                } catch {
                    exportNote = error.localizedDescription
                    return
                }
            }
            exportNote = targets.count == 1 ? String(localized: "Saved \(targets[0].url.lastPathComponent)") : String(localized: "Saved both videos")
            NSWorkspace.shared.activateFileViewerSelecting(targets.map(\.url))
        }
    }

    /// A name a file can have: without the characters a file name can't.
    private static func fileName(_ text: String) -> String {
        let cleaned = text.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "Reel" : cleaned
    }
    #endif

    /// The reel's views of the body, each in its place (`ReelFrame.slots`, as the video lays them out).
    private func reelViews(_ clip: Clip, index: Int, plan: ReelPlan, step: ReelStep?, local: Double, scale: CGFloat, size: CGSize) -> some View {
        // (The body posed once, for every view.)
        let shown = figures([(index: index, clip: clip)])
        return ZStack(alignment: .topLeading) {
            ForEach(Array(ReelFrame.slots(plan).enumerated()), id: \.offset) { _, slot in
                let rect = CGRect(x: slot.rect.minX * scale, y: slot.rect.minY * scale, width: slot.rect.width * scale, height: slot.rect.height * scale)
                let safe = CGRect(x: slot.safe.minX * scale, y: slot.safe.minY * scale, width: slot.safe.width * scale, height: slot.safe.height * scale)
                let shape = RoundedRectangle(cornerRadius: slot.corner * scale, style: .continuous)
                reelStage(clip, index: index, plan: plan, figures: shown, step: step, local: local, scale: scale * slot.markScale, safe: safe,
                          camera: reelCamera(clip, view: slot.camera, zoom: slot.zoom))
                    .frame(width: rect.width, height: rect.height)
                    .clipShape(shape)
                    .overlay {
                        if slot.floating {
                            shape.stroke(Color.white.opacity(0.35), lineWidth: 1.5 * scale)
                            insetHandles(clip, size: size)
                        }
                    }
                    .shadow(color: .black.opacity(slot.floating ? 0.6 : 0), radius: 12 * scale)
                    .offset(x: rect.minX, y: rect.minY)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// The lines between the reel's views: dragged, the views on either side grow and shrink;
    /// double-clicked, back where the layout puts them.
    @ViewBuilder private func splitHandles(_ clip: Clip, plan: ReelPlan, scale: CGFloat) -> some View {
        let has = ReelFrame.splits(plan.angles), slots = ReelFrame.slots(plan)
        let w = ReelFrame.size.width, top = ReelFrame.viewsTop, bottom = ReelFrame.viewsBottom, high = bottom - top, gap: CGFloat = 2
        // (Across: the line between the views side by side; in "three" only the two below.)
        let acrossTop = plan.angles == .three ? (slots.count > 1 ? slots[1].rect.minY : top) : top
        let acrossX = slots.count > 1 ? (plan.angles == .three ? slots[1].rect.maxX : slots[0].rect.maxX) + gap / 2 : 0
        let downY = slots.first.map { $0.rect.maxY + gap / 2 } ?? 0
        ZStack(alignment: .topLeading) {
            if has.across {
                handle(vertical: true, scale: scale, active: splitDrag == 0)
                    .frame(width: 12 * scale, height: (bottom - acrossTop) * scale)
                    .offset(x: (acrossX - 6) * scale, y: acrossTop * scale)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("reelSplits")).onChanged { drag in
                        splitDrag = 0
                        var plan = clip.reel ?? ReelPlan()
                        plan.splitAcross = ReelFrame.kept(Double((drag.location.x / scale - gap / 2) / (w - gap)))
                        clip.reel = plan
                    }.onEnded { _ in splitDrag = nil })
                    .onTapGesture(count: 2) { var plan = clip.reel ?? ReelPlan(); plan.splitAcross = nil; clip.reel = plan }
                    .help(String(localized: "Drag to make the views on either side wider or narrower. Double-click: back to even."))
            }
            if has.down {
                handle(vertical: false, scale: scale, active: splitDrag == 1)
                    .frame(width: w * scale, height: 12 * scale)
                    .offset(x: 0, y: (downY - 6) * scale)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("reelSplits")).onChanged { drag in
                        splitDrag = 1
                        var plan = clip.reel ?? ReelPlan()
                        plan.splitDown = ReelFrame.kept(Double((drag.location.y / scale - top - gap / 2) / (high - gap)))
                        clip.reel = plan
                    }.onEnded { _ in splitDrag = nil })
                    .onTapGesture(count: 2) { var plan = clip.reel ?? ReelPlan(); plan.splitDown = nil; clip.reel = plan }
                    .help(String(localized: "Drag to make the views above and below taller or shorter. Double-click: back to where they started."))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .coordinateSpace(.named("reelSplits"))
    }

    /// A line between two views that can be dragged: clear until hovered or dragged.
    private func handle(vertical: Bool, scale: CGFloat, active: Bool) -> some View {
        ZStack {
            Color.clear.contentShape(Rectangle())
            Capsule()
                .fill(Color.white.opacity(active ? 0.9 : 0.35))
                .frame(width: vertical ? 3 : 34 * scale, height: vertical ? 34 * scale : 3)
        }
        #if os(macOS)
        .onHover { inside in
            if inside { (vertical ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push() } else { NSCursor.pop() }
        }
        #endif
    }

    /// A line of the reel's words dragged: the top line and the title (with the lines under it) move
    /// where they are; the other lines move from where they fall under the title. Points on the reel.
    private func dragWords(_ clip: Clip, _ role: ReelTextRole, _ moved: CGSize?, scale: CGFloat) {
        guard let moved else { wordsDrag = nil; return }
        var plan = clip.reel ?? ReelPlan()
        let now: ReelPoint = switch role {
        case .header: plan.look.top
        case .title: plan.look.words
        default: plan.look.nudge(role)
        }
        let start = wordsDrag?.role == role ? wordsDrag!.start : now
        wordsDrag = (role, start)
        let x = (start.x + moved.width / scale).rounded(), y = (start.y + moved.height / scale).rounded()
        switch role {
        case .header: plan.look.top = ReelPoint(x: min(330, max(0, x)), y: min(600, max(0, y)))
        case .title: plan.look.words = ReelPoint(x: min(330, max(0, x)), y: min(600, max(0, y)))
        default: plan.look.nudges[role] = ReelPoint(x: min(300, max(-300, x)), y: min(560, max(-200, y)))
        }
        clip.reel = plan
    }

    /// The parts of the reel the apps cover (their clock and tabs at the top, likes down the right, the name
    /// and caption at the bottom), shaded, with the clear part outlined.
    private func appsCover(scale: CGFloat) -> some View {
        let safe = ReelFrame.safe
        return ZStack(alignment: .topLeading) {
            Path { path in
                path.addRect(CGRect(origin: .zero, size: CGSize(width: 360 * scale, height: 640 * scale)))
                path.addRect(CGRect(x: safe.minX * scale, y: safe.minY * scale, width: safe.width * scale, height: safe.height * scale))
            }
            .fill(Color.orange.opacity(0.16), style: FillStyle(eoFill: true))
            Rectangle()
                .strokeBorder(Color.orange.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .frame(width: safe.width * scale, height: safe.height * scale)
                .offset(x: safe.minX * scale, y: safe.minY * scale)
            Text("The apps' buttons and caption cover the shaded parts")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.orange)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(Color.black.opacity(0.6), in: Capsule())
                .offset(x: safe.minX * scale, y: (safe.maxY + 6) * scale)
        }
        .allowsHitTesting(false)
    }

    /// On the small view in the corner: a bar along its top to move it, and a corner to size it by.
    private func insetHandles(_ clip: Clip, size: CGSize) -> some View {
        let plan = Binding(get: { clip.reel ?? ReelPlan() }, set: { clip.reel = $0 })
        func handle(_ symbol: String) -> some View {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Color.black.opacity(0.55), in: Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.4)))
                .contentShape(Circle().inset(by: -6))
        }
        return ZStack(alignment: .top) {
            Capsule().fill(Color.white.opacity(0.7))
                .frame(width: 34, height: 5)
                .padding(.vertical, 8).padding(.horizontal, 20)
                .contentShape(Rectangle())
                .gesture(DragGesture(coordinateSpace: .global).onChanged { drag in
                    let start = insetStart ?? plan.wrappedValue.inset
                    insetStart = start
                    var moved = start
                    moved.x += drag.translation.width / max(1, size.width)
                    moved.y += drag.translation.height / max(1, size.height)
                    plan.wrappedValue.inset = moved.kept
                }.onEnded { _ in insetStart = nil })
                .help("Drag to move the small view anywhere on the reel.")
            handle("arrow.up.left.and.arrow.down.right")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(4)
                .gesture(DragGesture(coordinateSpace: .global).onChanged { drag in
                    let start = insetStart ?? plan.wrappedValue.inset
                    insetStart = start
                    // (Sized from its top left corner: its bottom right stays put.)
                    let right = start.x + start.w, bottom = start.y + start.h
                    let w = min(0.66, max(0.2, start.w - drag.translation.width / max(1, size.width)))
                    let h = min(0.66, max(0.14, start.h - drag.translation.height / max(1, size.height)))
                    plan.wrappedValue.inset = ReelRect(x: right - w, y: bottom - h, w: w, h: h).kept
                }.onEnded { _ in insetStart = nil })
                .help("Drag to make the small view bigger or smaller.")
        }
    }

    private func reelStage(_ clip: Clip, index: Int, plan: ReelPlan, figures shown: [StageFigure], step: ReelStep?, local: Double, scale: CGFloat,
                           safe: CGRect, camera: Binding<StageCamera>) -> some View {
        let figure = index == 0 ? "A" : "B"
        return MotionStage(figures: shown, camera: camera, showsCube: false, floor: look.floor,
                           floorTurn: look.courtTurn * .pi / 180, floorSpot: look.courtSpot, court: look.court) { projection in
            AnyView(ReelMarks(projection: projection, step: step, time: local, figure: figure,
                              history: { seconds in history(clip, seconds) }, scale: scale,
                              hand: (grips[index] ?? clip.racketHand ?? .right) == .left ? "LeftHand" : "RightHand", language: plan.language,
                              safe: safe))
        }
        .background(LinearGradient(colors: [Color(red: 0.06, green: 0.09, blue: 0.17), Color(red: 0.01, green: 0.015, blue: 0.035)],
                                   startPoint: .top, endPoint: .bottom))
        .clipped()
    }

    /// A clip's poses over the last `seconds` (with how far it had travelled), for a trail.
    private func history(_ clip: Clip, _ seconds: Double) -> [(pose: Pose3D, shift: Vec3)] {
        let t = now(clip)
        return stride(from: max(clip.trimStart, t - seconds), through: t, by: 1.0 / 60).compactMap { at in
            pose(clip, at: at).map { (pose: $0, shift: travels && reelClip == nil ? travel(clip, at: at) : .zero) }
        }
    }

    /// How far a clip's body had moved across the floor at a time, turned as its pose is.
    private func travel(_ clip: Clip, at time: Double) -> Vec3 {
        var moved = clip.motion?.travel(at: time) ?? .zero
        if faceSame, let first = clip.motion?.motion?.poses.compactMap({ $0 }).first { moved = moved.turned(by: -first.facing) }
        return moved
    }

    /// The docked videos float over the 3D, each where it stood (the top left, one under the other).
    private func float() {
        // (Where they were last, if they've floated before.)
        if videoFramesSaved.isEmpty || videoOrigins.allSatisfy({ $0 == nil }) {
            videoOrigins = [CGPoint(x: 10, y: 52), CGPoint(x: 10, y: 52 + videoWidths[0] * 0.6 + 40)]
        }
        withAnimation(.easeOut(duration: 0.2)) { stageLayout = .videoFloat }
    }

    /// The floating videos' places and sizes, to keep as they change.
    private var videoFrameState: [CGFloat] {
        (0..<2).flatMap { [videoOrigins[$0]?.x ?? -1, videoOrigins[$0]?.y ?? -1, videoWidths[$0], videoHeights[$0] ?? -1] }
    }

    /// The floating videos' places and sizes as they were last (kept between runs).
    private func restoreVideoFrames() {
        guard let data = videoFramesSaved.data(using: .utf8),
              let frames = try? JSONDecoder().decode([[Double]].self, from: data), frames.count == 2 else { return }
        for i in 0..<2 where frames[i].count == 4 {
            videoOrigins[i] = CGPoint(x: frames[i][0], y: frames[i][1])
            videoWidths[i] = max(140, frames[i][2])
            videoHeights[i] = frames[i][3] < 0 ? nil : max(80, frames[i][3])
        }
    }

    /// The floating videos' places and sizes kept (each once it has a place).
    private func keepVideoFrames() {
        guard videoOrigins.contains(where: { $0 != nil }) else { return }
        let frames = (0..<2).map { i -> [Double] in
            guard let o = videoOrigins[i] else { return [] }
            return [Double(o.x), Double(o.y), Double(videoWidths[i]), Double(videoHeights[i] ?? -1)]
        }
        if let data = try? JSONEncoder().encode(frames), let text = String(data: data, encoding: .utf8), text != videoFramesSaved {
            videoFramesSaved = text
        }
    }

    /// A clip's video floating over the stage (a space `size` big): dragged by its bar or by the picture
    /// to anywhere (it's kept on the stage), made bigger or smaller by its bottom-right corner, zoomed in
    /// (pinch, or the buttons) and slid about when zoomed; docked again beside the stage where there's
    /// one stage.
    private func floating(_ item: (index: Int, clip: Clip), in size: CGSize, slot: Int, fills: Bool = false) -> some View {
        let i = item.index
        // (Editing on its video: its controls over it. Filling its pane (side by side, stacked, under the 3D):
        // no bar of its own while edited (the controls have its zoom).)
        let editingHere = fixHeadEditing && fixing == i
        let big = fills, away = false, bar: CGFloat = big && editingHere ? 0 : 22
        let w = big ? size.width : min(videoWidths[i], max(140, size.width - 20))
        let h = big ? max(80, size.height - bar) : min(videoHeights[i] ?? w * 0.6, max(80, size.height - 40)), zoom = videoZooms[i]
        // Where it is: as dragged, else in the top right, one under the other (editing on it: the whole stage).
        let origin = big ? .zero : kept(videoOrigins[i] ?? CGPoint(x: size.width - w - 10, y: 52 + CGFloat(slot) * (h + 32)), width: w, height: h + 22, in: size)
        func zoomed(_ z: CGFloat) {
            let z = min(6, max(1, z))
            videoZooms[i] = z
            videoPans[i] = clampedPan(videoPans[i], zoom: z, width: w, height: h)
        }
        let move = DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { drag in
                guard !big else { return }
                let start = videoDragFrom[i].map { CGPoint(x: $0.width, y: $0.height) } ?? origin
                videoDragFrom[i] = CGSize(width: start.x, height: start.y)
                videoOrigins[i] = kept(CGPoint(x: start.x + drag.translation.width, y: start.y + drag.translation.height), width: w, height: h + 22, in: size)
            }
            .onEnded { _ in videoDragFrom[i] = nil }
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                if !big {
                Capsule().fill(Color.white.opacity(0.5)).frame(width: 28, height: 4)
                Spacer()
                }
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
                if !(loaded.count > 1 && !together) && !big {
                    Button { withAnimation(.easeOut(duration: 0.2)) { stageLayout = .side } } label: { Image(systemName: "pip.enter") }
                        .help("Put the video back beside the 3D.")
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)
            .frame(width: w, height: bar)
            .opacity(bar == 0 ? 0 : 1)
            .background(Color.black.opacity(0.75))
            .contentShape(Rectangle())
            .gesture(move)
            .help("Drag the video by this bar (or by the picture) to put it anywhere over the 3D.")
            ZStack {
                video(item, fixOver: false)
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
                #if DEBUG
                // Fix mode's 3D over the picture, its path's points to drag (above what moves the video).
                fixVideoOverlay(item)
                    .frame(width: w, height: h)
                    .scaleEffect(zoom)
                    .offset(videoPans[i])
                    .frame(width: w, height: h)
                    .clipped()
                #endif
            }
            .frame(width: w, height: h)
            // Editing on it: its controls in a panel floating over the picture, dragged by its handle
            // wherever it's out of the way (kept for next time).
            .overlay(alignment: .topLeading) {
                #if DEBUG
                if editingHere { fixFloatingBar(item.clip, zoom: zoom, zoomed: zoomed, in: CGSize(width: w, height: h)) }
                #endif
            }
            // The corner to make it bigger or smaller.
            .overlay(alignment: .bottomTrailing) {
                if !big {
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
                            let shape = h / w
                            videoWidths[i] = min(max(140, size.width - origin.x - 4), max(140, start + grow))
                            if videoHeights[i] != nil { videoHeights[i] = videoWidths[i] * shape }
                            videoPans[i] = clampedPan(videoPans[i], zoom: videoZooms[i], width: videoWidths[i], height: videoWidths[i] * shape)
                        }
                        .onEnded { _ in videoSizeFrom[i] = nil })
                    .help("Drag this corner (or any other) to make the video bigger or smaller, its shape kept. Drag an edge to change its shape.")
                }
            }
            // Its edges, to change its shape: each dragged moves that side alone.
            .overlay { if !big { videoEdges(i, origin: origin, w: w, h: h, in: size) } }
        }
        .foregroundStyle(.white)
        .background(big ? Color.black : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: big ? 0 : 6, style: .continuous))
        .shadow(radius: big ? 0 : 6)
        .offset(x: origin.x, y: origin.y)
        .opacity(away ? 0 : 1)
        .allowsHitTesting(!away)
    }

    /// The four edges of a floating video's picture, each dragged to move that side alone (the left and top
    /// move the frame too), so its shape changes; the picture fits inside. Double-click one for the
    /// picture's own shape again.
    private func videoEdges(_ i: Int, origin: CGPoint, w: CGFloat, h: CGFloat, in size: CGSize) -> some View {
        let grab: CGFloat = 8
        func edge(_ side: Edge) -> some View {
            let across = side == .leading || side == .trailing
            return Color.clear
                .frame(width: across ? grab : max(0, w - 2 * 32), height: across ? max(0, h - 2 * 32) : grab)
                .contentShape(Rectangle())
                #if os(macOS)
                .onHover { inside in
                    if inside { (across ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push() } else { NSCursor.pop() }
                }
                #endif
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = videoEdgeFrom[i] ?? CGRect(x: origin.x, y: origin.y, width: w, height: h)
                        videoEdgeFrom[i] = start
                        var r = start
                        let dx = drag.translation.width, dy = drag.translation.height
                        switch side {
                        case .trailing: r.size.width = min(size.width - start.minX, max(140, start.width + dx))
                        case .leading:
                            let x = min(start.maxX - 140, max(0, start.minX + dx))
                            r.origin.x = x; r.size.width = start.maxX - x
                        case .bottom: r.size.height = min(size.height - start.minY - 22, max(80, start.height + dy))
                        case .top:
                            let y = min(start.minY + start.height - 80, max(0, start.minY + dy))
                            r.origin.y = y; r.size.height = start.height - (y - start.minY)
                        }
                        videoWidths[i] = r.width
                        videoHeights[i] = r.height
                        videoOrigins[i] = r.origin
                        videoPans[i] = clampedPan(videoPans[i], zoom: videoZooms[i], width: r.width, height: r.height)
                    }
                    .onEnded { _ in videoEdgeFrom[i] = nil })
                .onTapGesture(count: 2) { videoHeights[i] = nil }
                .help("Drag this edge to change the video's shape. Double-click it for the picture's own shape again.")
        }
        // The other three corners (the bottom right has its own handle): dragged, the video's made bigger
        // or smaller, its shape kept, the opposite corner staying put.
        func corner(_ at: Alignment) -> some View {
            let left = at == .topLeading || at == .bottomLeading, top = at == .topLeading || at == .topTrailing
            return Color.clear
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
                #if os(macOS)
                .onHover { inside in if inside { NSCursor.crosshair.push() } else { NSCursor.pop() } }
                #endif
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = videoEdgeFrom[i] ?? CGRect(x: origin.x, y: origin.y, width: w, height: h)
                        videoEdgeFrom[i] = start
                        let shape = start.height / start.width
                        let dx = left ? -drag.translation.width : drag.translation.width
                        let dy = top ? -drag.translation.height : drag.translation.height
                        var width = max(140, start.width + max(dx, dy / shape))
                        // (Kept on the stage, the opposite corner where it was.)
                        width = min(width, left ? start.maxX : size.width - start.minX)
                        width = min(width, (top ? start.maxY : size.height - 22 - start.minY) / shape)
                        let height = width * shape
                        videoWidths[i] = width
                        if videoHeights[i] != nil { videoHeights[i] = height }
                        videoOrigins[i] = CGPoint(x: left ? start.maxX - width : start.minX, y: top ? start.maxY - height : start.minY)
                        videoPans[i] = clampedPan(videoPans[i], zoom: videoZooms[i], width: width, height: height)
                    }
                    .onEnded { _ in videoEdgeFrom[i] = nil })
                .help("Drag this corner to make the video bigger or smaller (its shape kept).")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: at)
        }
        return ZStack {
            corner(.topLeading)
            corner(.topTrailing)
            corner(.bottomLeading)
            edge(.leading).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            edge(.trailing).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            edge(.top).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            edge(.bottom).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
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

    private func video(_ item: (index: Int, clip: Clip), fixOver: Bool = true) -> some View {
        VideoPlayerRepresentable(player: item.clip.engine.player)
            .id(ObjectIdentifier(item.clip))
            #if DEBUG
            .overlay { if fixOver { fixVideoOverlay(item) } }
            #endif
            .overlay(alignment: .topLeading) { letter(item.index).padding(8) }
            .background(Color.black)
    }

    /// Where the other hand holds the racket for a stretch, and how it's turned against it: taken once,
    /// from the body at the stretch's start (kept till what it's taken from changes).
    /// Why the other hand isn't on the racket, in the app's log (each said once a run).
    private static var supportSaid: Set<String> = []
    private static func supportSay(_ why: String) {
        guard !supportSaid.contains(why) else { return }
        supportSaid.insert(why)
        Logger(subsystem: "com.ljworkshop.mimesis", category: "Support").error("Other hand: \(why, privacy: .public)")
    }

    private func supportHold(_ clip: Clip, _ stretch: SupportStretch, side: BodySide, hold: HandGrip) -> SupportHold? {
        let key = "\(ObjectIdentifier(clip))|\(stretch.id)|\(stretch.start)|\(stretch.along ?? -1)|\(side)|\(hold.hashValue)|\(clip.layers.hashValue)|\(clip.racketKeys.hashValue)|\(clip.foundRacket.count)|\(clip.trimStart)"
        if let kept = SupportHolds.kept[key] { return kept }
        guard let character = BodyCharacter.mannequin, let pose = pose(clip, at: stretch.start) else { return nil }
        let t = stretch.start
        let placed = clip.racket(at: t) ?? RacketPlacement.at(t, keys: clip.foundRacket)
        let around = (1...Self.racketSteadying).flatMap { [-Double($0), Double($0)] }.compactMap { self.pose(clip, at: t + $0 / 30) }
        let found = character.supportHold(pose, side: side, hold: hold, placed: placed, edits: clip.edits(at: t), around: around, along: stretch.along)
        if SupportHolds.kept.count > 64 { SupportHolds.kept = [:] }
        SupportHolds.kept[key] = found
        return found
    }

    private func figures(_ items: [(index: Int, clip: Clip)]) -> [StageFigure] {
        var shown: [StageFigure] = items.map { item in
            StageFigure(id: item.index == 0 ? "A" : "B", pose: pose(item.clip), color: Self.colors[item.index],
                               offset: 0, opacity: items.count > 1 && item.index == 1 ? 0.6 : 1,
                               // (In a reel the body stays on its spot, in the middle of the picture.)
                               shift: travels && reelClip == nil ? travel(item.clip) : .zero,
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
            figure.placed = clip.racket(at: t)
            #if DEBUG
            // Being put right: the racket as worked out, not as set by hand over it.
            if fixing == items[at].index, clip.showsFoundRacket, !clip.foundRacket.isEmpty { figure.placed = RacketPlacement.at(t, keys: clip.foundRacket) }
            // (Turned by the rings as they're dragged: at once, before it's worked out again.)
            if fixing == items[at].index, let preview = fixPreview, abs(preview.time - t) < 0.02 { figure.placed = preview.placed }
            // Editing on the video: what's drawn there worked in at once.
            // (Only with Live 3D on: by itself the 3D waits for Make 3D, so editing never bends it.)
            if fixing == items[at].index, fixHeadEditing, fixLive3D { fixLiveApply(&figure, clip) }
            // The racket's own movement: on its own, the body as the AI had it, the hand not holding it.
            if fixing == items[at].index, fixRacketFree, let free = fixFreeAt(clip, t) {
                figure.freeRacket = free
                figure.placed = nil
            }
            #endif
            // (A body set by hand kept as set, the racket fitted to it.)
            figure.placed?.keepsBody = clip.keepsBody
            // A racket only once there's one: found in the video (and shown) or set by hand; or while it's
            // being set by hand, starting from the grip's. Before that the hand grips an empty handle.
            if figure.placed == nil { figure.racket = nil }
            // The poses a frame or more either side, so the racket's turn out of the body is evened out
            // over them and doesn't jump (fewer on a phone, where each costs more).
            if figure.racket != nil {
                figure.around = (1...Self.racketSteadying).flatMap { [-Double($0), Double($0)] }
                    .compactMap { pose(clip, at: t + $0 / 30) }
            }
            // The other hand on the racket, as set for the stretch it's in (eased on and off at its ends).
            if let stretch = clip.supports.at(t) {
                if figure.grip == nil { Self.supportSay("a stretch on the racket at \(String(format: "%.2f", t)) s, but no hand grips (choose Lefty or Righty)") }
                else if figure.racket == nil { Self.supportSay("a stretch on the racket at \(String(format: "%.2f", t)) s, but no racket shown there\(fixHeadEditing ? " (editing on the video hides it)" : "")") }
                else if let side = figure.grip, let hold = figure.racket, supportHold(clip, stretch, side: side, hold: hold) == nil {
                    Self.supportSay("no hold worked out at the stretch's start (\(String(format: "%.2f", stretch.start)) s): no body or racket there")
                }
            }
            if let side = figure.grip, let hold = figure.racket, let stretch = clip.supports.at(t),
               let support = supportHold(clip, stretch, side: side, hold: hold), let character = figure.character {
                figure.support = support
                figure.supportWeight = stretch.weight(at: t)
                figure.supportFingers = character.gesture(stretch.gesture, side: side == .left ? .right : .left, grip: side)
            }
            figure.look = clip.racketLook
            // (The same look everywhere: the 3D, a reel, its video.)
            figure.skin = look.skin
            if let hex = look.color(figure.id == "A" ? 0 : 1) { figure.tint = ReelPanel.color(hex) }
            if let hex = look.lineColor(figure.id == "A" ? 0 : 1) { figure.gridColor = ReelPanel.color(hex) }
            figure.gridDensity = look.density
            figure.gridLine = look.line
            // The point being set by hand: marked, and the close-up turns round it.
            if let index = fixing, figure.id == (index == 0 ? "A" : "B") {
                figure.marked = fixPick == StageEditing.racket ? nil : bodyPoint
                figure.moving = racketMoving
                var unset = clip.hold
                unset.fingers = [:]
                figure.unsetHold = unset
            }
            return figure
        }
        .flatMap { figure -> [StageFigure] in
            // The body as found, faint, behind the one set by hand.
            guard showsGhost, let index = fixing, figure.id == (index == 0 ? "A" : "B") else { return [figure] }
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
        #if DEBUG
        // Fix mode: the body faint along the swing.
        shown += fixGhosts(items)
        #endif
        return shown
    }

    // MARK: Over the stage

    /// The views on the left, the options on the right: with their names where there's room, as icons
    /// where there isn't.
    private var controls: some View {
        // (Named where there's room, else icons; narrower still (the Fix panel open beside it): wrapped onto
        // more rows within the stage, never running on under the panel.)
        ViewThatFits(in: .horizontal) {
            controlRow(named: true)
            controlRow(named: false)
            controlWrapped
        }
        .foregroundStyle(.white)
    }

    private func controlRow(named: Bool) -> some View {
        HStack(spacing: 6) {
            viewPicker
            Spacer(minLength: 0)
            controlButtons(named: named)
        }
    }

    /// The bar wrapped: the views on top, the buttons on as many rows under it as they need (right-aligned),
    /// where even the icons don't fit on one line (the Fix panel open beside a narrow stage).
    private var controlWrapped: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack { viewPicker; Spacer(minLength: 0) }
            WrapLayout(spacing: 6) { controlButtons(named: false) }
        }
    }

    /// The bar over the video alone (2D): its buttons, without the 3D's front-side-top views, at the right
    /// (clear of the editing panel, at the top left); wrapped where they don't fit on a line.
    private var controls2D: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { controlButtons(named: true) }
            HStack(spacing: 6) { controlButtons(named: false) }
            WrapLayout(spacing: 6) { controlButtons(named: false) }
        }
        .foregroundStyle(.white)
    }

    /// Front, side, behind, top, ¾.
    private var viewPicker: some View {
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
    }

    /// The bar's buttons, named or as icons.
    @ViewBuilder private func controlButtons(named: Bool) -> some View {
            #if os(iOS)
            Button { slides.toggle() } label: { Label(named ? "Slide" : "", systemImage: "arrow.up.and.down.and.arrow.left.and.right") }
                .buttonStyle(ChipStyle(active: slides))
                .fixedSize()
                .help("Dragging slides the view (to bring a body to the middle) instead of turning round it. On a Mac: Shift-drag.")
            #endif
            Button { showsLayouts = true } label: { Label(named ? "Views" : "", systemImage: stageLayout.icon) }
                .buttonStyle(ChipStyle(active: true))
                .popover(isPresented: $showsLayouts, arrowEdge: .bottom) { layoutChooser }
                .fixedSize()
                .help("How the video and the 3D share the space: side by side, stacked, the video floating, the 3D floating, or two views of the 3D. Now: \(stageLayout.name.lowercased()).")
            Button { showsLook.toggle() } label: {
                Label(named ? "Mannequin" : "", systemImage: "figure.stand")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Color.white.opacity(showsLook ? 0.16 : 0.08), in: Capsule())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .popover(isPresented: $showsLook, arrowEdge: .bottom) {
                MannequinPanel(look: $look, bodies: loaded.count, usual: Self.colors)
                    .padding(14)
                    .frame(width: 290)
            }
            .help("How the mannequins look (grid, mocap suit, clay, x-ray, chrome, solid; each one's colour; the grid's colour, size and lines) and what they stand on, facing which way. The same in a reel and its video.")
            if loaded.count > 1 {
                Menu {
                    ForEach(loaded, id: \.index) { item in
                        Button("Reel from \(item.index == 0 ? "A" : "B")") { openReel(item.index) }
                    }
                } label: {
                    Label(named ? "Reel" : "", systemImage: "film.stack")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(Theme.accent.opacity(0.85), in: Capsule())
                }
                .menuStyle(.button)
            .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Make an upright reel from a clip's 3D: steps with 3D titles, and rings, arrows and lines that follow the body.")
            } else if let item = loaded.first {
                Button { openReel(item.index) } label: { Label(named ? "Reel" : "", systemImage: "film.stack") }
                    .buttonStyle(ChipStyle(active: true))
                    .fixedSize()
                    .help("Make an upright reel from this clip's 3D: steps with 3D titles, and rings, arrows and lines that follow the body.")
            }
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
            Button { if loaded.contains(where: { hasEdits($0.clip) }) { fixAsk = .findBody } else { trackAgain() } } label: { Label(named ? "Again" : "", systemImage: "arrow.clockwise") }
                .buttonStyle(ChipStyle(active: false))
                .fixedSize()
                .disabled(loaded.contains { if case .preparing = $0.clip.motion?.state { true } else { false } })
                .help("Make the bodies in 3D again from the videos, as from new (with GEM-X, a few minutes for a few seconds of video). Every edit is cleared (the racket's and the body's; ⌘Z brings them back). What was there before is replaced when the project is saved.")
            #endif
            #if DEBUG
            let fixable = loaded.filter { !$0.clip.racketSeen.isEmpty }
            if !fixable.isEmpty && reelClip == nil {
                Button {
                    if fixing != nil {
                        endFix()
                    } else if let last = fixable.last {
                        fixing = last.index
                        showsJoints = jointsByDefault
                        fixBodyWorkedIn(last.clip)
                        resolveRacket()
                    }
                } label: { Label(named ? "Fix" : "", systemImage: "checkmark.seal") }
                    .buttonStyle(ChipStyle(active: fixing != nil))
                    .fixedSize()
                    .help("Fix mode (debug builds only): put the racket found right by hand, frame by frame. Take the right one of each frame's choices, leave out what isn't the racket, show its head where it's a blur. Each mark is kept with the video as a label to train on.")
                if let index = fixing, comparison.clips.indices.contains(index) {
                    let clip = comparison.clips[index]
                    if fixWorking { ProgressView().controlSize(.mini).help("Working the racket out…") }
                }
            }
            #endif
            if RacketFinder.available {
                if finding != nil {
                    Button { findTask?.cancel() } label: { Label(named ? "Stop" : "", systemImage: "stop.circle") }
                        .buttonStyle(ChipStyle(active: true))
                        .fixedSize()
                        .help("Stop finding the racket in the video: what was found before stays.")
                } else {
                    Button { if racketFindable.contains(where: { hasEdits($0.clip) }) { fixAsk = .findRacket } else { findRacket() } } label: { Label(named ? "Find racket" : "", systemImage: "viewfinder") }
                        .buttonStyle(ChipStyle(active: false))
                        .fixedSize()
                        .disabled(racketFindable.isEmpty)
                        .help(racketFindable.isEmpty
                              ? "Find the racket in the video: first find the body in 3D."
                              : "Find the racket in the video and set it, every frame, as it's seen: the way it points, how far it leans towards or away from the camera and, where its strings show, which way they face. Every edit is cleared first (the racket's and the body's; ⌘Z brings them back); then it opens Edit on video. About 10 seconds for each second of video.")
                }
                let found = loaded.filter { !$0.clip.foundRacket.isEmpty }
                if !found.isEmpty {
                    let shown = found.contains { $0.clip.showsFoundRacket }
                    Button {
                        for item in found { item.clip.showsFoundRacket = !shown }
                    } label: { Label(named ? "Racket" : "", systemImage: shown ? "eye" : "eye.slash") }
                        .buttonStyle(ChipStyle(active: shown))
                        .fixedSize()
                        .help(shown ? "Hide the racket found in the video (any you set by hand still shows)."
                                    : "Show the racket found in the video (what you set by hand shows over it).")
                }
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
            if cameraMoving[item.index] && item.clip.motion == nil {
                return "\(name): the camera moves in this video, so it can't be made 3D. For 3D, keep the phone still while filming: on a stand, a tripod or propped up."
            }
            if cameraChecking[item.index] && item.clip.motion == nil { return "Checking that \(name)'s camera stays still…" }
            switch item.clip.motion?.state {
            case .preparing(let done)?: return "Finding \(name)'s body in 3D… \(Int(done * 100)) %"
            case .failed(let why)?: return "\(name): \(why)"
            default:
                if let finding, finding.index == item.index { return "Finding \(name)'s racket in the video… \(Int(finding.done * 100)) %" }
                return nil
            }
        } + (findNote.map { [$0] } ?? [])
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

/// A small round button on the reel's bar.
private struct ReelBarButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.6 : 0.9))
            .frame(width: 26, height: 26)
            .background(Color.white.opacity(configuration.isPressed ? 0.22 : 0.12), in: Circle())
            .contentShape(Circle())
    }
}

#if DEBUG
/// What Fix mode works out once and keeps while scrubbing (not watched: changing it redraws nothing).
final class FixCache {
    var assets: [URL: AVURLAsset] = [:]
    var ghosts: [String: [(number: Int, choice: RacketSolve.Choice, head: SIMD3<Float>, grip: SIMD3<Float>)]] = [:]
    var pivots: [String: (grip: SIMD3<Float>, along: SIMD3<Float>, face: SIMD3<Float>, across: SIMD3<Float>)] = [:]
}
#endif

/// Restores the floating videos' places and sizes when the stage appears, and keeps them as they change.
private struct KeptFrames: ViewModifier {
    let state: [CGFloat]
    let restore: () -> Void
    let keep: () -> Void
    func body(content: Content) -> some View {
        content
            .onAppear(perform: restore)
            .onChange(of: state) { _, _ in keep() }
    }
}

/// The other hand's holds on the racket, worked out once each (`StagePane.supportHold`).
@MainActor private enum SupportHolds {
    static var kept: [String: SupportHold?] = [:]
}
