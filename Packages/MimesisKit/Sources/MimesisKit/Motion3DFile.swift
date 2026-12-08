import CryptoKit
import Foundation
import MotionCore
import MotionKit
import UniformTypeIdentifiers

/// One video's body in 3D as a file of its own (`.mimesis3d`), to send or keep apart from a project:
/// the movement found, what was set by hand on it, and the racket found. Sealed (only Mimesis reads
/// it), and tied to its video: it opens only on that same video.
struct Motion3DFile: Codable {
    /// Which video it was made for: its size and a fingerprint of its bytes.
    struct Video: Codable, Equatable {
        var name: String
        var size: Int64
        var print: String
    }

    var version = 1
    var video: Video
    var motion: StoredMotion
    var adjustments: StoredAdjustments?
    var racket: StoredRacket?

    static let fileExtension = "mimesis3d"
    static var type: UTType { UTType(filenameExtension: fileExtension) ?? .data }

    /// Why a file won't open on a video.
    enum Problem: LocalizedError {
        case unreadable, otherVideo(String), mirrored
        var errorDescription: String? {
            switch self {
            case .unreadable: String(localized: "This isn't a 3D file Mimesis can read.")
            case .otherVideo(let name): String(localized: "This 3D was made for another video (“\(name)”), not this one: it would move out of step with it. Open it on the video it was made from.")
            case .mirrored: String(localized: "This 3D was made for the video the other way round. Turn the clip back (Edit Clip) and import it again.")
            }
        }
    }

    /// A video's fingerprint: its size, and SHA-256 of its first and last 8 MB (a changed, trimmed or
    /// re-encoded copy gives another).
    static func video(_ url: URL) throws -> Video {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let size = Int64(try handle.seekToEnd())
        let reach: UInt64 = 8 << 20
        var hash = SHA256()
        withUnsafeBytes(of: size.littleEndian) { hash.update(bufferPointer: $0) }
        try handle.seek(toOffset: 0)
        if let start = try handle.read(upToCount: Int(reach)) { hash.update(data: start) }
        if UInt64(size) > reach {
            try handle.seek(toOffset: UInt64(size) - min(reach, UInt64(size) - reach))
            if let end = try handle.readToEnd() { hash.update(data: end) }
        }
        let print = hash.finalize().map { String(format: "%02x", $0) }.joined()
        return Video(name: url.lastPathComponent, size: size, print: print)
    }

    func sealed() throws -> Data { try ProjectSeal.seal(JSONEncoder().encode(self)) }

    /// The file's contents, if it opens on this video (as it is, mirrored or not).
    static func open(_ data: Data, for video: URL, mirrored: Bool) throws -> Motion3DFile {
        guard let plain = ProjectSeal.open(data), let file = try? JSONDecoder().decode(Motion3DFile.self, from: plain),
              !file.motion.motion.isEmpty else { throw Problem.unreadable }
        let here = try Self.video(video)
        guard here.size == file.video.size, here.print == file.video.print else { throw Problem.otherVideo(file.video.name) }
        guard file.motion.mirrored == mirrored else { throw Problem.mirrored }
        return file
    }
}
