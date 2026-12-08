import AreteMedia
import Foundation

/// A named stretch of the comparison, like a layer: for each clip its start and end (In / Out), the
/// moments inside that should line up (sync points), its speed, and what was drawn on it; and where
/// the top clip sits in the overlay. A comparison has one or more; the clips show the chosen one.
///
/// How a segment plays, linked: the two starts line up. Once both clips have an end, the ends line
/// up too: the longer stretch plays at 1× and the shorter is slowed to last as long (1.0 s against
/// 1.2 s plays at 0.83×). Sync points in between pair up in order and split the stretch into phases,
/// each matched the same way. A speed set by hand on a clip replaces its matching, until reset.
public struct Segment: Codable, Identifiable, Equatable {
    /// One clip's share of a segment.
    public struct Part: Codable, Equatable {
        public var trimStart: Double = 0
        public var trimEnd: Double?
        public var syncs: [Double] = []
        /// Set by hand; nil plays at the speed that matches the other clip.
        public var speed: Double?
        public var drawings: [Drawing] = []
        /// Notes pinned to frames of this clip. Nil in older saves.
        public var notes: [FrameNote]?
    }

    /// Where the top clip sits over the other in the overlay.
    public struct Placement: Codable, Equatable {
        public var top = 1
        public var offset: CGSize = .zero
        public var scale: Double = 1
        public var rotation: Double = 0
    }

    public var id = UUID()
    public var name: String
    public var parts = [Part(), Part()]
    public var placement = Placement()
    /// What to look at in it, in the user's words.
    public var notes: String?
    /// Moments kept to come back to and to show in the report. Nil in older saves.
    public var snapshots: [Snapshot]?

    public init(name: String) {
        self.name = name
    }
}

/// A moment kept: the frame each clip on screen was showing, and how they were laid out. Its picture
/// is those frames with what's drawn on them; going back to it shows them again, to draw some more.
public struct Snapshot: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var date = Date()
    /// Clip A's and clip B's time; nil for a clip that wasn't on screen.
    public var times: [Double?]
    /// The layout then (`Comparison.Layout`'s raw value).
    public var layout: String
    /// What was inside the snapshot's box, exactly as it was on screen (JPEG). Nil in older saves: their
    /// picture is made from the frames, side by side.
    public var image: Data?

    /// "A 1.23 s · B 2.10 s"
    var label: String {
        zip(["A", "B"], times).compactMap { letter, time in time.map { "\(letter) \(clock($0))" } }.joined(separator: " · ")
    }
}

/// A note pinned to a frame of a clip: shown over the clip around that moment, marked on the timeline,
/// listed in the sidebar and written into exported videos.
public struct FrameNote: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var time: Double
    public var text: String

    /// How long before and after its frame a note shows while playing.
    static let reach = 0.75
}

/// What lines one clip up in a segment, for working out how the two play together.
struct SegmentSide {
    var start: Double
    /// Nil when no Out is set: the clip plays on to its end, unmatched.
    var end: Double?
    var keys: [Double] = []
    var speed: Double?
}

/// Which clip sets the time when two are lined up: the longer plays at its own speed and the shorter
/// is slowed to fit (the usual), or the shorter plays at its own speed and the longer is sped up. The
/// same in the videos, the 3D and a reel. Chosen in Settings.
public enum SyncBase: String, CaseIterable, Identifiable, Sendable {
    case longer, shorter

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .longer: String(localized: "The longer clip")
        case .shorter: String(localized: "The shorter clip")
        }
    }

    public static let key = "syncBase"

    public static var chosen: SyncBase {
        UserDefaults.standard.string(forKey: key).flatMap(SyncBase.init(rawValue:)) ?? .longer
    }
}

