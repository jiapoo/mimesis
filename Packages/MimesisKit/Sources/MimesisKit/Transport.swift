import AreteMedia
import SwiftUI

/// The controls at the bottom, laid out as in Arete's player, in two parts:
/// - `.timeline`: the time, a progress bar for the whole clip and the frame ruler, from edge to edge,
///   see-through over the bottom of the videos;
/// - `.bar`: a solid bar under the videos with every button in one row: the clip's own tools on the
///   left, play in the middle, draw, undo and speed on the right.
struct Transport: View {
    enum Part { case timeline, bar }

    let comparison: Comparison
    let part: Part
    /// More controls at the end of the bar (an iPhone's layout and menu: it has no top bar).
    var extras: AnyView?
    /// The segments' sidebar is showing (it has each clip's tools, so the bar leaves them out), and the
    /// button that shows or hides it.
    var sidebarShown = false
    var onSidebar: () -> Void = {}
    /// The snapshot's box is up (the camera then takes it), and what the camera does: put the box up,
    /// take what's in it, or put the box away.
    var framing = false
    var onFrame: () -> Void = {}
    var onSnapshot: () -> Void = {}
    var onCancelFrame: () -> Void = {}
    @Environment(Library.self) private var library
    @State private var showingVolume = false
    @State private var showingSpeed = false
    @State private var showingClipTools = false
    @State private var barWidth: CGFloat = 0

