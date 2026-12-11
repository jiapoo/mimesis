import AVFoundation
import MotionKit
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// What's drawn over the video while it plays in Fix (each frame's racket and body on the picture),
/// timed by the video itself: a layer kept in step with the player item's clock by Core Animation
/// (`AVSynchronizedLayer`), each frame's drawing switched in at its frame's time. Nothing's worked out
/// or drawn by the app while it plays, so it can't fall behind the picture.
struct FixPlayFrames: Equatable {
    struct Frame: Equatable {
        var time: Double
        var racket: RacketRig2D?
        var racketKey = false
        var body: [String: SIMD2<Float>] = [:]
        var bodyKey = false
    }
    var frames: [Frame] = []
    /// The bones, by `BodyJoint` names.
    var bones: [(String, String)] = []
    var duration: Double = 1
    var showsRacket = true
    var showsBody = false

    static func == (a: Self, b: Self) -> Bool {
        a.frames == b.frames && a.duration == b.duration && a.showsRacket == b.showsRacket && a.showsBody == b.showsBody
            && a.bones.map { $0.0 + $0.1 } == b.bones.map { $0.0 + $0.1 }
    }
}

final class FixPlayLayerHost {
    let sync: AVSynchronizedLayer
    private let racket = CAShapeLayer(), racketKey = CAShapeLayer(), bones = CAShapeLayer(), joints = CAShapeLayer(), jointKeys = CAShapeLayer()
    private var drawn: (FixPlayFrames, CGSize, CGSize)?

    init(item: AVPlayerItem) {
        sync = AVSynchronizedLayer(playerItem: item)
        // (On the Mac the holding view's flipped, so y runs down as on the screen, as on iOS.)
        for (layer, colour, fill) in [(racket, CGColor(gray: 1, alpha: 1), false), (racketKey, CGColor(red: 1, green: 0.6, blue: 0, alpha: 1), false),
                                      (bones, CGColor(red: 0.3, green: 0.6, blue: 1, alpha: 0.85), false),
                                      (joints, CGColor(red: 0.3, green: 0.6, blue: 1, alpha: 1), true),
                                      (jointKeys, CGColor(gray: 1, alpha: 1), true)] {
            layer.strokeColor = fill ? nil : colour
            layer.fillColor = fill ? colour : nil
            layer.lineWidth = 2
            sync.addSublayer(layer)
        }
        bones.lineWidth = 1.5
    }

