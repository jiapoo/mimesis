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

    @Test func bodyMarksComeBackFromTheFile() throws {
        let marks: [Double: [String: SIMD2<Float>]] = [1.5: ["leftElbow": SIMD2(120, -340), "rightWrist": SIMD2(300.5, -410)]]
        let stored = StoredRacket(keys: [], shown: true, body2D: marks.map { StoredBodyKey(time: $0.key, joints: $0.value) })
        let back = try JSONDecoder().decode(StoredRacket.self, from: JSONEncoder().encode(stored))
        #expect(Dictionary((back.body2D ?? []).map { ($0.time, $0.joints) }, uniquingKeysWith: { a, _ in a }) == marks)
        let clip = Clip()
        let before = EditHistory.Adjusted(clip)
        clip.bodyDrafts = marks
        #expect(EditHistory.Adjusted(clip) != before)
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