    /// An iPhone: everything a little smaller, so the videos keep the height.
    private var compact: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone
        #else
        false
        #endif
    }

    var body: some View {
        switch part {
        case .timeline: timeline
        case .bar: bar
        }
    }

    // MARK: - The timeline

    private var timeline: some View {
        VStack(spacing: 2) {
            if comparison.linked {
                // Linked: how far from sync, the phase, and B's pace in it.
                Text(linkedStatus)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(Color.black.opacity(0.45), in: Capsule())
            }
            marks
            ruler(compact: compact)
        }
        .padding(.horizontal, 14)
        .padding(.top, compact ? 4 : 18)
        .padding(.bottom, compact ? 2 : 8)
        // A soft shade from below, so the timeline reads over a bright video.
        .background(
            LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false))
        // The whole strip takes its touches, gaps and edges included: a touch that just misses the bar
        // or the ruler must not land on the clip underneath (selecting it, or stepping its frames).
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { _ in })
        .onTapGesture {}
        .disabled(comparison.focused == nil)
    }

    // MARK: - The bar

    private var bar: some View {
        HStack(spacing: 8) {
            // Left: which clip, and its own tools.
            HStack(spacing: 6) {
                // Far left: the segments (the chosen one's name; shows or hides their sidebar).
                segmentButton
                focusPicker
                // (The overlay's own controls are over the picture: the bar is the same in every layout.)
                if let clip = comparison.selected {
                    // In, Out, Sync and Speed, where the bar is wide enough for them (with the sidebar
                    // open too: it has them, but they're nearer the hand here). Where it isn't (an
                    // iPhone; set, they grow: "In 1.27 ✕"), one button opens them, unless the sidebar
                    // is there to do it.
                    if !compact && barWidth >= 880 {
                        ClipTools(clip: clip, comparison: comparison)
                    } else if !sidebarShown {
                        clipToolsButton(clip)
                    }
                }
            }
            Spacer(minLength: 6)
            // Middle: play.
            HStack(spacing: 8) {
                RoundButton(symbol: "backward.frame.fill", size: compact ? 30 : 32) { comparison.step(-1) }
                    .help("One frame back (,)")
                playButton(size: compact ? 34 : 42)
                RoundButton(symbol: "forward.frame.fill", size: compact ? 30 : 32) { comparison.step(1) }
                    .help("One frame forward (.)")
            }
            Spacer(minLength: 6)
            // Right: loop, snapshot, draw, undo, speed.
            HStack(spacing: 8) {
                RoundButton(symbol: comparison.loops ? "repeat" : "arrow.right.to.line", active: comparison.loops, size: compact ? 30 : 32) {
                    comparison.loops.toggle()
                }
                .help(comparison.loops ? "Looping: at the end, play goes back to the start and on. Click to stop at the end instead (⌥L)."
                      : "Play stops at the end. Click to loop: back to the start and on (⌥L).")
                // A snapshot in two clicks: the first puts up a box to choose what to keep, the
                // second (the camera) keeps what's inside it.
                if framing {
                    RoundButton(symbol: "xmark", size: compact ? 30 : 32, action: onCancelFrame)
                        .help("No snapshot: put the box away (Esc). The box starts here again next time.")
                    RoundButton(symbol: "camera", active: true, size: compact ? 30 : 32, action: onSnapshot)
                        .help("Take the snapshot: keeps what's inside the box, exactly as it is on screen (Return or F). It's listed in the sidebar, goes into the report and can be saved as a picture.")
                } else {
                    RoundButton(symbol: "camera.viewfinder", size: compact ? 30 : 32, action: onFrame)
                        .help("Snapshot (F): puts a box over the clips to choose what to keep (where it was last time): drag it, or its eight handles. Then click the camera to take it.")
                }
                // The one Draw button: draws on every clip on screen.
                RoundButton(symbol: "pencil.tip.crop.circle", active: comparison.drawing != nil, size: compact ? 30 : 32) {
                    comparison.toggleDrawingBoth()
                }
                .help("Draw on the clips: lines, arrows, circles and angles on the frames on screen (D)")
                // Undo and redo are in the top bar; an iPhone has none, so they're here.
                if compact { UndoButtons(comparison: comparison, size: 30) }
                volumeControl
                speedSlider
                if let extras { extras }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, compact ? 3 : 7)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { barWidth = $0 }
        .background(Theme.card)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
        .disabled(comparison.focused == nil)
    }

    /// In, Out, Sync and Speed for the chosen clip, behind one button (crimson once any is set).
    private func clipToolsButton(_ clip: Clip) -> some View {
        let set = clip.trimStart > 0 || clip.trimEnd != nil || !clip.syncs.isEmpty || clip.speed != nil
        return Button { showingClipTools.toggle() } label: {
            Image(systemName: "scissors")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(set ? Theme.onAccent : .white)
                .frame(width: 36, height: 28)
                .background(set ? Theme.accent : Theme.raised, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("In, Out, sync points and speed for the chosen clip")
        .popover(isPresented: $showingClipTools, arrowEdge: .bottom) {
            ClipTools(clip: clip, comparison: comparison)
                .padding(10)
                .background(Theme.card)
                .preferredColorScheme(.dark)
                .presentationCompactAdaptation(.popover)
        }
    }

    private var segmentButton: some View {
        Button(action: onSidebar) {
            HStack(spacing: 5) {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 11, weight: .semibold))
                if !compact {
                    Text(comparison.segment.name)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .frame(maxWidth: 110)
                        .fixedSize()
                } else if comparison.segments.count > 1 {
                    Text("\(comparison.segmentIndex + 1)/\(comparison.segments.count)")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                }
            }
            .foregroundStyle(sidebarShown ? Theme.onAccent : .white)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(sidebarShown ? Theme.accent : Theme.raised, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("Segments (⌃⌘S): show or hide the sidebar with the list of segments, each clip's In/Out, sync points and speed, the drawings and notes")
    }

    /// Which clip the controls drive: A, B, or A+B: linked, both playing and stepping together, lined up
    /// at their sync points (L). Tapping a clip picks it too.
    @ViewBuilder private var focusPicker: some View {
        let both = comparison.canLink
        HStack(spacing: 2) {
            option("A", on: !comparison.linked && comparison.focused === comparison.clips[0],
                   shown: both || comparison.clips[0].isLoaded) { select(0) }
                .help("Clip A: the tools, timeline and play button are for A (Tab)")
            if both {
                Button { comparison.linked = true } label: {
                    HStack(spacing: 3) {
                        Text("A")
                        Image(systemName: "link").font(.system(size: 9, weight: .bold))
                        Text("B")
                    }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(comparison.linked ? Theme.onAccent : Color.white.opacity(0.7))
                    .padding(.horizontal, 8)
                    .frame(minHeight: 26)
                    .background(comparison.linked ? Theme.accent : .clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("A+B, linked: both play and step together, lined up at their sync points (L)")
            }
            option("B", on: !comparison.linked && comparison.focused === comparison.clips[1],
                   shown: both || comparison.clips[1].isLoaded) { select(1) }
                .help("Clip B: the tools, timeline and play button are for B (Tab)")
        }
        .padding(2)
        .background(Theme.raised, in: Capsule())
        .fixedSize()
        .help("Which clip the tools and timeline are for (Tab)")
    }

    @ViewBuilder
    private func option(_ title: String, on: Bool, shown: Bool, action: @escaping () -> Void) -> some View {
        if shown {
            Button(action: action) {
                Text(title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(on ? Theme.onAccent : Color.white.opacity(0.7))
                    .frame(minWidth: 26, minHeight: 26)
                    .background(on ? Theme.accent : .clear, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private func select(_ index: Int) {
        comparison.linked = false
        switch comparison.layout {
        case .left, .right: comparison.layout = index == 0 ? .left : .right
        default: comparison.focus = index
        }
    }

    private func playButton(size: CGFloat) -> some View {
        Button { comparison.togglePlay() } label: {
            Image(systemName: comparison.anyPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.38, weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: size, height: size)
                .background(Theme.accent, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Play / pause (Space)")
    }

    /// The clip on the ruler and its marks: the focused one; linked, the one that runs to the end of the
    /// span (the longer one), so the ruler never stops short.
    private var rulerClip: Clip? { comparison.linked ? comparison.lead : comparison.focused }

    /// The stretch of the ruler's clip that the ruler shows: all of it, or, linked, only its share of
    /// the segment (In to Out). Nothing outside can be reached then, so there's nothing there to drag to.
    private var rulerSpan: ClosedRange<Double>? {
        guard let clip = rulerClip, clip.engine.duration > 0 else { return nil }
        guard comparison.linked else { return 0...clip.engine.duration }
        let range = comparison.range
        let start = comparison.clipTime(clip, at: range.lowerBound), end = comparison.clipTime(clip, at: range.upperBound)
        return start...max(start + 0.01, end)
    }

    /// A strip over the ruler's progress bar: diamonds for sync points, dots for drawings. Tap one to go there.
    @ViewBuilder private var marks: some View {
        if let clip = rulerClip, let span = rulerSpan {
            let origin = span.lowerBound, duration = span.upperBound - span.lowerBound
            let inside = { (t: Double) in t >= span.lowerBound - 0.001 && t <= span.upperBound + 0.001 }
            let drawingTimes = Array(Set(clip.drawings.filter { !$0.always }.map { ($0.time * 100).rounded() / 100 })).sorted()
            GeometryReader { space in
                let x = { (t: Double) in CGFloat((t - origin) / duration) * space.size.width }
                ZStack(alignment: .topLeading) {
                    // Tagged moments: small yellow tags.
                    ForEach((clip.url.flatMap { library.entry(for: $0)?.tags } ?? []).filter { inside($0.time) }) { tag in
                        markButton(at: tag.time, clip: clip) {
                            Image(systemName: "tag.fill").font(.system(size: 8))
                                .foregroundStyle(Color(red: 1, green: 0.84, blue: 0.2))
                        }
                        .position(x: x(tag.time), y: 7)
                        .help(tag.label)
                    }
                    // Notes pinned to frames.
                    ForEach(clip.notes.filter { inside($0.time) }) { note in
                        markButton(at: note.time, clip: clip) {
                            Image(systemName: "text.bubble.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(Color(red: 1, green: 0.84, blue: 0.2))
                                .shadow(color: .black.opacity(0.6), radius: 1)
                        }
                        .position(x: x(note.time), y: 7)
                        .help(note.text)
                    }
                    // Frames with drawings: a pencil mark in the drawing's colour.
                    ForEach(drawingTimes.filter(inside), id: \.self) { t in
                        markButton(at: t, clip: clip) {
                            Image(systemName: "pencil.tip")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(drawingColor(clip, at: t))
                                .shadow(color: .black.opacity(0.6), radius: 1)
                        }
                        .position(x: x(t), y: 7)
                        .help("This frame has drawings: tap to go there")
                    }
                    // Fix mode: the frames the solver's unsure of (orange ticks), and the frames put right by
                    // hand (diamonds: drawn or chosen, accent; wrong, red; the strings twisted, a ring).
                    if let fix = comparison.clips.first(where: \.fixShown) {
                        let on = { (t: Double) -> Double in
                            fix === clip || !comparison.linked ? t : comparison.clipTime(clip, at: comparison.linkedTime(of: fix, at: t))
                        }
                        ForEach(fix.fixUnsure.map(on).filter(inside), id: \.self) { t in
                            Rectangle().fill(Color.orange).frame(width: 1.5, height: 9)
                                .position(x: x(t), y: 9)
                                .allowsHitTesting(false)
                        }
                        ForEach(Array(fix.racketMarks.enumerated()).filter { m in
                            if case .smooth = m.element.kind { return false }
                            return inside(on(m.element.time))
                        }, id: \.offset) { _, mark in
                            markButton(at: mark.time, clip: fix) {
                                switch mark.kind {
                                case .twist: Image(systemName: "circle").font(.system(size: 7, weight: .bold)).foregroundStyle(Color.cyan)
                                case .wrong: Image(systemName: "xmark").font(.system(size: 7, weight: .bold)).foregroundStyle(Color.red)
                                default: Image(systemName: "circle.fill").font(.system(size: 5)).foregroundStyle(Color.white.opacity(0.8))
                                }
                            }
                            .position(x: x(on(mark.time)), y: 7)
                            .help({
                                switch mark.kind {
                                case .twist: return "The racket's strings turned here by hand: tap to go there"
                                case .wrong: return "Marked not the racket here: tap to go there"
                                case .aim: return "The racket drawn here: tap to go there"
                                case .head: return "The racket's head shown here: tap to go there"
                                case .choice: return "The racket's way chosen here: tap to go there"
                                case .smooth: return "The racket smoothed from here to the next key"
                                }
                            }())
                        }
                    }
                    // Fix mode: the racket's keys (bigger diamonds, the accent colour).
                    if let fix = comparison.clips.first(where: \.fixShown) {
                        let on = { (t: Double) -> Double in
                            fix === clip || !comparison.linked ? t : comparison.clipTime(clip, at: comparison.linkedTime(of: fix, at: t))
                        }
                        // (Frames where only joints are set by hand in Fix: an outline diamond.)
                        let bodyTimes: [Double] = {
                            var seen: [Double] = []
                            for layer in fix.layers where layer.on {
                                for span in layer.spans where span.ownEnds {
                                    for t in span.times where !fix.racketKeys.contains(where: { abs($0.time - t) < 0.017 }) && !seen.contains(where: { abs($0 - t) < 0.017 }) {
                                        seen.append(t)
                                    }
                                }
                            }
                            return seen
                        }()
                        ForEach(bodyTimes.filter { inside(on($0)) }, id: \.self) { t in
                            markButton(at: t, clip: fix) {
                                Image(systemName: "diamond").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.accent)
                            }
                            .position(x: x(on(t)), y: 7)
                            .help("Joints set by hand here (Fix): tap to go there")
                        }
                        // (Put right on the video, not applied yet: orange.)
                        ForEach(fix.fixDrafts.filter { inside(on($0)) }, id: \.self) { t in
                            markButton(at: t, clip: fix) {
                                Image(systemName: "diamond.fill").font(.system(size: 10)).foregroundStyle(Color.orange)
                            }
                            .position(x: x(on(t)), y: 7)
                            .help("The racket put right on the video here, not applied yet: tap to go there")
                        }
                        ForEach(fix.racketKeys.map(\.time).filter { inside(on($0)) }, id: \.self) { t in
                            markButton(at: t, clip: fix) {
                                Image(systemName: "diamond.fill").font(.system(size: 10)).foregroundStyle(Theme.accent)
                                    .overlay(Image(systemName: "diamond").font(.system(size: 10)).foregroundStyle(.white.opacity(0.6)))
                            }
                            .position(x: x(on(t)), y: 7)
                            .help("A key of the racket: tap to go there")
                        }
                    }
                    ForEach(Array(clip.syncs.enumerated()).filter { inside($0.element) }, id: \.offset) { index, t in
                        SyncDiamond(
                            clip: clip, index: index, width: space.size.width, movable: !comparison.linked,
                            onJump: { jump(to: t, clip: clip) })
                        .position(x: x(t), y: 7)
                    }
                }
            }
            .frame(height: 14)
            .help("Sync points, tags and drawings: tap one to go there")
        }
    }

    private func drawingColor(_ clip: Clip, at time: Double) -> Color {
        clip.drawings.first { abs($0.time - time) < 0.006 }?.resolvedColor.solid.color ?? .white
    }

    private func jump(to time: Double, clip: Clip) {
        if comparison.linked {
            comparison.pause()
            let u = comparison.linkedTime(of: clip, at: time)
            Task { await comparison.seek(to: u) }
        } else {
            clip.engine.pause()
            Task { await clip.engine.seekToTime(time) }
        }
    }

    private func markButton(at time: Double, clip: Clip, @ViewBuilder label: () -> some View) -> some View {
        Button {
            jump(to: time, clip: clip)
        } label: {
            label().frame(width: 22, height: 14).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// AreteMedia's FrameRulerTimeline, styled as in Arete's player.
    @ViewBuilder private func ruler(compact: Bool) -> some View {
        if comparison.linked, let lead = rulerClip, let span = rulerSpan {
            // The longer clip's own frames, from its In to its Out only: the ruler is the segment, and
            // there's nothing outside it to drag to. A seek on it moves the shared timeline, so the other
            // clip follows.
            areteRuler(
                compact: compact,
                currentTime: min(max(lead.engine.currentTime - span.lowerBound, 0), span.upperBound - span.lowerBound),
                duration: span.upperBound - span.lowerBound,
                fps: lead.engine.fps,
                onSeek: { t in comparison.scrub(to: comparison.linkedTime(of: lead, at: t + span.lowerBound)) },
                onDraggingChanged: { dragging in
                    if dragging {
                        comparison.pause()
                    } else {
                        Task { await comparison.seek(to: comparison.position) }
                    }
                })
        } else if let clip = comparison.focused {
            let engine = clip.engine
            areteRuler(
                compact: compact,
                currentTime: engine.currentTime,
                duration: engine.duration,
                fps: engine.fps,
                onSeek: { engine.seekFast($0) },
                trimStart: clip.trimStart > 0 || clip.trimEnd != nil ? clip.trimStart : nil,
                trimEnd: clip.trimStart > 0 || clip.trimEnd != nil ? clip.end : nil,
                onDraggingChanged: { dragging in
                    if dragging { engine.pause() } else { engine.finalizeAfterScrub() }
                })
        } else {
            areteRuler(compact: compact, currentTime: 0, duration: 1, fps: 30, onSeek: { _ in })
        }
    }

    /// "Take 1 · 0.42 s · phase 2 of 3 · B at 0.82×"
    private var linkedStatus: String {
        var parts = [comparison.segment.name, clock(max(0, comparison.position - comparison.range.lowerBound))]
        if let section = comparison.section {
            parts.append(String(localized: "phase \(section.index) of \(section.count)"))
        }
        // Whichever clip is being slowed (or sped up) to match, and by how much, where the playhead is.
        for (letter, clip) in zip(["A", "B"], comparison.clips) {
            let pace = (comparison.pace(of: clip) * 100).rounded() / 100
            if abs(pace - 1) > 0.005 { parts.append("\(letter) at \(speedText(pace))") }
        }
        return parts.joined(separator: "  ·  ")
    }

    /// The clips on screen: what the sound control turns up, down or off.
    private var heard: [Clip] { comparison.shown }
    private var muted: Bool { heard.allSatisfy(\.engine.isMuted) }
    private var volume: Double { heard.isEmpty ? 1 : Double(heard.map(\.engine.volume).reduce(0, +)) / Double(heard.count) }

    /// The sound: a speaker to turn it on or off, and how loud (a slider beside it; on an iPhone, in
    /// a small panel from the speaker, held).
    @ViewBuilder private var volumeControl: some View {
        if !heard.isEmpty {
            let level = Binding<Double>(get: { muted ? 0 : volume }, set: { value in
                for clip in heard {
                    clip.engine.volume = Float(value)
                    clip.engine.isMuted = value < 0.01
                }
            })
            HStack(spacing: 4) {
                RoundButton(symbol: muted ? "speaker.slash.fill" : volume < 0.4 ? "speaker.wave.1.fill" : "speaker.wave.2.fill",
                            active: !muted, size: compact ? 30 : 32) {
                    if compact { showingVolume = true } else { toggleSound() }
                }
                .help(compact ? "The sound: on or off, and how loud." : muted ? "The sound is off. Click to hear \(heard.count > 1 ? "the videos" : "the video")." : "Click to turn the sound off.")
                .popover(isPresented: $showingVolume, arrowEdge: .bottom) {
                    HStack(spacing: 10) {
                        Button { toggleSound() } label: { Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill") }
                            .help(muted ? "Turn the sound on." : "Turn the sound off.")
                        Slider(value: level, in: 0...1).frame(width: 160)
                            .help("How loud.")
                    }
                    .padding(12)
                    .presentationCompactAdaptation(.popover)
                }
                if !compact {
                    Slider(value: level, in: 0...1)
                        .frame(width: 80)
                        .controlSize(.small)
                        .help("How loud \(heard.count > 1 ? "the videos are" : "the video is").")
                }
            }
        }
    }

    /// The sound on (at least a little loud) or off, for the clips on screen.
    private func toggleSound() {
        let on = muted
        for clip in heard {
            clip.engine.isMuted = !on
            if on && clip.engine.volume < 0.05 { clip.engine.volume = 1 }
        }
    }

    private var speed: Double {
        comparison.linked ? comparison.linkedSpeed : Double(comparison.focused?.engine.playbackSpeed ?? 1)
    }

    /// Playback speed: a small button showing it, which opens Arete's vertical slider (0.1× to 2×, in
    /// steps of 0.1×).
    private var speedSlider: some View {
        Button { showingSpeed.toggle() } label: {
            Text(speedText(speed))
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(abs(speed - 1) < 0.001 ? Color.white : Theme.onAccent)
                .frame(minWidth: 44, minHeight: compact ? 30 : 32)
                .background(abs(speed - 1) < 0.001 ? Theme.raised : Theme.accent, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Playback speed (X slower, C faster, Z back to 1×)")
        .popover(isPresented: $showingSpeed, arrowEdge: .bottom) {
            // Arete's own speed slider: the speed on top, notches at 0.1, 0.5, 1, 1.5 and 2×.
            VerticalSpeedSlider(speed: Float(speed), accent: Theme.accent) { setSpeed(Double($0)) }
                .padding(6)
            .presentationCompactAdaptation(.popover)
        }
    }

    private func setSpeed(_ value: Double) {
        if comparison.linked {
            comparison.linkedSpeed = value
        } else {
            comparison.focused?.engine.playbackSpeed = Float(value)
        }
    }
}

/// AreteMedia's frame ruler with Arete's player look: white ticks on a dark translucent bar,
/// the overall progress bar above it, and the playhead, time and trim in the accent.
@MainActor
private func areteRuler(
    compact: Bool = false,
    currentTime: TimeInterval, duration: TimeInterval, fps: Float,
    onSeek: @escaping (TimeInterval) -> Void,
    trimStart: TimeInterval? = nil, trimEnd: TimeInterval? = nil,
    onDraggingChanged: ((Bool) -> Void)? = nil
) -> some View {
    FrameRulerTimeline(
        currentTime: currentTime, duration: duration, fps: fps, onSeek: onSeek,
        trimStart: trimStart, trimEnd: trimEnd,
        majorTickHeight: compact ? 22 : 36, mediumTickHeight: compact ? 15 : 24, minorTickHeight: compact ? 9 : 14,
        tickSpacing: 14,
        majorLineWidth: 3.0, mediumLineWidth: 1.8, minorLineWidth: 1.2,
        showProgressBar: true,
        cornerRadius: 12,
        majorColor: .white, mediumColor: .white.opacity(0.88), minorColor: .white.opacity(0.72),
        backgroundFill: .black.opacity(0.28),
        timeCurrentColor: Theme.accent, progressFillColor: Theme.accent.opacity(0.45),
        progressDotColor: Theme.accent, accent: Theme.accent,
        onDraggingChanged: onDraggingChanged)
        .foregroundStyle(Color.white)
}

/// A sync point over the ruler: tap to go there; drag sideways to move it (not while linked),
/// a frame at a time, never past its neighbours or out of the trim. The clip shows the frame as it moves.
private struct SyncDiamond: View {
    let clip: Clip
    let index: Int
    let width: CGFloat
    let movable: Bool
    let onJump: () -> Void

    @State private var from: Double?

    var body: some View {
        Image(systemName: "diamond.fill")
            .font(.system(size: from == nil ? 10 : 13))
            .foregroundStyle(Theme.accent)
            .frame(width: 22, height: 14)
            .contentShape(Rectangle())
            .onTapGesture(perform: onJump)
            // Right-click (Mac) or press and hold (iPhone, iPad): remove it.
            .contextMenu {
                Button("Go to sync point", systemImage: "arrow.right.to.line") { onJump() }
                Button("Remove sync point", systemImage: "trash", role: .destructive) {
                    if clip.syncs.indices.contains(index) { clip.syncs.remove(at: index) }
                }
            }
            .gesture(
                DragGesture(minimumDistance: 3)
                    .onChanged { drag in
                        guard movable, clip.syncs.indices.contains(index) else { return }
                        let start = from ?? clip.syncs[index]
                        if from == nil {
                            from = start
                            clip.engine.pause()
                        }
                        let frame = clip.frameLength
                        let low = index > 0 ? clip.syncs[index - 1] + frame : clip.trimStart
                        let high = index + 1 < clip.syncs.count ? clip.syncs[index + 1] - frame : clip.end
                        let raw = start + Double(drag.translation.width / max(1, width)) * clip.engine.duration
                        let snapped = (raw / frame).rounded() * frame
                        let time = min(max(snapped, low), high)
                        clip.syncs[index] = time
                        clip.engine.seekFast(time)
                    }
                    .onEnded { _ in
                        if let time = clip.syncs.indices.contains(index) ? clip.syncs[index] : nil {
                            Task { await clip.engine.seekToTime(time) }
                        }
                        from = nil
                    },
                isEnabled: movable)
            .animation(.easeOut(duration: 0.1), value: from == nil)
    }
}


/// The segments, like layers: the chosen one's name, and a menu to choose another, add, rename,
/// duplicate or remove one. Each has its own In/Out, sync points, speeds and drawings.
struct SegmentMenu: View {
    let comparison: Comparison
    var compact = false
    @State private var renaming = false
    @State private var name = ""

    var body: some View {
        Menu {
            ForEach(Array(comparison.segments.enumerated()), id: \.element.id) { index, segment in
                Button {
                    comparison.selectSegment(index)
                } label: {
                    if index == comparison.segmentIndex {
                        Label(segment.name, systemImage: "checkmark")
                    } else {
                        Text(segment.name)
                    }
                }
            }
            Divider()
            Button("New segment", systemImage: "plus") { comparison.addSegment() }
            Button("Rename…", systemImage: "pencil") {
                name = comparison.segment.name
                renaming = true
            }
            Button("Duplicate", systemImage: "plus.square.on.square") { comparison.duplicateSegment() }
            Button(comparison.segments.count > 1 ? "Delete “\(comparison.segment.name)”" : "Clear this segment",
                   systemImage: "trash", role: .destructive) { comparison.deleteSegment() }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 11, weight: .semibold))
                if !compact || comparison.segments.count > 1 {
                    Text(compact ? "\(comparison.segmentIndex + 1)/\(comparison.segments.count)" : comparison.segment.name)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .frame(maxWidth: 110)
                        .fixedSize()
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Theme.raised, in: Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Segments: each is a stretch of the two clips (In to Out) with its own sync points, speeds and drawings. Choose one, or add, rename, duplicate or delete.")
        .alert("Rename segment", isPresented: $renaming) {
            TextField("Take 1, Slow part…", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                let name = name.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { comparison.renameSegment(to: name) }
            }
        }
    }
}


/// Undo and redo (⌘Z, ⇧⌘Z): in the top bar; on an iPhone, in the bar under the clips.
struct UndoButtons: View {
    let comparison: Comparison
    var size: CGFloat = 30

    var body: some View {
        HStack(spacing: 4) {
            RoundButton(symbol: "arrow.uturn.backward", size: size) { comparison.undo() }
                .disabled(!comparison.history.canUndo)
                .opacity(comparison.history.canUndo ? 1 : 0.4)
                .help("Undo (⌘Z)")
            RoundButton(symbol: "arrow.uturn.forward", size: size) { comparison.redo() }
                .disabled(!comparison.history.canRedo)
                .opacity(comparison.history.canRedo ? 1 : 0.4)
                .help("Redo (⇧⌘Z)")
        }
    }
}
