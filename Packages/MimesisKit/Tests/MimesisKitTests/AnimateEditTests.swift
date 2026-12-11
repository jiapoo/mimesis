#if os(macOS)
import Foundation
import MotionCore
import MotionKit
import SwiftUI
import Testing
import simd
@testable import MimesisKit

/// Animate's dope sheet edits: keys move as they are (only their time changes), never onto a key of
/// their kind, delete only what's chosen, and a body key goes into your own layer only.
@MainActor
struct AnimateEditTests {
    let fit = PictureFit { p in SIMD2(p.x * 100 + 50, -p.y * 100 + 400) }

    func host(_ refits: Counter) -> AnimateHost {
        AnimateHost(viewport: AnyView(EmptyView()), camera: .constant(StageCamera()), handle: .constant(false), working: false,
                    refit: { refits.n += 1 }, close: {}, join: {}, unjoin: {}, trail: .constant(false))
    }

    final class Counter { var n = 0 }

    func rig(_ x: Float) -> RacketRig2D { RacketRig2D(grip: SIMD2(x, -300), top: SIMD2(x, -100), bottom: SIMD2(x, -200), side: SIMD2(40, 0), lean: 1) }

    @Test func movedKeysKeepTheirDrawingAndDontLandOnOthers() {
        let clip = Clip(), desk = AnimateDesk(), refits = Counter()
        clip.trimEnd = 2
        let f = clip.frameLength
        clip.racketDrafts = [10 * f: .rig(rig(10), fit), 20 * f: .rig(rig(20), fit), 22 * f: .rig(rig(22), fit)]
        desk.open(clip)
        desk.selected = [AnimateKey(kind: .drawn, time: 10 * f, channel: .racket2D), AnimateKey(kind: .drawn, time: 20 * f, channel: .racket2D)]
        AnimateEdit.move(desk, clip, by: 2 * f, host: host(refits))
        // 10 → 12 moves; 20 → 22 would land on a key: kept where it was.
        #expect(clip.racketDrafts.count == 3)
        #expect(clip.racketDrafts.keys.contains { abs($0 - 12 * f) < 1e-6 })
        #expect(clip.racketDrafts.keys.contains { abs($0 - 20 * f) < 1e-6 })
        if case .rig(let r, _)? = clip.racketDrafts.first(where: { abs($0.key - 12 * f) < 1e-6 })?.value { #expect(r == rig(10)) } else { Issue.record("moved key lost") }
        #expect(desk.status.contains("kept"))

        desk.selected = [AnimateKey(kind: .drawn, time: 22 * f, channel: .racket2D)]
        AnimateEdit.delete(desk, clip, host: host(refits))
        #expect(clip.racketDrafts.count == 2)
    }

    @Test func bodyKeyGoesIntoYourLayerOnly() {
        let clip = Clip(), desk = AnimateDesk(), refits = Counter()
        clip.trimEnd = 2
        let turn = simd_quatf(angle: 0.3, axis: SIMD3(0, 1, 0))
        clip.layers = [EditLayer(name: Clip.madeLayer, joints: ["RightForeArm": [TurnKey(time: 0.1, turn: turn)]]),
                       EditLayer(name: "Mine", joints: ["RightArm": [TurnKey(time: 0.1, turn: turn)], "Spine": [TurnKey(time: 0.1, turn: turn)]])]
        desk.open(clip)
        desk.chosen = .body(.rightArm)
        AnimateEdit.insert(desk, clip, at: 0.5, host: host(refits))
        #expect(clip.layers[1].joints["RightArm"]?.count == 2)
        #expect(clip.layers[1].joints["Spine"]?.count == 1)
        #expect(clip.layers[0].joints["RightForeArm"]?.count == 1)
        #expect(refits.n == 0)
    }
}

extension AnimateEditTests {
    @Test func curvesReadBackWhatTheySet() {
        let along = simd_normalize(SIMD3(0.3, 0.5, 0.8)), across0 = simd_normalize(simd_cross(along, SIMD3(0, 1, 0)))
        let pose = RacketPath3D.Pose(time: 0, grip: SIMD3(0.1, 1, -6), along: along, across: across0, miss: 0, lean: 1)
        for (curve, v) in [(AnimateCurve.height, 120.0), (.across, -15), (.depth, -580), (.pitch, 20), (.yaw, -40), (.roll, 33)] {
            let set = curve.applying(v, to: pose)
            #expect(abs(curve.value(set) - v) < 1e-6, "\(curve.rawValue): \(curve.value(set)) for \(v)")
            #expect(abs(simd_dot(set.along, set.across)) < 1e-9 && abs(simd_length(set.along) - 1) < 1e-9)
            // (Only that one: the grip stays where it was when turned, and the other way round.)
            if [.pitch, .yaw, .roll].contains(curve) { #expect(simd_distance(set.grip, pose.grip) < 1e-12) }
        }
        let rolled = AnimateCurve.roll.applying(33, to: pose)
        #expect(simd_distance(rolled.along, pose.along) < 1e-9)
    }

    @Test func animateDataComesBackFromTheFile() throws {
        var data = AnimateData()
        data.ease = [0.5: .sharp, 0.7: .hold]
        data.contact = 0.62
        data.phases = ["Drop": 0.4]
        data.mix = 0.5
        data.held = 0.3...0.9
        let back = try JSONDecoder().decode(AnimateData.self, from: JSONEncoder().encode(data))
        #expect(back == data)
        #expect(AnimateData().isEmpty && !data.isEmpty)
    }

    @Test func mixEasesYourTurnsBackToTheAI() {
        let clip = Clip()
        let turn = simd_quatf(angle: 1, axis: SIMD3(0, 1, 0))
        clip.layers = [EditLayer(name: "Mine", joints: ["RightArm": [TurnKey(time: 0, turn: turn)]])]
        #expect(abs((clip.edits(at: 0)["RightArm"]?.angle ?? 0) - 1) < 1e-4)
        clip.animate.mix = 0.5
        #expect(abs((clip.edits(at: 0)["RightArm"]?.angle ?? 0) - 0.5) < 1e-4)
    }

    @Test func mirrorSwapsSidesAndTheMovementMirrors() throws {
        let c = try #require(BodyCharacter.mannequin)
        func p(_ name: String) -> Vec3 { let b = c.bindPlace(of: name)!; return Vec3(Double(b.x), Double(b.y), Double(b.z)) }
        let hips = (p("LeftUpLeg") + p("RightUpLeg")) * 0.5
        var joints: [BodyJoint: Vec3] = [.root: hips, .leftHip: p("LeftUpLeg"), .rightHip: p("RightUpLeg"), .leftKnee: p("LeftLeg"), .rightKnee: p("RightLeg"),
                                         .leftAnkle: p("LeftFoot"), .rightAnkle: p("RightFoot"), .spine: p("Spine1"), .centerShoulder: p("Neck"),
                                         .centerHead: p("Head"), .topHead: p("HeadTop_End"), .leftShoulder: p("LeftArm"), .rightShoulder: p("RightArm"),
                                         .leftElbow: p("LeftForeArm"), .rightElbow: p("RightForeArm"), .leftWrist: p("LeftHand"), .rightWrist: p("RightHand")]
        for (j, at) in joints { joints[j] = at - hips }
        let pose = Pose3D(joints: joints)
        let q = simd_quatf(angle: 0.9, axis: simd_normalize(SIMD3(0.2, 0.7, -0.6)))
        let right: JointEdits = ["RightArm": q, "RightForeArm": q, "RightUpLeg": q]
        let mirrored = Dictionary(uniqueKeysWithValues: right.map { (AnimateEdit.partner($0.key), AnimateEdit.mirrored($0.value)) })
        for (a, b) in [("RightHand", "LeftHand"), ("RightFoot", "LeftFoot")] {
            let moved = try #require(c.place(of: a, pose, grip: nil, hold: nil, edits: right)) - (try #require(c.place(of: a, pose, grip: nil, hold: nil)))
            let other = try #require(c.place(of: b, pose, grip: nil, hold: nil, edits: mirrored)) - (try #require(c.place(of: b, pose, grip: nil, hold: nil)))
            #expect(simd_distance(other, SIMD3(-moved.x, moved.y, moved.z)) < 0.01, "\(b) moved \(other), wanted the mirror of \(moved)")
        }
        #expect(AnimateEdit.partner("Spine2") == "Spine2" && AnimateEdit.partner("LeftForeArm") == "RightForeArm")
    }

    @Test func theRacketEasesIntoTheHand() {
        var data = AnimateData()
        #expect(data.holdWeight(at: 5) == 1)
        data.held = 1...2
        data.heldEase = 0.2
        #expect(data.holdWeight(at: 0.7) == 0)
        #expect(data.holdWeight(at: 1.5) == 1)
        #expect(abs(data.holdWeight(at: 0.9) - 0.5) < 1e-9)
        #expect(data.holdWeight(at: 2.05) > 0 && data.holdWeight(at: 2.05) < 1)
        #expect(data.holdWeight(at: 2.3) == 0)
    }

    /// Every Animate edit is in the app's undo history: undo takes it back, redo puts it back.
    @Test func animateEditsUndoAndRedo() {
        let comparison = Comparison(), clip = comparison.clips[0], desk = AnimateDesk(), refits = Counter()
        clip.trimEnd = 2
        desk.open(clip)
        let history = comparison.history
        history.record(comparison)
        let f = clip.frameLength
        clip.racketDrafts = [10 * f: .rig(rig(10), fit)]
        history.record(comparison)
        desk.selected = [AnimateKey(kind: .drawn, time: 10 * f, channel: .racket2D)]
        AnimateEdit.move(desk, clip, by: 3 * f, host: host(refits))
        history.record(comparison)
        AnimateEdit.pose(desk, clip, joint: "RightArm", base: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), delta: SIMD3(20, 0, 0), at: 0.5)
        history.record(comparison)
        clip.animate.contact = 0.4
        clip.animate.plant = true
        history.record(comparison)
        history.undo(comparison)
        #expect(clip.animate.contact == nil && !clip.animate.plant)
        history.undo(comparison)
        #expect(clip.layers.allSatisfy { $0.joints["RightArm"] == nil })
        history.undo(comparison)
        #expect(clip.racketDrafts.keys.contains { abs($0 - 10 * f) < 1e-6 })
        history.redo(comparison)
        history.redo(comparison)
        history.redo(comparison)
        #expect(clip.racketDrafts.keys.contains { abs($0 - 13 * f) < 1e-6 })
        #expect(clip.layers.contains { $0.joints["RightArm"] != nil })
        #expect(clip.animate.contact == 0.4 && clip.animate.plant)
    }

    @Test func posingKeysYourLayerAndCopyPastes() {
        let clip = Clip(), desk = AnimateDesk(), refits = Counter()
        clip.trimEnd = 2
        desk.open(clip)
        AnimateEdit.pose(desk, clip, joint: "RightForeArm", base: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), delta: SIMD3(30, 0, 0), at: 0.5)
        #expect(clip.layers.count == 1 && clip.layers[0].name == "Animate")
        #expect(abs((clip.layers[0].joints["RightForeArm"]?.first?.quaternion.angle ?? 0) - .pi / 6) < 1e-4)
        desk.keyGroups = [.rightArm]
        desk.keyRacket = false
        AnimateEdit.copy(desk, clip, at: 0.5)
        AnimateEdit.paste(desk, clip, at: 1.0, host: host(refits))
        #expect(clip.layers[0].joints["RightForeArm"]?.count == 2)
        AnimateEdit.unpose(desk, clip, joint: "RightForeArm", at: 1.0)
        #expect(clip.layers[0].joints["RightForeArm"]?.count == 1)
    }
}
#endif
