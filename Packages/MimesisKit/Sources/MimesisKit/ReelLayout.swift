import CoreGraphics
import Foundation

/// A place on the reel, as shares of its width and height (0 to 1): where the small view in the corner goes.
struct ReelRect: Codable, Hashable {
    var x: Double, y: Double, w: Double, h: Double

    /// At the bottom right, as big as it starts.
    static let corner = ReelRect(x: 1 - 0.38 - 14.0 / 360, y: 1 - 0.27 - 14.0 / 640, w: 0.38, h: 0.27)

    /// Kept on the reel, no smaller than a fifth of it across and no bigger than two thirds.
    var kept: ReelRect {
        let w = min(0.66, max(0.2, self.w)), h = min(0.66, max(0.14, self.h))
        return ReelRect(x: min(1 - w, max(0, x)), y: min(1 - h, max(0, y)), w: w, h: h)
    }

    func rect(in size: CGSize) -> CGRect {
        CGRect(x: x * size.width, y: y * size.height, width: w * size.width, height: h * size.height)
    }
}

/// One view of the body on the reel: where (in points, on the reel's 360 × 640), which of its cameras, how big
/// its marks are drawn, and whether it floats over the others (the small one in the corner).
struct ReelSlot {
    var rect: CGRect
    /// 0, the main view (which moves as each step says); 1 to 3, the others.
    var camera: Int
    var markScale: CGFloat
    var floating = false
    var corner: CGFloat = 0
    /// How much nearer its camera comes than as set: a smaller view, the body still big in it.
    var zoom = 1.0
    /// Tags and labels on the body stay below this (points on the reel): the words above reach down to here.
    var marksTop: CGFloat = 200
    /// Where in it words and tags go (its own points): clear of the apps' buttons.
    var safe: CGRect {
        // (Below the words too: a tag doesn't land on a step's title or tip.)
        var clear = ReelFrame.safe
        let top = max(clear.minY, marksTop)
        clear.size.height -= top - clear.minY
        clear.origin.y = top
        let inside = clear.intersection(rect)
        guard !inside.isNull, inside.width > 40, inside.height > 40 else { return CGRect(origin: .zero, size: rect.size).insetBy(dx: 6, dy: 6) }
        return inside.offsetBy(dx: -rect.minX, dy: -rect.minY)
    }
}

/// The reel's layout: 360 × 640 points (1080 × 1920 pixels in the video).
enum ReelFrame {
    static let size = CGSize(width: 360, height: 640)

    /// What the apps leave clear (TikTok, 抖音, 小红书, Reels, Shorts): not the top bar (the clock, the tabs,
    /// search), not the column of likes and comments down the right, not the name and the caption along the
    /// bottom. The words, and the tags on the body, stay in here.
    static let safe = CGRect(x: 16, y: 80, width: 360 - 16 - 58, height: 640 - 80 - 112)

    /// Where views that share the reel go: under the words, above the caption.
    static let viewsTop: CGFloat = 130
    static let viewsBottom: CGFloat = 640 - 92

    static func slots(_ plan: ReelPlan) -> [ReelSlot] {
        slotsAsLaidOut(plan).map { slot in
            var slot = slot
            slot.marksTop = CGFloat(plan.look.bottom)
            return slot
        }
    }

    /// The lines between the views that can be dragged: across (a share of the width) and down (a
    /// share of the views' height), for the layouts that have them.
    static func splits(_ angles: ReelAngles) -> (across: Bool, down: Bool) {
        switch angles {
        case .sideBySide: (true, false)
        case .stacked: (false, true)
        case .three, .four: (true, true)
        case .one, .inset: (false, false)
        }
    }

    /// The layout's own split (where it starts and goes back to).
    static func standardSplit(_ angles: ReelAngles) -> (across: Double, down: Double) {
        (0.5, angles == .three ? 0.58 : 0.5)
    }

    /// A split kept so no view gets too small.
    static func kept(_ share: Double) -> Double { min(0.8, max(0.2, share)) }

    private static func slotsAsLaidOut(_ plan: ReelPlan) -> [ReelSlot] {
        let w = size.width, top = viewsTop, high = viewsBottom - viewsTop, gap: CGFloat = 2
        let standard = standardSplit(plan.angles)
        let across = CGFloat(kept(plan.splitAcross ?? standard.across)), down = CGFloat(kept(plan.splitDown ?? standard.down))
        // (A view's camera comes nearer as it gets smaller than its even share.)
        func zoom(_ base: Double, _ length: CGFloat, _ half: CGFloat) -> Double { base * Double(min(1.25, max(0.75, length / half))) }
        switch plan.angles {
        case .one:
            return [ReelSlot(rect: CGRect(origin: .zero, size: size), camera: 0, markScale: 1)]
        case .sideBySide:
            let left = (w - gap) * across, right = w - gap - left, half = (w - gap) / 2
            return [ReelSlot(rect: CGRect(x: 0, y: top, width: left, height: high), camera: 0, markScale: 0.75, zoom: zoom(0.8, left, half)),
                    ReelSlot(rect: CGRect(x: left + gap, y: top, width: right, height: high), camera: 1, markScale: 0.75, zoom: zoom(0.8, right, half))]
        case .stacked:
            let upper = (high - gap) * down, lower = high - gap - upper, half = (high - gap) / 2
            return [ReelSlot(rect: CGRect(x: 0, y: top, width: w, height: upper), camera: 0, markScale: 0.85, zoom: zoom(0.68, upper, half)),
                    ReelSlot(rect: CGRect(x: 0, y: top + upper + gap, width: w, height: lower), camera: 1, markScale: 0.85, zoom: zoom(0.68, lower, half))]
        case .inset:
            let small = plan.inset.kept.rect(in: size)
            return [ReelSlot(rect: CGRect(origin: .zero, size: size), camera: 0, markScale: 1),
                    ReelSlot(rect: small, camera: 1, markScale: 0.5 * small.width / (0.38 * w), floating: true, corner: 12)]
        case .three:
            let big = (high - gap) * down, small = high - gap - big, left = (w - gap) * across, right = w - gap - left
            return [ReelSlot(rect: CGRect(x: 0, y: top, width: w, height: big), camera: 0, markScale: 0.85, zoom: 0.72),
                    ReelSlot(rect: CGRect(x: 0, y: top + big + gap, width: left, height: small), camera: 1, markScale: 0.55, zoom: 0.68),
                    ReelSlot(rect: CGRect(x: left + gap, y: top + big + gap, width: right, height: small), camera: 2, markScale: 0.55, zoom: 0.68)]
        case .four:
            let left = (w - gap) * across, right = w - gap - left, upper = (high - gap) * down, lower = high - gap - upper
            return (0..<4).map { i in
                let x: CGFloat = i % 2 == 0 ? 0 : left + gap, y: CGFloat = i / 2 == 0 ? top : top + upper + gap
                return ReelSlot(rect: CGRect(x: x, y: y, width: i % 2 == 0 ? left : right, height: i / 2 == 0 ? upper : lower),
                                camera: i, markScale: 0.6, zoom: 0.68)
            }
        }
    }
}
