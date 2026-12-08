import AVFoundation
import Foundation

/// A song under a reel: which, from where in it, how loud, and whether it fades out at the end.
struct ReelMusic: Codable, Hashable {
    /// The song's file in the music kept for reels (`ReelSongs.folder`); a project keeps a copy beside its videos.
    var file: String
    /// What it's called (its file's name, without the extension).
    var name: String
    /// How long the song is, in seconds.
    var length: Double
    /// Where in the song the reel starts, in seconds.
    var start = 0.0
    /// 0 to 1.
    var volume = 0.8
    /// Fades out over the last seconds of the reel.
    var fadeOut = true

    /// How long the fade at the end takes.
    static let fade = 1.5

    init(file: String, name: String, length: Double) {
        self.file = file
        self.name = name
        self.length = length
    }

    private enum Keys: String, CodingKey { case file, name, length, start, volume, fadeOut }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        file = try c.decode(String.self, forKey: .file)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? (file as NSString).deletingPathExtension
        length = try c.decodeIfPresent(Double.self, forKey: .length) ?? 0
        start = try c.decodeIfPresent(Double.self, forKey: .start) ?? 0
        volume = try c.decodeIfPresent(Double.self, forKey: .volume) ?? 0.8
        fadeOut = try c.decodeIfPresent(Bool.self, forKey: .fadeOut) ?? true
    }

    /// How loud it is at a moment of a reel `total` seconds long (the fade at the end taken in).
    func gain(at time: Double, of total: Double) -> Double {
        guard fadeOut, total > 0 else { return volume }
        let left = total - time
        return volume * min(1, max(0, left / min(Self.fade, total)))
    }

    /// Where the song's file is.
    var url: URL { ReelSongs.folder.appendingPathComponent(file) }
}

/// The songs picked for reels, kept in Application Support/Mimesis/Reel music, so a reel's song is there
/// whatever happens to the file it was picked from.
enum ReelSongs {
    static var folder: URL {
        let folder = ComparisonStore.supportFolder.appendingPathComponent("Reel music", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    enum Failure: LocalizedError {
        case noSound
        var errorDescription: String? { String(localized: "That file has no sound Mimesis can play.") }
    }

    /// Keeps a copy of a song picked by the user, and reads how long it is.
    static func add(_ picked: URL) async throws -> ReelMusic {
        let accessing = picked.startAccessingSecurityScopedResource()
        defer { if accessing { picked.stopAccessingSecurityScopedResource() } }
        let files = FileManager.default
        let size = { (url: URL) in try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize }
        var name = picked.lastPathComponent
        var copy = folder.appendingPathComponent(name)
        // The same song again: the copy kept; another of the same name: a number.
        var n = 2
        while files.fileExists(atPath: copy.path), size(copy) != size(picked) {
            name = "\(picked.deletingPathExtension().lastPathComponent) \(n).\(picked.pathExtension)"
            copy = folder.appendingPathComponent(name)
            n += 1
        }
        if !files.fileExists(atPath: copy.path) { try files.copyItem(at: picked, to: copy) }
        let asset = AVURLAsset(url: copy)
        guard try await !asset.loadTracks(withMediaType: .audio).isEmpty else {
            try? files.removeItem(at: copy)
            throw Failure.noSound
        }
        let length = try await asset.load(.duration).seconds
        return ReelMusic(file: name, name: picked.deletingPathExtension().lastPathComponent, length: length.isFinite ? length : 0)
    }

    /// A project's copy of a song (`project`), kept again if it isn't here (a project from another Mac).
    static func restore(_ music: ReelMusic, from project: URL) {
        let here = music.url
        let there = project.appendingPathComponent(ReelSongs.projectFile(music))
        if !FileManager.default.fileExists(atPath: here.path), FileManager.default.fileExists(atPath: there.path) {
            try? FileManager.default.copyItem(at: there, to: here)
        }
    }

    /// The song's name in a project (apart from the videos).
    static func projectFile(_ music: ReelMusic) -> String { "Reel music - " + music.file }

    /// Lays a reel's song under its video: from where it starts in the song, as loud as set, fading out at the
    /// end; the video is copied as it is. Writes `to`.
    nonisolated static func mix(video: URL, music: ReelMusic, to target: URL) async throws {
        let composition = AVMutableComposition()
        let film = AVURLAsset(url: video)
        guard let picture = try await film.loadTracks(withMediaType: .video).first else { throw ReelExporter.Failure.cannotWrite("no picture") }
        let duration = try await film.load(.duration)
        guard let shown = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ReelExporter.Failure.cannotWrite("no picture")
        }
        try shown.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: picture, at: .zero)

        let song = AVURLAsset(url: music.url)
        guard let sound = try await song.loadTracks(withMediaType: .audio).first,
              let heard = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ReelSongs.Failure.noSound
        }
        let songLength = try await song.load(.duration)
        let from = CMTime(seconds: max(0, music.start), preferredTimescale: 44_100)
        let take = CMTimeMinimum(duration, songLength - from)
        guard take > .zero else {
            // (Started past its end: the video as it is.)
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.copyItem(at: video, to: target)
            return
        }
        try heard.insertTimeRange(CMTimeRange(start: from, duration: take), of: sound, at: .zero)
        let level = AVMutableAudioMixInputParameters(track: heard)
        level.setVolume(Float(music.volume), at: .zero)
        if music.fadeOut {
            let fade = CMTime(seconds: min(ReelMusic.fade, duration.seconds), preferredTimescale: 600)
            level.setVolumeRamp(fromStartVolume: Float(music.volume), toEndVolume: 0, timeRange: CMTimeRange(start: duration - fade, duration: fade))
        }
        let mix = AVMutableAudioMix()
        mix.inputParameters = [level]

