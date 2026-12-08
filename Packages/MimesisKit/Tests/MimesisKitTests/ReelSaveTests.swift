@testable import MimesisKit
import Foundation
import MotionKit
import Testing

/// A clip's reel is saved with the project and opens again as it was (opt-in: set MIMESIS_CLIP_A).
@MainActor
struct ReelSaveTests {
    nonisolated static let path = ProcessInfo.processInfo.environment["MIMESIS_CLIP_A"]

    @Test(.enabled(if: path != nil))
    func aReelIsSavedWithTheProjectAndOpensAsItWas() async throws {
        let files = FileManager.default
        let home = files.temporaryDirectory.appendingPathComponent("mimesis-reel-\(UUID().uuidString)")
        try files.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: home) }
        let original = home.appendingPathComponent("swing.mp4")
        try files.copyItem(at: URL(fileURLWithPath: Self.path!), to: original)

        let store = ComparisonStore(folder: home.appendingPathComponent("store"))
        let comparison = Comparison()
        await comparison.clips[0].open(original)
        var plan = ReelPlan()
        plan.startFiveKeys(over: 0...2, hand: .right)
        let end = try #require(plan.index(of: .ending))
        plan.steps[end].title = ReelText("ALL OF IT", "全部")
        plan.steps.insert(.opening(title: ReelText("MY TITLE", "我的标题")), at: 0)
        plan.look[.title].size = 30
        plan.look.words = ReelPoint(x: 24, y: 70)
        plan.angles = .four
        plan.inset = ReelRect(x: 0.1, y: 0.2, w: 0.3, h: 0.3)
        comparison.clips[0].reel = plan

        let file = home.appendingPathComponent("Reel.mimesis")
        #expect(store.save(comparison, to: file))
        // Edited and saved over.
        comparison.clips[0].reel?.steps[1].title = ReelText("CHANGED", "改了")
        #expect(store.saveCurrent(comparison))

        let reopened = Comparison()
        #expect(await ComparisonStore(folder: home.appendingPathComponent("store")).open(file, into: reopened))
        let kept = try #require(reopened.clips[0].reel)
        #expect(kept.steps[1].title == ReelText("CHANGED", "改了"))
        #expect(kept == comparison.clips[0].reel)

        // Edited again and not saved: the next launch still shows it as it was left.
        comparison.clips[0].reel?.steps[end + 1].title = ReelText("NOT SAVED YET", "还没保存")
        store.remember(comparison)
        let next = Comparison()
        await ComparisonStore(folder: home.appendingPathComponent("store")).restoreLast(into: next)
        #expect(next.clips[0].reel?.steps[end + 1].title == ReelText("NOT SAVED YET", "还没保存"))
    }

    @Test(.enabled(if: path != nil))
    func aSavedReelComesBackWhenTheAppStartsAgain() async throws {
        let files = FileManager.default
        let home = files.temporaryDirectory.appendingPathComponent("mimesis-relaunch-\(UUID().uuidString)")
        try files.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: home) }
        let original = home.appendingPathComponent("forehand.mov")
        try files.copyItem(at: URL(fileURLWithPath: Self.path!), to: original)

        let store = ComparisonStore(folder: home.appendingPathComponent("store"))
        let comparison = Comparison()
        await comparison.clips[0].open(original)
        var plan = ReelPlan()
        plan.header = ReelText("111111 FOREHAND · KEYS", "我的正手 · 要点")
        comparison.clips[0].reel = plan
        #expect(store.save(comparison, to: home.appendingPathComponent("right.mimesis")))
        store.remember(comparison)
        // (Only what the comparison remembered: not the reel kept with it.)
        try? files.removeItem(at: home.appendingPathComponent("store").appendingPathComponent("Last reels.json"))

        let next = Comparison()
        await ComparisonStore(folder: home.appendingPathComponent("store")).restoreLast(into: next)
        #expect(next.clips[0].isLoaded)
        #expect(next.clips[0].reel?.header == ReelText("111111 FOREHAND · KEYS", "我的正手 · 要点"))
    }

    @Test func theEndingSaysItsOwnTitleOrTheOpeningsOnlyWhenThereIsOne() {
        var plan = ReelPlan()
        let end = plan.steps.count - 1
        #expect(plan.title(of: end) == ReelText("", ""))
        plan.steps.insert(.opening(title: ReelText("OPENING", "开头")), at: 0)
        #expect(plan.title(of: end + 1) == ReelText("OPENING", "开头"))
        plan.steps[end + 1].title = ReelText("ENDING", "结尾")
        #expect(plan.title(of: end + 1) == ReelText("ENDING", "结尾"))
    }
}