extension Warp {
    /// How the two clips of a segment run against linked time (seconds from the segment's start, on
    /// the screen at 1×). Between each pair of moments that line up, the `base` clip plays at 1×.
    static func pair(_ a: SegmentSide, _ b: SegmentSide, base: SyncBase = .longer) -> (a: Warp, b: Warp) {
        // The moments that line up: the starts, the sync points in order, and the ends once both are set.
        var ta = [a.start], tb = [b.start]
        for (ka, kb) in zip(a.keys, b.keys) where ka > ta[ta.count - 1] && kb > tb[tb.count - 1] {
            if let end = a.end, ka >= end { continue }
            if let end = b.end, kb >= end { continue }
            ta.append(ka)
            tb.append(kb)
        }
        if let ea = a.end, let eb = b.end, ea > ta[ta.count - 1], eb > tb[tb.count - 1] {
            ta.append(ea)
            tb.append(eb)
        }
        // Each phase lasts as long as the longer of the two (that one plays at 1×, the other slower);
        // or, with the shorter as the base, as long as the shorter (the longer one faster).
        var us = [0.0]
        for i in 1..<max(1, ta.count) {
            let da = ta[i] - ta[i - 1], db = tb[i] - tb[i - 1]
            us.append(us[i - 1] + (base == .longer ? max(da, db) : min(da, db)))
        }
        func warp(_ side: SegmentSide, _ ts: [Double]) -> Warp {
            if let speed = side.speed { return Warp(u: [0], t: [side.start], outside: max(0.05, speed)) }
            return Warp(u: us, t: ts, outside: 1)
        }
        return (warp(a, ta), warp(b, tb))
    }

    /// The clip's speed over the matched stretch as a whole (1 with nothing to match).
    var overall: Double {
        guard u.count > 1, let u0 = u.first, let u1 = u.last, u1 > u0 else { return outside }
        return (t[t.count - 1] - t[0]) / (u1 - u0)
    }
}

// MARK: - A comparison's segments

extension Comparison {
    public var segment: Segment { segments[segmentIndex] }

    /// Writes what the clips show back into the chosen segment (the clips hold it while it's worked on).
    func storeSegment() {
        guard segments.indices.contains(segmentIndex) else { return }
        for (index, clip) in clips.enumerated() {
            segments[segmentIndex].parts[index] = Segment.Part(
                trimStart: clip.trimStart, trimEnd: clip.trimEnd, syncs: clip.syncs, speed: clip.speed,
                drawings: clip.drawings, notes: clip.notes.isEmpty ? nil : clip.notes)
        }
        segments[segmentIndex].placement = Segment.Placement(
            top: overlayTop, offset: overlayOffset, scale: overlayScale, rotation: overlayRotation)
        // Which clip is on top is one choice for the whole comparison, not each segment's.
        for at in segments.indices { segments[at].placement.top = overlayTop }
    }

    /// Shows a segment on the clips.
    func loadSegment(_ index: Int) {
        guard segments.indices.contains(index) else { return }
        segmentIndex = index
        let segment = segments[index]
        for (clip, part) in zip(clips, segment.parts) {
            clip.trimStart = part.trimStart
            clip.trimEnd = part.trimEnd
            clip.syncs = part.syncs
            clip.speed = part.speed
            clip.drawings = part.drawings
            clip.notes = part.notes ?? []
        }
        overlayOffset = segment.placement.offset
        overlayScale = segment.placement.scale
        overlayRotation = segment.placement.rotation
    }

    /// Chooses a segment: both clips go to its start.
    public func selectSegment(_ index: Int) {
        guard segments.indices.contains(index), index != segmentIndex else { return }
        let wasLinked = linked
        if wasLinked { pause() } else { clips.forEach { $0.engine.pause() } }
        drawing = nil
        storeSegment()
        loadSegment(index)
        goToStart()
    }

    /// Both clips to the segment's start (lined up, when linked).
    public func goToStart() {
        if linked {
            Task { await seek(to: loopStart) }
        } else {
            for clip in clips where clip.isLoaded {
                Task { await clip.engine.seekToTime(clip.trimStart) }
            }
        }
    }

    /// A new, empty segment after the others, chosen: the whole clips, until In and Out are set.
    public func addSegment(named name: String? = nil) {
        storeSegment()
        var segment = Segment(name: name ?? nextSegmentName)
        // The overlay stays as it is until moved.
        segment.placement = segments[segmentIndex].placement
        segments.append(segment)
        drawing = nil
        loadSegment(segments.count - 1)
    }

