import Foundation
import MotionKit

/// A stretch of the clip where the other hand (the one that doesn't grip the racket) is on the racket:
/// at the throat, holding it up between strokes, from `start` to `end`. Where it holds and how it's
/// turned are taken once, from the body at `start` (`along`: how far up the racket, else where its wrist
/// is nearest), and kept while the racket moves; its fingers are shaped as `shape` the whole stretch.
struct SupportStretch: Hashable, Codable, Sendable, Identifiable {
    var id = UUID()
    var start: Double
    var end: Double
    /// Metres from where the racket hand holds it, towards the head; nil, where the wrist is at `start`.
    var along: Float?
    /// The fingers' shape (`HandGesture`'s raw value).
    var shape: String = HandGesture.cupped.rawValue

    /// How long the hand takes to come onto the racket, or to let go (seconds, either side of the stretch).
    static let ease = 0.12

    /// How far on the racket the hand is at `t`: 1 in the stretch, easing to 0 either side of it.
    func weight(at t: Double) -> Float {
        if t >= start && t <= end { return 1 }
        let away = t < start ? start - t : t - end
        guard away < Self.ease else { return 0 }
        let x = 1 - away / Self.ease
        return Float(x * x * (3 - 2 * x))
    }

    var gesture: HandGesture { HandGesture(rawValue: shape) ?? .cupped }
}

extension Array where Element == SupportStretch {
    /// The stretch that has the other hand on the racket at `t` (or nearest, easing on or off).
    func at(_ t: Double) -> SupportStretch? {
        filter { $0.weight(at: t) > 0 }.max { $0.weight(at: t) < $1.weight(at: t) }
    }

    /// The one that `t` is in.
    func holding(_ t: Double) -> SupportStretch? { first { t >= $0.start && t <= $0.end } }
}