    func update(_ play: FixPlayFrames, picture: CGSize, box: CGSize) {
        sync.frame = CGRect(origin: .zero, size: box)
        for layer in [racket, racketKey, bones, joints, jointKeys] { layer.frame = sync.bounds }
        if let drawn, drawn.0 == play, drawn.1 == picture, drawn.2 == box { return }
        drawn = (play, picture, box)
        let scale = min(box.width / picture.width, box.height / picture.height)
        let ox = (box.width - picture.width * scale) / 2, oy = (box.height - picture.height * scale) / 2
        let view = { (q: SIMD2<Float>) -> CGPoint in CGPoint(x: ox + CGFloat(q.x) * scale, y: oy - CGFloat(q.y) * scale) }
        func paths(_ make: (FixPlayFrames.Frame) -> CGPath?) -> [CGPath] { play.frames.map { make($0) ?? CGMutablePath() } }
        let racketPath = { (f: FixPlayFrames.Frame) -> CGPath? in
            guard play.showsRacket, let rig = f.racket else { return nil }
            let p = CGMutablePath()
            p.addLines(between: rig.rim().map(view)); p.move(to: view(rig.grip)); p.addLine(to: view(rig.bottom))
            return p
        }
        let bonePath = { (f: FixPlayFrames.Frame) -> CGPath? in
            guard play.showsBody, !f.body.isEmpty else { return nil }
            let p = CGMutablePath()
            for (a, b) in play.bones { if let qa = f.body[a], let qb = f.body[b] { p.move(to: view(qa)); p.addLine(to: view(qb)) } }
            return p
        }
        let jointPath = { (f: FixPlayFrames.Frame) -> CGPath? in
            guard play.showsBody, !f.body.isEmpty else { return nil }
            let p = CGMutablePath()
            for q in f.body.values { let c = view(q); p.addEllipse(in: CGRect(x: c.x - 3.5, y: c.y - 3.5, width: 7, height: 7)) }
            return p
        }
        set(racket, paths { $0.racketKey ? nil : racketPath($0) })
        set(racketKey, paths { $0.racketKey ? racketPath($0) : nil })
        set(bones, paths(bonePath))
        set(joints, paths { $0.bodyKey ? nil : jointPath($0) })
        set(jointKeys, paths { $0.bodyKey ? jointPath($0) : nil })

        func set(_ layer: CAShapeLayer, _ values: [CGPath]) {
            layer.removeAllAnimations()
            layer.path = nil
            guard !play.frames.isEmpty, play.duration > 0 else { return }
            // (Each frame's drawing from half a frame before it to half after: switched, not blended.)
            var times: [NSNumber] = [0], shown: [CGPath] = [CGMutablePath()]
            for (i, f) in play.frames.enumerated() {
                let from = i == 0 ? f.time - 1.0 / 60 : (play.frames[i - 1].time + f.time) / 2
                let at = max(0, min(1, from / play.duration))
                if at <= times.last!.doubleValue { shown[shown.count - 1] = values[i]; continue }
                times.append(NSNumber(value: at)); shown.append(values[i])
            }
            if let last = play.frames.last {
                let end = max(0, min(1, (last.time + 1.0 / 60) / play.duration))
                if end > times.last!.doubleValue { times.append(NSNumber(value: end)); shown.append(CGMutablePath()) }
            }
            times.append(1)
            let animation = CAKeyframeAnimation(keyPath: "path")
            animation.values = shown
            animation.keyTimes = times
            animation.calculationMode = .discrete
            animation.beginTime = AVCoreAnimationBeginTimeAtZero
            animation.duration = play.duration
            animation.isRemovedOnCompletion = false
            animation.fillMode = .both
            layer.add(animation, forKey: "frames")
        }
    }
}

#if canImport(UIKit)
struct FixPlayView: UIViewRepresentable {
    let item: AVPlayerItem
    let play: FixPlayFrames
    let picture: CGSize
    final class Holder: UIView {
        var host: FixPlayLayerHost?
        var update: (() -> Void)?
        override func layoutSubviews() { super.layoutSubviews(); update?() }
    }
    func makeUIView(context: Context) -> Holder {
        let view = Holder(); view.isUserInteractionEnabled = false; view.backgroundColor = .clear
        return view
    }
    func updateUIView(_ view: Holder, context: Context) {
        if view.host?.sync.playerItem !== item {
            view.host?.sync.removeFromSuperlayer()
            let host = FixPlayLayerHost(item: item); view.layer.addSublayer(host.sync); view.host = host
        }
        view.update = { [weak view] in guard let view, let host = view.host else { return }; host.update(play, picture: picture, box: view.bounds.size) }
        view.update?()
    }
}
#else
struct FixPlayView: NSViewRepresentable {
    let item: AVPlayerItem
    let play: FixPlayFrames
    let picture: CGSize
    final class Holder: NSView {
        var host: FixPlayLayerHost?
        var update: (() -> Void)?
        override var isFlipped: Bool { true }
        override func layout() { super.layout(); update?() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Holder {
        let view = Holder(); view.wantsLayer = true
        return view
    }
    func updateNSView(_ view: Holder, context: Context) {
        if view.host?.sync.playerItem !== item {
            view.host?.sync.removeFromSuperlayer()
            let host = FixPlayLayerHost(item: item); view.layer?.addSublayer(host.sync); view.host = host
        }
        view.update = { [weak view] in guard let view, let host = view.host else { return }; host.update(play, picture: picture, box: view.bounds.size) }
        view.update?()
    }
}
#endif

/// The 3D window's figure as last worked out, and what it was worked out for (kept out of SwiftUI's
/// state: it's filled in while the window's drawn).
final class FixLiveCache {
    var key = ""
    var edits: JointEdits = [:]
    var placed: RacketPlacement?
    /// The racket on its own (not yet joined to the body), as drawn on the video at that frame.
    var free: FreeRacket?
}

/// The Views button in the top bar (with 3D on): how the video and the 3D share the space.
struct StageViewsButton: View {
    @AppStorage("stageLayout") private var stageLayout = StageLayout.side
    @AppStorage("stageShowsVideo") private var showsVideo = true
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            Label("Views", systemImage: stageLayout.icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.85))
                .padding(.horizontal, 10)
                .frame(minHeight: 30)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $open, arrowEdge: .bottom) { chooser }
        .help("How the video and the 3D share the space: side by side, stacked, the video floating, the 3D floating, two views of the 3D, the video alone or the 3D alone. Now: \(stageLayout.name.lowercased()).")
    }

    private var chooser: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Views").font(.headline)
            ForEach(StageLayout.allCases, id: \.self) { layout in
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { stageLayout = layout; showsVideo = true }
                    open = false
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
}

