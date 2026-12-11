import Foundation

/// What Animate keeps with a clip (saved in its racket file, undone with the rest): how each racket key
/// eases, the moment of contact, the swing's phases where set by hand, how much your layers count, and
/// the stretch the racket's held in the hand.
struct AnimateData: Codable, Hashable {
    /// How the racket's movement passes through a key (by its time): smooth (the default), sharp (a
    /// corner: smoothing let go there, as at contact), or held (a 3D key kept still till the next key).
    var ease: [Double: AnimateEase] = [:]
    /// The moment the ball's hit: smoothing eased round it, the head's speed read there. Nil: the fastest frame.
    var contact: Double?
    /// The swing's phases set by hand (by `AnimatePhase.rawValue`); the rest worked out from the racket.
    var phases: [String: Double] = [:]
    /// How much your own layers of turns count (0: the AI's body alone, 1: as you set them).
    var mix: Double = 1
    /// The racket in the hand only over this stretch (once Make 3D + racket has joined them); its own 3D
    /// outside it. Nil: held all through.
    var held: ClosedRange<Double>?

    var isEmpty: Bool { self == AnimateData() }
}

enum AnimateEase: String, Codable, CaseIterable, Identifiable {
    case smooth = "Smooth", sharp = "Sharp", hold = "Hold"
    var id: Self { self }
}

/// The swing's phases, in order.
enum AnimatePhase: String, CaseIterable, Identifiable, Codable {
    case ready = "Ready", takeBack = "Take-back", drop = "Drop", contact = "Contact", finish = "Finish"
    var id: Self { self }
}
