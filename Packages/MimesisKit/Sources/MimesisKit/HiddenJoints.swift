import Foundation
import MotionKit

/// The joints' keys at one frame of one stretch, hidden in Fix's Keys list: taken out of the stretch (so
/// the movement goes from the keys before to the keys after) and kept here to put back.
struct HiddenJoints: Hashable, Codable, Sendable {
    var time: Double
    var layer: UUID
    var span: UUID
    var joints: [String: [TurnKey]]
    var fingers: [String: [FingerKey]]

    var names: [String] { Array(joints.keys) + fingers.keys.map { "Finger " + $0 } }
}
