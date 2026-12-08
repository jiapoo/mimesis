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
        plan.steps = (intro ? [ReelStep.opening()] : []) + steps + (outro ? [ReelStep.ending()] : [])
        return plan
    }

    @Test func theOpeningPlaysItAllThenEachStepStopsThenTheEndingPlaysItAllAgain() throws {
        var step = ReelStep(start: 1, end: 2)
        step.pause = 0.5
        let timeline = ReelTimeline(plan([step]), range: 0...6)
        // 6 s of opening, 1 s of step and its 0.5 s stop, 6 s of ending.
        #expect(abs(timeline.duration - 13.5) < 1e-9)
        #expect(timeline.parts.map(\.part) == [.step(0), .step(1), .step(2)])

        let opening = try #require(timeline.at(3))
        #expect(opening.part == .step(0) && abs(opening.clip - 3) < 1e-9)
        let playing = try #require(timeline.at(6.4))
        #expect(playing.part == .step(1) && abs(playing.clip - 1.4) < 1e-9 && abs(playing.local - 0.4) < 1e-9)
        // Stopped at the step's end, while its time still runs (so its marks go on moving).
        let stopped = try #require(timeline.at(7.2))
        #expect(stopped.part == .step(1) && abs(stopped.clip - 2) < 1e-9 && abs(stopped.local - 1.2) < 1e-9)
        let ending = try #require(timeline.at(10.5))
        #expect(ending.part == .step(2) && abs(ending.clip - 3) < 1e-9)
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
        // The ending comes in from dark to start with; the rest follow straight on.
        let usual = ReelTimeline(plan([ReelStep(start: 1, end: 2), ReelStep(start: 2, end: 3)]), range: 0...6)
        #expect(try #require(usual.at(5.98)).dip == 0 && (try #require(usual.at(6.02))).dip == 0)
        // (Each step: a second, then its usual stop of a second.)
        #expect(try #require(usual.at(7.98)).dip == 0 && (try #require(usual.at(8.02))).dip == 0)
        #expect(try #require(usual.at(9.98)).dip > 0.5 && (try #require(usual.at(10.02))).dip > 0.5)

        // A step that comes in from dark: dark either side of where it starts, not at the very start.
        var quiet = plan([ReelStep(start: 1, end: 2)], outro: false)
        var step = ReelStep(start: 1, end: 2)
        step.fade = true
        quiet.steps[1] = step
        let timeline = ReelTimeline(quiet, range: 0...6)
        #expect(try #require(timeline.at(0)).dip == 0)
        #expect(try #require(timeline.at(5.98)).dip > 0.5)
        #expect(try #require(timeline.at(6.02)).dip > 0.5)
        #expect(try #require(timeline.at(6.6)).dip == 0)
        #expect(try #require(timeline.at(timeline.duration)).dip == 0)

        // The ending (fading in from dark as it's made).
        let ended = ReelTimeline(plan([ReelStep(start: 1, end: 2)], intro: false), range: 0...6)
        #expect(try #require(ended.at(2.02)).dip > 0.5)
    }

    @Test func aReelKeptWithAnOpeningAndAnEndingComesBackWithThemAsSteps() throws {
        struct Old: Encodable {
            var steps: [ReelStep]
            var intro: ReelBookend
            var outro: ReelBookend
        }
        var intro = ReelBookend(title: ReelText("MY TITLE", "我的标题"), subtitle: ReelText("Watch", "看"))
        intro.speed = 0.5
        var outro = ReelBookend(title: "", subtitle: ReelText("Again", "再看"))
        outro.fade = false
        let data = try JSONEncoder().encode(Old(steps: [ReelStep(start: 1, end: 2), ReelStep(start: 2, end: 3)], intro: intro, outro: outro))
        var plan = try JSONDecoder().decode(ReelPlan.self, from: data)
        #expect(plan.steps.map(\.kind) == [.opening, .key, .key, .ending])
        #expect(plan.steps[0].title == ReelText("MY TITLE", "我的标题") && plan.steps[0].speed == 0.5)
        // (Its fade to dark at its end: the first step comes in from it.)
        #expect(plan.steps[1].fade)
        #expect(plan.steps[3].subtitle == ReelText("Again", "再看") && !plan.steps[3].fade)
        // The ending says the opening's title; the key steps are numbered without them.
        #expect(plan.title(of: 3) == ReelText("MY TITLE", "我的标题"))
        #expect(plan.number(of: 1) == 1 && plan.number(of: 2) == 2 && plan.number(of: 0) == nil)
        // Over the whole clip once it's known.
        plan.fit(to: 0...6)
        #expect(plan.steps[0].start == 0 && plan.steps[0].end == 6 && plan.steps[3].end == 6)
        // Saved again, as steps.
        let again = try JSONDecoder().decode(ReelPlan.self, from: JSONEncoder().encode(plan))
        #expect(again == plan)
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

    @Test func eachStepsCameraStartsAndEndsWhereSetMovingAtItsEndOrAllOfIt() throws {
        var step = ReelStep(start: 1, end: 3)
        step.pause = 0
        step.camera = ReelCamera(StageCamera(yaw: 0, pitch: 0.1, distance: 4))
        step.endCamera = ReelCamera(StageCamera(yaw: .pi / 2, pitch: 0.1, distance: 4))
        step.moveLength = 1
        var p = plan([step], intro: false, outro: false)
        let timeline = ReelTimeline(p, range: 0...6)
        // At the end (as it starts): still for its first second, then round to its end.
        let early = try #require(timeline.at(0.5)), late = try #require(timeline.at(1.98))
        #expect(abs(p.view(at: early).yaw) < 1e-9)
        #expect(abs(p.view(at: late).yaw - .pi / 2) < 0.01)
        let halfway = try #require(timeline.at(1.5))
        #expect(p.moveShare(0, at: early) == 0 && abs(p.moveShare(0, at: halfway) - 0.5) < 1e-9)
        // All the step: already moving half way through.
        p.steps[0].moveOver = .whole
        let middle = try #require(timeline.at(1))
        #expect(abs(p.view(at: middle).yaw - .pi / 4) < 0.01)

        // Turned by hand: near the start sets the start, near the end sets the end.
        p.setView(0, .behind, at: early)
        #expect(p.startCamera(of: 0).yaw == .pi)
        p.setView(0, .top, at: late)
        #expect(p.endCamera(of: 0)?.pitch == StageCamera.top.pitch && p.startCamera(of: 0).yaw == .pi)
        // The shortest way round: 350° to 10° goes forward 20°, not back 340°.
        let a = StageCamera(yaw: 350 * .pi / 180), b = StageCamera(yaw: 10 * .pi / 180)
        let half = ReelCamera.blend(a, b, 0.5).yaw.truncatingRemainder(dividingBy: 2 * .pi)
        #expect(abs(half) < 1e-6 || abs(half - 2 * .pi) < 1e-6)
    }

    @Test func aStepsCameraCopiesToOtherStepsAndAnOldMoveBecomesAnEnd() throws {
        var a = ReelStep(start: 1, end: 2), b = ReelStep(start: 2, end: 3)
        a.camera = ReelCamera(.side)
        a.endCamera = ReelCamera(.behind)
        a.moveLength = 2
        b.move = .orbitLeft
        var p = plan([a, b], intro: false, outro: false)
        // An old move: from the reel's view, over all the step; owning it keeps where it went.
        let went = try #require(p.endCamera(of: 1))
        p.ownCamera(1)
        #expect(p.steps[1].move == .none && p.steps[1].moveOver == .whole)
        #expect(p.steps[1].endCamera == ReelCamera(went) && p.steps[1].camera == p.camera)

        p.copyCamera(0, to: [0, 1])
        #expect(p.steps[1].camera == ReelCamera(.side) && p.steps[1].endCamera == ReelCamera(.behind))
        #expect(p.steps[1].moveOver == .end && p.steps[1].moveLength == 2)
        // Kept, and steps saved before have none of their own.
        let again = try JSONDecoder().decode(ReelPlan.self, from: JSONEncoder().encode(p))
        #expect(again.steps[1].camera == p.steps[1].camera && again.steps[1].endCamera == p.steps[1].endCamera)
        #expect(again.steps[1].moveLength == 2)
    }

    @Test func cameraAnglesAreKeptByNameAndKnownWhereverTheyreUsed() throws {
        var p = ReelPlan()
        p.savedAngles = [ReelAngle(name: "Low behind", camera: ReelCamera(StageCamera(yaw: .pi, pitch: 0.05, distance: 3)))]
        let again = try JSONDecoder().decode(ReelPlan.self, from: JSONEncoder().encode(p))
        #expect(again.savedAngles == p.savedAngles)
        // Known the other way round too (-180° is 180°), but not from further away.
        #expect(p.savedAngles[0].matches(StageCamera(yaw: -.pi, pitch: 0.05, distance: 3)))
        #expect(!p.savedAngles[0].matches(StageCamera(yaw: .pi, pitch: 0.05, distance: 5)))
        // Kept before there were any: none.
        #expect(try JSONDecoder().decode(ReelPlan.self, from: Data(#"{"steps":[]}"#.utf8)).savedAngles.isEmpty)
    }

    @Test func aStepLinkedToACameraAngleFollowsItUntilTurnedByHandOrTheAngleIsForgotten() throws {
        var step = ReelStep(start: 1, end: 3)
        step.pause = 0
        var p = plan([step, ReelStep(start: 3, end: 4)], intro: false, outro: false)
        let angle = ReelAngle(name: "Behind", camera: ReelCamera(.behind))
        p.savedAngles = [angle]
        p.link(0, end: false, to: angle.id)
        p.copyCamera(0, to: [1])
        // Changed, both steps follow it.
        p.savedAngles[0].camera = ReelCamera(.top)
        #expect(p.startCamera(of: 0).pitch == StageCamera.top.pitch && p.startCamera(of: 1).pitch == StageCamera.top.pitch)
        // Turned by hand: its own again.
        let moment = try #require(ReelTimeline(p, range: 0...6).at(0.2))
        p.setView(0, .side, at: moment)
        #expect(p.steps[0].startAngle == nil && p.startCamera(of: 0).yaw == StageCamera.side.yaw)
        // Forgotten: the step that followed it keeps where it looked from.
        p.forgetAngle(angle.id)
        #expect(p.savedAngles.isEmpty && p.steps[1].startAngle == nil && p.startCamera(of: 1).pitch == StageCamera.top.pitch)
        // Kept in the file.
        p.savedAngles = [angle]
        p.link(1, end: false, to: angle.id)
        let again = try JSONDecoder().decode(ReelPlan.self, from: JSONEncoder().encode(p))
        #expect(again.steps[1].startAngle == angle.id)
    }
}