    /// A copy of the chosen segment (its In/Out, sync points, speeds and drawings), to vary.
    public func duplicateSegment() {
        storeSegment()
        var copy = segments[segmentIndex]
        copy.id = UUID()
        copy.name += String(localized: " copy")
        segments.insert(copy, at: segmentIndex + 1)
        loadSegment(segmentIndex + 1)
    }

    public func renameSegment(to name: String) {
        segments[segmentIndex].name = name
    }

    /// Removes the chosen segment (never the last one: that one is emptied instead).
    public func deleteSegment() {
        drawing = nil
        if segments.count == 1 {
            segments = [Segment(name: String(localized: "Segment 1"))]
            loadSegment(0)
        } else {
            segments.remove(at: segmentIndex)
            loadSegment(min(segmentIndex, segments.count - 1))
        }
        goToStart()
    }

    private var nextSegmentName: String {
        var number = segments.count + 1
        while segments.contains(where: { $0.name == String(localized: "Segment \(number)") }) { number += 1 }
        return String(localized: "Segment \(number)")
    }

    /// Another video in a clip: its share of every segment starts afresh.
    public func clipReplaced(_ index: Int) {
        for at in segments.indices { segments[at].parts[index] = Segment.Part() }
        // With takes, the video takes the place of the take that was showing.
        if takes[index].indices.contains(takeIndex[index]), let url = clips[index].url {
            takes[index][takeIndex[index]] = Take(url: url)
        }
    }

    /// Everything back to one empty segment (a new comparison).
    public func resetSegments() {
        segments = [Segment(name: String(localized: "Segment 1"))]
        segmentIndex = 0
        takes = [[], []]
        takeIndex = [0, 0]
    }

    // MARK: Snapshots

    /// Stops every clip on the frame it's showing, to take a snapshot of it.
    public func pauseForSnapshot() {
        if linked { pause() } else { clips.forEach { $0.engine.pause() } }
    }

    /// Keeps this moment: the frames on screen now, with their drawings, and `image`, the picture
    /// that was inside the snapshot's box.
    public func addSnapshot(image: Data? = nil) {
        pauseForSnapshot()
        let times: [Double?] = clips.enumerated().map { index, clip in
            guard clip.isLoaded else { return nil }
            if layout == .left && index == 1 { return nil }
            if layout == .right && index == 0 { return nil }
            return clip.engine.currentTime
        }
        guard times.contains(where: { $0 != nil }) else { return }
        segments[segmentIndex].snapshots = (segments[segmentIndex].snapshots ?? []) + [Snapshot(times: times, layout: layout.rawValue, image: image)]
    }

    /// Shows a snapshot's frames again, laid out as they were (each clip on its own frame, so not linked).
    public func go(to snapshot: Snapshot) {
        linked = false
        clips.forEach { $0.engine.pause() }
        if let layout = Layout(rawValue: snapshot.layout), layout != .overlay || canLink { self.layout = layout }
        for (clip, time) in zip(clips, snapshot.times) {
            guard let time, clip.isLoaded else { continue }
            Task { await clip.engine.seekToTime(time) }
        }
    }

    public func deleteSnapshot(_ id: Snapshot.ID) {
        segments[segmentIndex].snapshots?.removeAll { $0.id == id }
    }

    // MARK: Speed

    /// The speed a clip plays at over the segment while linked: set by hand, or what matches the other.
    public func speed(of clip: Clip) -> Double {
        clip.speed ?? warp(clip).overall
    }

    // MARK: Overlay drawings

    /// Drawings made in the overlay sit where the two pictures were then: the placement is locked
    /// while there are any, and moving the top clip removes them (after a warning).
    public var overlayDrawings: Int {
        clips.reduce(0) { $0 + $1.drawings.filter { $0.overlay == true }.count }
    }

    public func removeOverlayDrawings() {
        for clip in clips { clip.drawings.removeAll { $0.overlay == true } }
    }
}
