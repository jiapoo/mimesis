@testable import MimesisKit
import Foundation
import MotionCore
import MotionKit
import Testing

/// A clip's 3D as a file of its own: sealed, and opening only on the video it was made for.
struct Motion3DFileTests {
    private func video(_ bytes: Int, seed: UInt8) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        try Data((0..<bytes).map { UInt8(truncatingIfNeeded: $0 &* 31) &+ seed }).write(to: url)
        return url
    }

    private func file(for url: URL) throws -> Data {
        let motion = Motion3D(times: [0, 0.1], poses: [Pose3D(joints: [.root: Vec3(0, 1, 0)]), Pose3D(joints: [.root: Vec3(0, 1, 0)])],
                              places: [nil, nil])
        return try Motion3DFile(video: Motion3DFile.video(url),
                                motion: StoredMotion(start: 0, end: 0.1, mirrored: false, motion: motion, racketHand: .left)).sealed()
    }

    @Test func itOpensOnItsOwnVideoOnly() throws {
        let mine = try video(20 << 20, seed: 1), other = try video(20 << 20, seed: 2)
        defer { try? FileManager.default.removeItem(at: mine); try? FileManager.default.removeItem(at: other) }
        let data = try file(for: mine)
        // Sealed: not readable as it is.
        #expect((try? JSONSerialization.jsonObject(with: data)) == nil)
        let opened = try Motion3DFile.open(data, for: mine, mirrored: false)
        #expect(opened.motion.racketHand == .left && opened.motion.motion.times == [0, 0.1])
        #expect(throws: Motion3DFile.Problem.self) { try Motion3DFile.open(data, for: other, mirrored: false) }
        #expect(throws: Motion3DFile.Problem.self) { try Motion3DFile.open(data, for: mine, mirrored: true) }
        #expect(throws: Motion3DFile.Problem.self) { try Motion3DFile.open(Data("nonsense".utf8), for: mine, mirrored: false) }
    }
}