/// How the videos and the 3D share the space (the Views button).
enum StageLayout: String, CaseIterable {
    case side, stacked, videoFloat, stageFloat, twoViews, only2D, only3D

    var name: String {
        switch self {
        case .side: "Side by side"
        case .stacked: "Stacked"
        case .videoFloat: "Video floating"
        case .stageFloat: "3D floating"
        case .twoViews: "Two 3D views"
        case .only2D: "2D"
        case .only3D: "3D"
        }
    }
    var icon: String {
        switch self {
        case .side: "rectangle.split.2x1"
        case .stacked: "rectangle.split.1x2"
        case .videoFloat: "pip"
        case .stageFloat: "rectangle.inset.topright.filled"
        case .twoViews: "square.split.2x1"
        case .only2D: "film"
        case .only3D: "cube"
        }
    }
    var said: String {
        switch self {
        case .side: "The video beside the 3D; drag the line between them to size them."
        case .stacked: "The video above the 3D; drag the line between them to size them."
        case .videoFloat: "The video in a window over the 3D: drag it by its bar, size it by its corner."
        case .stageFloat: "The video fills the space, the 3D in a window over it: drag it by its bar, size it by its corner."
        case .twoViews: "Two views of the 3D side by side, each turned by itself; the video floats over them."
        case .only2D: "Just the video, filling the space (Edit on video opens it; turning Edit on video off goes back)."
        case .only3D: "Just the 3D, filling the space: no video."
        }
    }
}

/// Its views left to right, onto a new row when the next doesn't fit, each row against the right edge.
struct WrapLayout: Layout {
    var spacing: CGFloat = 6

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> [[(index: Int, size: CGSize)]] {
        var rows: [[(index: Int, size: CGSize)]] = [[]], used: CGFloat = 0
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if !rows[rows.count - 1].isEmpty && used + spacing + size.width > width {
                rows.append([]); used = 0
            }
            used += (rows[rows.count - 1].isEmpty ? 0 : spacing) + size.width
            rows[rows.count - 1].append((i, size))
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let all = rows(width, subviews)
        var widest: CGFloat = 0, height: CGFloat = 0
        for row in all {
            var w: CGFloat = 0, h: CGFloat = 0
            for item in row { w += item.size.width; h = max(h, item.size.height) }
            w += spacing * CGFloat(max(0, row.count - 1))
            widest = max(widest, w)
            height += h
        }
        height += spacing * CGFloat(max(0, all.count - 1))
        return CGSize(width: min(width, widest), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            let tall = row.map(\.size.height).max() ?? 0
            var x = bounds.maxX
            for item in row.reversed() {
                x -= item.size.width
                subviews[item.index].place(at: CGPoint(x: x, y: y + (tall - item.size.height) / 2), proposal: ProposedViewSize(item.size))
                x -= spacing
            }
            y += tall + spacing
        }
    }
}
