import Foundation
import MotionKit
import Testing
import simd
@testable import MimesisKit

/// Every edit Fix makes is kept: the frames put right on the video and not finished, the keys made on the
/// video, the keys and their smooth stretches, all come back from the racket's file as they went in.
@MainActor
struct SavedEditsTests {
    @Test func videoEditsComeBackFromTheFile() throws {
        let fit = PictureFit { p in SIMD2(p.x * 100 + 50, -p.y * 100 + 400) }
        let rig = RacketRig2D(grip: SIMD2(10, 20), top: SIMD2(30, 90), bottom: SIMD2(28, 60), side: SIMD2(8, 1), lean: -1)
        let drafts: [Double: RigDraft] = [1.25: .rig(rig, fit), 1.5: .hidden, 2: .detected]
        let key = RacketKey(time: 1, turn: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), size: 1, lift: .zero)
        let stored = StoredRacket(keys: [], shown: true, userKeys: [key], smoothFrom: [1], videoKeys: [1],
                                  drafts: drafts.map { StoredDraft(time: $0.key, draft: $0.value) })
        let back = try JSONDecoder().decode(StoredRacket.self, from: JSONEncoder().encode(stored))
        #expect(Dictionary((back.drafts ?? []).map { ($0.time, $0.draft) }, uniquingKeysWith: { a, _ in a }) == drafts)
        #expect(back.userKeys == [key])
        #expect(back.smoothFrom == [1])
        #expect(back.videoKeys == [1])
    }

    /// The racket's own 3D (Finish 3D), the frames set in 3D and the hidden 2D keys come back from the file,
    /// and each is an edit to the history; a project from before, with body marks in it, still opens.
    @Test func racket3DComesBackFromTheFile() throws {
        let camera = PictureCamera(focal: 1500, centre: SIMD2(960, -540), turn: simd_double3x3(simd_quatd(angle: 0.3, axis: SIMD3(0, 1, 0))), place: SIMD3(0.1, -1, -7))
        let pose = RacketPath3D.Pose(time: 1.5, grip: SIMD3(0.2, 1.1, 0.3), along: SIMD3(0, 1, 0), across: SIMD3(1, 0, 0), miss: 1.2, lean: -1)
        let path = RacketPath3D(poses: [pose], camera: camera, mm35: 26, lensFrom: "test")
        let fit = PictureFit { p in SIMD2(p.x * 100 + 50, -p.y * 100 + 400) }
        let rig = RacketRig2D(grip: SIMD2(10, 20), top: SIMD2(30, 90), bottom: SIMD2(28, 60), side: SIMD2(8, 1), lean: -1)
        let stored = StoredRacket(keys: [], shown: true, draftsHidden: [StoredDraft(time: 2, draft: .rig(rig, fit))], path3D: path, set3D: [pose])
        let back = try JSONDecoder().decode(StoredRacket.self, from: JSONEncoder().encode(stored))
        #expect(back.path3D == path)
        #expect(back.set3D == [pose])
        #expect(back.draftsHidden?.first?.draft == .rig(rig, fit))
        let old = #"{"keys":[],"shown":true,"body2D":[{"time":1.5,"joints":{"leftElbow":[120,-340]}}]}"#
        #expect((try? JSONDecoder().decode(StoredRacket.self, from: Data(old.utf8))) != nil)
        let clip = Clip()
        let before = EditHistory.Adjusted(clip)
        clip.racket3DSet = [1.5: pose]
        #expect(EditHistory.Adjusted(clip) != before)
        let set = EditHistory.Adjusted(clip)
        clip.racket3D = path
        #expect(EditHistory.Adjusted(clip) != set)
    }

    /// A frame put right on the video is an edit to the history: undo takes it back, and the project
    /// has something to save.
    @Test func videoEditsAreInTheHistory() {
        let clip = Clip()
        let before = EditHistory.Adjusted(clip)
        clip.racketDrafts = [1: .hidden]
        #expect(EditHistory.Adjusted(clip) != before)
    }
}
