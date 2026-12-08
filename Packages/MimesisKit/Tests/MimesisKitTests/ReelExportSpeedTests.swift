@testable import MimesisKit
import Foundation
import MotionCore
import MotionKit
import SwiftUI
import Testing

/// How long a reel takes to make into a video, stage by stage. Runs only with `REEL_SPEED_MOTION` (a
/// `.motion.json`); writes the report to `REEL_SPEED_OUT` and the video beside it.
@MainActor
struct ReelExportSpeedTests {
    @Test func stages() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["REEL_SPEED_MOTION"], let out = environment["REEL_SPEED_OUT"] else { return }
        let raw = try Data(contentsOf: URL(fileURLWithPath: path))
        let motion = try JSONDecoder().decode(StoredMotion.self, from: ProjectSeal.open(raw) ?? raw).motion
        if let poses = environment["REEL_POSES_OUT"] {
            let some = stride(from: 0, to: motion.times.count, by: max(1, motion.times.count / 24)).compactMap { motion.pose(at: motion.times[$0]) }
            try JSONEncoder().encode(some).write(to: URL(fileURLWithPath: poses))
            return
        }
        let start = motion.times.first ?? 0, end = min((motion.times.last ?? 0), start + 3)
        var plan = ReelPlan()
        var step = ReelStep(start: start + 0.8, end: start + 1.6)
        step.pause = 0.5
        plan.steps = [step, ReelStep(start: start + 1.6, end: start + 2.4)]
        // (`REEL_KEYS`: the five key moments, with their marks, instead.)
        if environment["REEL_KEYS"] != nil { plan.startFiveKeys(over: start...end, hand: .right) }
        if let angles = environment["REEL_ANGLES"].flatMap(ReelAngles.init(rawValue:)) { plan.angles = angles }
        plan.splitAcross = environment["REEL_SPLIT"].flatMap(Double.init)
        let timeline = ReelTimeline(plan, range: start...end)
        let body = BodyCharacter.mannequin
        let started = Date()
        try await ReelExporter.export(plan: plan, timeline: timeline, figure: "A", hand: "RightHand",
                                      to: URL(fileURLWithPath: out + ".mp4"), frame: { t in
            guard let moment = timeline.at(t) else { return nil }
            var figure = StageFigure(id: "A", pose: motion.pose(at: moment.clip), color: .orange, character: body, grip: .right, racket: HandGrip())
            figure.gridDensity = Double(environment["REEL_GRID"] ?? "1") ?? 1
            return ReelExporter.Frame(figures: [figure], moment: moment, history: { _ in [] })
        }, progress: { _ in })
        let total = Date().timeIntervalSince(started)
        var report = "\(String(format: "%.1f", total)) s for \(String(format: "%.1f", timeline.duration)) s of reel (\(Int(timeline.duration * 30)) frames)\n"
        report += "  (of the 3D: posing \(String(format: "%.2f", StageRecorder.posing)) s, reading back \(String(format: "%.2f", StageRecorder.readBack)) s)\n"
        for (k, v) in ReelExporter.timings.sorted(by: { $0.value > $1.value }) { report += "  \(k): \(String(format: "%.2f", v)) s\n" }
        print(report)
        try report.write(toFile: out, atomically: false, encoding: .utf8)
    }
}
