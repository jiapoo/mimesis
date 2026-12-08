@testable import MimesisKit
import Foundation
import MotionKit
import Testing

/// A reel made from a clip's 3D: its own time (the opening, the steps with their stops, the ending), its
/// words in two languages, and undoing its edits.
@MainActor
struct Reel3DTests {
    private func plan(_ steps: [ReelStep], intro: Bool = true, outro: Bool = true) -> ReelPlan {
        var plan = ReelPlan()
        plan.steps = steps
        plan.intro.on = intro
        plan.outro.on = outro
        return plan
    }

    @Test func theOpeningPlaysItAllThenEachStepStopsThenTheEndingPlaysItAllAgain() throws {
        var step = ReelStep(start: 1, end: 2)
        step.pause = 0.5
        let timeline = ReelTimeline(plan([step]), range: 0...6)
        // 6 s of opening, 1 s of step and its 0.5 s stop, 6 s of ending.
        #expect(abs(timeline.duration - 13.5) < 1e-9)
        #expect(timeline.parts.map(\.part) == [.intro, .step(0), .outro])

        let opening = try #require(timeline.at(3))
        #expect(opening.part == .intro && abs(opening.clip - 3) < 1e-9)
        let playing = try #require(timeline.at(6.4))
        #expect(playing.part == .step(0) && abs(playing.clip - 1.4) < 1e-9 && abs(playing.local - 0.4) < 1e-9)
        // Stopped at the step's end, while its time still runs (so its marks go on moving).
        let stopped = try #require(timeline.at(7.2))
        #expect(stopped.part == .step(0) && abs(stopped.clip - 2) < 1e-9 && abs(stopped.local - 1.2) < 1e-9)
        let ending = try #require(timeline.at(10.5))
        #expect(ending.part == .outro && abs(ending.clip - 3) < 1e-9)
    }

    @Test func aStepStopsAtItsKeyMomentAndPlaysSlowlyWhenAsked() throws {
        var step = ReelStep(start: 1, end: 2)
        step.pauseAt = 1.5
        step.pause = 0.5
        step.speed = 0.5
        let timeline = ReelTimeline(plan([step], intro: false, outro: false), range: 0...6)
        // 1 → 1.5 at half speed (1 s), the stop (0.5 s), 1.5 → 2 at half speed (1 s).
        #expect(abs(timeline.duration - 2.5) < 1e-9)
        #expect(abs(try #require(timeline.at(0.5)).clip - 1.25) < 1e-9)
        #expect(abs(try #require(timeline.at(1.3)).clip - 1.5) < 1e-9)
        #expect(abs(try #require(timeline.at(2.0)).clip - 1.75) < 1e-9)
    }

    @Test func itPlaysOnAsOneVideoUnlessAPartFadesInFromDark() throws {
        // The opening goes to dark into the steps, and the ending comes in from dark, unless turned off.
        let usual = ReelTimeline(plan([ReelStep(start: 1, end: 2), ReelStep(start: 2, end: 3)]), range: 0...6)
        #expect(try #require(usual.at(5.98)).dip > 0.5)
        #expect(try #require(usual.at(7.98)).dip == 0 && (try #require(usual.at(8.02))).dip == 0)
        #expect(try #require(usual.at(10.02)).dip > 0.5)

        var quiet = plan([ReelStep(start: 1, end: 2)])
        quiet.intro.fade = false
        quiet.outro.fade = false
        let straight = ReelTimeline(quiet, range: 0...6)
        #expect(try #require(straight.at(5.98)).dip == 0)
        #expect(try #require(straight.at(6.02)).dip == 0)

        var step = ReelStep(start: 1, end: 2)
        step.fade = true
        quiet.steps = [step]
        let timeline = ReelTimeline(quiet, range: 0...6)
        #expect(try #require(timeline.at(0)).dip == 0)
        #expect(try #require(timeline.at(5.98)).dip > 0.5)
        #expect(try #require(timeline.at(6.02)).dip > 0.5)
        #expect(try #require(timeline.at(6.6)).dip == 0)
        #expect(try #require(timeline.at(timeline.duration)).dip == 0)
    }

    @Test func wordsKeptBeforeThereWereTwoLanguagesOpenAsEnglish() throws {
        let old = #"{"header":"ALCARAZ","steps":[{"start":1,"end":2,"title":"LOAD","subtitle":"","tip":"","marks":[]}]}"#
        let plan = try JSONDecoder().decode(ReelPlan.self, from: Data(old.utf8))
        #expect(plan.header == ReelText("ALCARAZ"))
        #expect(plan.steps.first?.title[.en] == "LOAD" && plan.steps.first?.title[.zh] == "")
        #expect(plan.steps.first?.pause == 1)
        // And what's written now reads back the same.
        var both = plan
        both.header.zh = "阿尔卡拉斯"
        both.language = .zh
        let again = try JSONDecoder().decode(ReelPlan.self, from: JSONEncoder().encode(both))
        #expect(again == both)
    }

