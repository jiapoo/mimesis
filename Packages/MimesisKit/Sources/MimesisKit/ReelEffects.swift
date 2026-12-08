import AVFoundation
import Foundation

// MARK: Sound effects in a reel

/// A sound at a moment of a reel: a whoosh as the racket swings, a hit at contact, a pop as a mark comes
/// in. Placed on the reel's own time (seconds from its start), each as loud as set.
struct ReelEffect: Codable, Hashable, Identifiable {
    var id = UUID()
    var kind: Kind
    /// When it sounds, in the reel's seconds.
    var at: Double
    /// 0 to 1.
    var volume = 0.8

    init(kind: Kind, at: Double) {
        self.kind = kind
        self.at = at
    }

    enum Kind: String, Codable, CaseIterable, Identifiable {
        case whoosh, hit, pop, click, ding, rise, thump
        var id: String { rawValue }
        var title: String {
            switch self {
            case .whoosh: String(localized: "Whoosh")
            case .hit: String(localized: "Hit")
            case .pop: String(localized: "Pop")
            case .click: String(localized: "Click")
            case .ding: String(localized: "Ding")
            case .rise: String(localized: "Rise")
            case .thump: String(localized: "Thump")
            }
        }
        var symbol: String {
            switch self {
            case .whoosh: "wind"
            case .hit: "tennisball.fill"
            case .pop: "circle.circle"
            case .click: "cursorarrow.click"
            case .ding: "bell.fill"
            case .rise: "arrow.up.right"
            case .thump: "waveform.path"
            }
        }
        /// What it's for, in a tip.
        var use: String {
            switch self {
            case .whoosh: String(localized: "the swing going through")
            case .hit: String(localized: "the ball on the strings")
            case .pop: String(localized: "a mark or a word coming in")
            case .click: String(localized: "a step changing")
            case .ding: String(localized: "the key moment, or a tip")
            case .rise: String(localized: "building up to the hit")
            case .thump: String(localized: "a foot landing, a stop")
            }
        }
    }
}

/// The effects' sounds, made by the app itself (no recordings): written once as small WAV files.
enum ReelEffectSounds {
    static let rate = 44_100.0

    static var folder: URL {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Mimesis/Reel effects", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// The sound's file (made the first time it's asked for).
    static func url(_ kind: ReelEffect.Kind) -> URL? {
        let url = folder.appendingPathComponent("\(kind.rawValue)-1.wav")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        let samples = make(kind)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let data = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for (i, s) in samples.enumerated() { data[i] = s }
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            try file.write(from: buffer)
        } catch { return nil }
        return url
    }

    /// How long a sound lasts, in seconds.
    static func length(_ kind: ReelEffect.Kind) -> Double {
        switch kind {
        case .whoosh: 0.55
        case .hit: 0.18
        case .pop: 0.12
        case .click: 0.04
        case .ding: 0.9
        case .rise: 0.6
        case .thump: 0.25
        }
    }

    /// The sound's samples (−1 to 1).
    static func make(_ kind: ReelEffect.Kind) -> [Float] {
        let n = Int(length(kind) * rate)
        var generator = SystemRandomNumberGenerator()
        func noise() -> Double { Double.random(in: -1...1, using: &generator) }
        var out = [Float](repeating: 0, count: n)
        // (A one-pole low pass, for noise made softer.)
        var low = 0.0, low2 = 0.0, phase = 0.0
        for i in 0..<n {
            let t = Double(i) / rate, share = Double(i) / Double(n)
            var v = 0.0
            switch kind {
            case .whoosh:
                // Noise swelling and fading, its pitch sweeping up then down.
                let sweep = 0.04 + 0.22 * sin(.pi * share)
                low += sweep * (noise() - low)
                low2 += sweep * (low - low2)
                v = (low - low2) * 4 * pow(sin(.pi * share), 2)
            case .hit:
                // A sharp crack over a short low knock.
                let crack = noise() * exp(-t * 90)
                phase += 2 * .pi * (180 + 300 * exp(-t * 40)) / rate
                v = 0.55 * crack + 0.6 * sin(phase) * exp(-t * 28)
            case .pop:
                phase += 2 * .pi * (900 * exp(-t * 18) + 250) / rate
                v = sin(phase) * exp(-t * 35)
            case .click:
                v = noise() * exp(-t * 400) + 0.5 * sin(2 * .pi * 2400 * t) * exp(-t * 250)
            case .ding:
                v = (0.6 * sin(2 * .pi * 1320 * t) + 0.25 * sin(2 * .pi * 2640 * t) + 0.1 * sin(2 * .pi * 3960 * t)) * exp(-t * 4.5)
                v *= min(1, t / 0.004)
            case .rise:
                phase += 2 * .pi * (280 + 900 * share * share) / rate
                v = 0.5 * sin(phase) * sin(.pi * share) * min(1, (1 - share) * 8)
                low += 0.1 * (noise() - low)
                v += 0.3 * low * share
            case .thump:
                phase += 2 * .pi * (70 + 90 * exp(-t * 30)) / rate
                v = sin(phase) * exp(-t * 16)
                v += 0.15 * noise() * exp(-t * 120)
            }
            out[i] = Float(max(-1, min(1, v * 0.9)))
        }
        // (Each to the same peak, then a few milliseconds' fade at the end so it doesn't click.)
        let peak = out.map { abs($0) }.max() ?? 1
        if peak > 0 { out = out.map { $0 / peak * 0.9 } }
        let tail = min(n, Int(0.005 * rate))
        for i in 0..<tail { out[n - 1 - i] *= Float(i) / Float(tail) }
        return out
    }
}