        // Read: the picture as it is, the song mixed (to plain sound).
        let reader = try AVAssetReader(asset: composition)
        let pictureOut = AVAssetReaderTrackOutput(track: shown, outputSettings: nil)
        let soundOut = AVAssetReaderAudioMixOutput(audioTracks: [heard], audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
        soundOut.audioMix = mix
        reader.add(pictureOut)
        reader.add(soundOut)

        // Write: the picture copied, the sound as AAC.
        try? FileManager.default.removeItem(at: target)
        let writer = try AVAssetWriter(outputURL: target, fileType: .mp4)
        let format = try await picture.load(.formatDescriptions).first
        let pictureIn = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format)
        let soundIn = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 192_000,
        ])
        pictureIn.expectsMediaDataInRealTime = false
        soundIn.expectsMediaDataInRealTime = false
        writer.add(pictureIn)
        writer.add(soundIn)
        guard reader.startReading() else { throw ReelExporter.Failure.cannotWrite(reader.error?.localizedDescription ?? "") }
        guard writer.startWriting() else { throw ReelExporter.Failure.cannotWrite(writer.error?.localizedDescription ?? "") }
        writer.startSession(atSourceTime: .zero)

        // Both, a little of each in turn (the writer holds back whichever is ahead).
        var pictureDone = false, soundDone = false
        while !(pictureDone && soundDone) {
            if Task.isCancelled {
                reader.cancelReading()
                writer.cancelWriting()
                try? FileManager.default.removeItem(at: target)
                throw CancellationError()
            }
            var moved = false
            func pass(_ output: AVAssetReaderOutput, _ input: AVAssetWriterInput, _ done: inout Bool) {
                while !done, input.isReadyForMoreMediaData {
                    if let sample = output.copyNextSampleBuffer() {
                        input.append(sample)
                        moved = true
                    } else {
                        input.markAsFinished()
                        done = true
                    }
                }
            }
            pass(pictureOut, pictureIn, &pictureDone)
            pass(soundOut, soundIn, &soundDone)
            if reader.status == .failed { throw ReelExporter.Failure.cannotWrite(reader.error?.localizedDescription ?? "") }
            if writer.status == .failed { throw ReelExporter.Failure.cannotWrite(writer.error?.localizedDescription ?? "") }
            if !moved { try await Task.sleep(for: .milliseconds(2)) }
        }
        await writer.finishWriting()
        if writer.status != .completed { throw ReelExporter.Failure.cannotWrite(writer.error?.localizedDescription ?? "") }
    }
}

/// Plays a reel's song in step with the reel (`ReelPlayer`).
@MainActor
final class ReelSound {
    private var player: AVAudioPlayer?
    private var file: String?

    /// Keeps the song in step: playing from where the reel is in it, as loud as it should be there; still
    /// when the reel is (or past the song's end).
    func follow(_ music: ReelMusic?, time: Double, total: Double, playing: Bool) {
        guard let music else { stop(); return }
        if file != music.file {
            stop()
            player = try? AVAudioPlayer(contentsOf: music.url)
            player?.prepareToPlay()
            file = music.file
        }
        guard let player else { return }
        let at = music.start + time
        guard playing, at < player.duration - 0.02 else {
            if player.isPlaying { player.pause() }
            return
        }
        player.volume = Float(music.gain(at: time, of: total))
        // (Jumped, looped round, or drifted: put back.)
        if !player.isPlaying || abs(player.currentTime - at) > 0.08 { player.currentTime = at }
        if !player.isPlaying { player.play() }
    }

    func stop() {
        player?.stop()
        player = nil
        file = nil
    }
}