    @Test func wordsInOneLanguageOnlyAreCounted() {
        var plan = ReelPlan()
        plan.startFiveKeys(over: 0...5, hand: .right)
        #expect(plan.texts.filter(\.untranslated).isEmpty)
        plan.steps[0].subtitle.zh = ""
        #expect(plan.texts.filter(\.untranslated).count == 1)
    }

    @Test func reelEditsUndoAndRedoButTurningItsViewsDoesNot() {
        let comparison = Comparison()
        let clip = comparison.clips[0]
        comparison.history.record(comparison)
        clip.reel = ReelPlan()
        comparison.history.record(comparison)
        clip.reel?.skin = .clay
        comparison.history.record(comparison)
        #expect(comparison.history.canUndo)

        // Turning a view isn't an edit.
        let before = comparison.history.revision
        clip.reel?.camera.yaw = 2
        comparison.history.record(comparison)
        #expect(comparison.history.revision == before)

        comparison.history.undo(comparison)
        #expect(clip.reel?.skin == ReelPlan().skin)
        // (The view stays where it was turned.)
        #expect(clip.reel?.camera.yaw == 2)
        comparison.history.redo(comparison)
        #expect(clip.reel?.skin == .clay)
        comparison.history.undo(comparison)
        comparison.history.undo(comparison)
        #expect(clip.reel == nil)
    }

    @Test func theSongFadesOutAtTheEndAndIsKeptWithThePlan() throws {
        var music = ReelMusic(file: "song.m4a", name: "song", length: 120)
        music.volume = 0.6
        #expect(abs(music.gain(at: 2, of: 10) - 0.6) < 1e-9)
        #expect(abs(music.gain(at: 10 - ReelMusic.fade / 2, of: 10) - 0.3) < 1e-9)
        #expect(music.gain(at: 10, of: 10) == 0)
        music.fadeOut = false
        #expect(abs(music.gain(at: 10, of: 10) - 0.6) < 1e-9)

        var plan = ReelPlan()
        plan.music = music
        let again = try JSONDecoder().decode(ReelPlan.self, from: JSONEncoder().encode(plan))
        #expect(again.music == music)
    }

    @Test func everyLayoutKeepsItsViewsOnTheReelAndTheSmallViewWhereItWasPut() {
        let reel = CGRect(origin: .zero, size: ReelFrame.size)
        var plan = ReelPlan()
        for angles in ReelAngles.allCases {
            plan.angles = angles
            let slots = ReelFrame.slots(plan)
            #expect(slots.allSatisfy { reel.contains($0.rect) })
            #expect(slots.first?.camera == 0)
        }
        plan.angles = .three
        #expect(ReelFrame.slots(plan).map(\.camera) == [0, 1, 2])
        plan.angles = .four
        #expect(ReelFrame.slots(plan).map(\.camera) == [0, 1, 2, 3])

        // The small view starts at the bottom right, and stays on the reel however it's dragged.
        plan.angles = .inset
        let small = ReelFrame.slots(plan)[1].rect
        #expect(small.maxX > 340 && small.maxY > 620)
        plan.inset = ReelRect(x: -0.5, y: 2, w: 0.9, h: 0.05)
        #expect(reel.contains(ReelFrame.slots(plan)[1].rect))
        // Each view's own cameras: turning one doesn't turn another, and isn't an edit to undo.
        plan.setCamera(3, ReelCamera(.top))
        #expect(plan.camera(3) == ReelCamera(.top) && plan.camera(2) == ReelPlan().camera(2))
    }

    @Test func theWordsLookAndPlaceAreKeptAndOldReelsStartAsUsual() throws {
        var plan = ReelPlan()
        #expect(plan.look[.title].size == 34 && plan.look.top == ReelWords.topStart)
        plan.look[.title].size = 40
        plan.look[.subtitle].color = "#D8F53A"
        plan.look[.header].font = .rounded
        plan.look.words = ReelPoint(x: 30, y: 90)
        let again = try JSONDecoder().decode(ReelPlan.self, from: JSONEncoder().encode(plan))
        #expect(again.look == plan.look)
        // Kept before words had a look: as they start.
        let old = try JSONDecoder().decode(ReelPlan.self, from: Data(#"{"steps":[]}"#.utf8))
        #expect(old.look == ReelWords())
        // Tags on the body stay below the words, wherever they're moved.
        plan.angles = .stacked
        #expect(ReelFrame.slots(plan).allSatisfy { $0.rect.minY + $0.safe.minY >= CGFloat(plan.look.bottom) - 0.5 })
    }
}