/// Plays a reel's effects as it plays: each when the reel's time goes past it.
@MainActor
final class ReelEffectPlayer {
    private var playing: [AVAudioPlayer] = []

    /// The reel's time went from `from` to `to` (forwards, as it plays): the effects in between sound.
    func passed(from: Double, to: Double, effects: [ReelEffect]) {
        guard to > from, to - from < 0.5 else { return }
        for effect in effects where effect.at > from && effect.at <= to { sound(effect) }
    }

    /// One effect, now (as when it's chosen or placed).
    func sound(_ effect: ReelEffect) {
        guard let url = ReelEffectSounds.url(effect.kind), let player = try? AVAudioPlayer(contentsOf: url) else { return }
        player.volume = Float(effect.volume)
        player.play()
        playing.removeAll { !$0.isPlaying }
        playing.append(player)
    }

    func stop() {
        playing.forEach { $0.stop() }
        playing = []
    }
}

extension ReelSongs {
    /// Lays the reel's sound under its video: the song (if any) and each effect at its moment. The video
    /// is copied as it is. Writes `to`.
    nonisolated static func mix(video: URL, music: ReelMusic?, effects: [ReelEffect], to target: URL) async throws {
        let composition = AVMutableComposition()
        let film = AVURLAsset(url: video)
        guard let picture = try await film.loadTracks(withMediaType: .video).first else { throw ReelExporter.Failure.cannotWrite("no picture") }
        let duration = try await film.load(.duration)
        guard let shown = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ReelExporter.Failure.cannotWrite("no picture")
        }
        try shown.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: picture, at: .zero)

        var levels: [AVMutableAudioMixInputParameters] = []
        var tracks: [AVMutableCompositionTrack] = []
        if let music {
            let song = AVURLAsset(url: music.url)
            if let sound = try await song.loadTracks(withMediaType: .audio).first,
               let heard = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let songLength = try await song.load(.duration)
                let from = CMTime(seconds: max(0, music.start), preferredTimescale: 44_100)
                let take = CMTimeMinimum(duration, songLength - from)
                if take > .zero {
                    try heard.insertTimeRange(CMTimeRange(start: from, duration: take), of: sound, at: .zero)
                    let level = AVMutableAudioMixInputParameters(track: heard)
                    level.setVolume(Float(music.volume), at: .zero)
                    if music.fadeOut {
                        let fade = CMTime(seconds: min(ReelMusic.fade, duration.seconds), preferredTimescale: 600)
                        level.setVolumeRamp(fromStartVolume: Float(music.volume), toEndVolume: 0, timeRange: CMTimeRange(start: duration - fade, duration: fade))
                    }
                    levels.append(level)
                    tracks.append(heard)
                }
            }
        }
        // Each effect on a track of its own (they may overlap), as loud as set.
        for effect in effects where effect.at < duration.seconds {
            guard let url = ReelEffectSounds.url(effect.kind) else { continue }
            let asset = AVURLAsset(url: url)
            guard let sound = try await asset.loadTracks(withMediaType: .audio).first,
                  let heard = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            let length = try await asset.load(.duration)
            let at = CMTime(seconds: max(0, effect.at), preferredTimescale: 44_100)
            let take = CMTimeMinimum(length, duration - at)
            guard take > .zero else { continue }
            try heard.insertTimeRange(CMTimeRange(start: .zero, duration: take), of: sound, at: at)
            let level = AVMutableAudioMixInputParameters(track: heard)
            level.setVolume(Float(effect.volume), at: .zero)
            levels.append(level)
            tracks.append(heard)
        }
        guard !tracks.isEmpty else {
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.copyItem(at: video, to: target)
            return
        }
        let mix = AVMutableAudioMix()
        mix.inputParameters = levels
        try await write(composition: composition, picture: (shown, picture), sound: tracks, mix: mix, to: target)
    }
}
