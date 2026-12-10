import AVFoundation
import CoreVideo
import MotionCore
import MotionKit
import SwiftUI

/// A reel made into a video: 1080 × 1920 at 30 frames a second, H.264. Each frame is drawn as the reel
/// shows on the screen: its views of the body (drawn off the screen), the marks on them, the words over
/// it all, and the dip between parts.
@MainActor
final class ReelExporter {
    static let width = 1080, height = 1920, fps = 30
    /// The reel is laid out 360 points across (`ReelTitles`, `ReelMarks`): three pixels to a point.
    static let canvas = CGSize(width: 360, height: 640)
    static let pixels: CGFloat = 3

    /// Seconds spent in each stage of the last export (for tests).
    nonisolated(unsafe) static var timings: [String: Double] = [:]
    private static var clock = Date()
    private static func lap(_ name: String) { timings[name, default: 0] += Date().timeIntervalSince(clock); clock = Date() }

    /// What one frame shows: the figures (posed for the moment), and their marks' trail.
    struct Frame {
        var figures: [StageFigure]
        var moment: ReelTimeline.Moment
        var history: (Double) -> [(pose: Pose3D, shift: Vec3)]
    }

    enum Failure: LocalizedError {
        case cannotWrite(String)
        var errorDescription: String? {
            switch self {
            case .cannotWrite(let why): "The video couldn't be written: \(why)"
            }
        }
    }

    /// Writes the reel to `url`, a frame at a time. `frame` gives what's shown at a moment of the reel;
    /// `progress` is told how far through (0 to 1); a cancelled task stops it (and leaves no file).
    static func export(plan: ReelPlan, timeline: ReelTimeline, figure: String, hand: String, to url: URL,
                       frame: (Double) -> Frame?, progress: (Double) -> Void) async throws {
        // A recorder for each view, as big as it is in the video.
        let slots = ReelFrame.slots(plan)
        var recorders: [StageRecorder] = []
        for slot in slots {
            let recorder = try StageRecorder(width: Int((slot.rect.width * pixels).rounded()), height: Int((slot.rect.height * pixels).rounded()))
            await recorder.prepare()
            recorders.append(recorder)
        }

        try? FileManager.default.removeItem(at: url)
        let writer: AVAssetWriter
        do { writer = try AVAssetWriter(outputURL: url, fileType: .mp4) } catch { throw Failure.cannotWrite(error.localizedDescription) }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 16_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw Failure.cannotWrite(writer.error?.localizedDescription ?? "") }
        writer.startSession(atSourceTime: .zero)

        // What stays the same in every frame (the backdrop, the views' panels and shadows), drawn once.
        guard let backdrop = backdrop(slots) else { throw Failure.cannotWrite("no backdrop") }
        let count = max(1, Int((timeline.duration * Double(fps)).rounded()))
        timings = [:]
        clock = Date()
        do {
            for index in 0..<count {
                try Task.checkCancellation()
                let t = Double(index) / Double(fps)
                guard let shown = frame(t) else { continue }
                lap("pose")
                while !input.isReadyForMoreMediaData {
                    try await Task.sleep(for: .milliseconds(5))
                }
                lap("encoder")
                guard let pool = adaptor.pixelBufferPool else { throw Failure.cannotWrite(writer.error?.localizedDescription ?? "no buffers") }
                var made: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
                guard let buffer = made else { throw Failure.cannotWrite("no buffer") }
                try await draw(shown, plan: plan, figure: figure, hand: hand, slots: slots, recorders: recorders, backdrop: backdrop, into: buffer)
                lap("wait")
                adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(fps)))
                progress(Double(index + 1) / Double(count))
            }
        } catch {
            input.markAsFinished()
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw Failure.cannotWrite(writer.error?.localizedDescription ?? "") }
    }

    /// One frame of the reel, drawn into a video frame.
    private static func draw(_ shown: Frame, plan: ReelPlan, figure: String, hand: String, slots: [ReelSlot],
                             recorders: [StageRecorder], backdrop: CGImage, into buffer: CVPixelBuffer) async throws {
        let moment = shown.moment
        let step: ReelStep? = { if case .step(let i) = moment.part, plan.steps.indices.contains(i) { return plan.steps[i] }; return nil }()

        // Each view: the body, then its marks.
        var views: [(body: CGImage, marks: CGImage?)] = []
        for (slot, recorder) in zip(slots, recorders) {
            var camera = slot.camera == 0 ? plan.view(at: moment) : plan.camera(slot.camera).camera
            camera.distance *= slot.zoom
            lap("draw")
            let body = try await recorder.render(shown.figures, camera: camera, floor: plan.floor, floorTurn: plan.courtTurn * .pi / 180, floorSpot: plan.courtSpot, court: plan.court)
            lap("render 3D")
            let marks = ReelMarks(projection: recorder.projection(in: slot.rect.size), step: step, time: moment.local, figure: figure,
                                  history: shown.history, scale: slot.markScale, hand: hand, language: plan.language, safe: slot.safe)
                .frame(width: slot.rect.width, height: slot.rect.height)
            views.append((body, picture(of: marks)))
            lap("marks")
        }
        let words = picture(of: ReelTitles(plan: plan, part: moment.part, time: moment.local, scale: 1)
            .frame(width: canvas.width, height: canvas.height))
        lap("titles")
        defer { lap("compose") }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space,
                                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        else { return }
        // Points from the top left, as SwiftUI lays the reel out.
        c.translateBy(x: 0, y: CGFloat(height))
        c.scaleBy(x: pixels, y: -pixels)
        c.interpolationQuality = .high

        func image(_ picture: CGImage, in rect: CGRect) {
            c.saveGState()
            c.translateBy(x: rect.minX, y: rect.maxY)
            c.scaleBy(x: 1, y: -1)
            c.draw(picture, in: CGRect(origin: .zero, size: rect.size))
            c.restoreGState()
        }

        // (Every pixel is covered by the backdrop: nothing to clear first.)
        c.setBlendMode(.copy)
        image(backdrop, in: CGRect(origin: .zero, size: canvas))
        c.setBlendMode(.normal)
        for (slot, view) in zip(slots, views) {
            let rect = slot.rect
            c.saveGState()
            c.addPath(CGPath(roundedRect: rect, cornerWidth: slot.corner, cornerHeight: slot.corner, transform: nil))
            c.clip()
            image(view.body, in: rect)
            if let marks = view.marks { image(marks, in: rect) }
            c.restoreGState()
            if slot.floating {
                c.addPath(CGPath(roundedRect: rect, cornerWidth: slot.corner, cornerHeight: slot.corner, transform: nil))
                c.setStrokeColor(CGColor(gray: 1, alpha: 0.35))
                c.setLineWidth(1.5)
                c.strokePath()
            }
        }
        if let words { image(words, in: CGRect(origin: .zero, size: canvas)) }
        if moment.dip > 0 {
            c.setFillColor(CGColor(gray: 0, alpha: 0.85 * moment.dip))
            c.fill(CGRect(origin: .zero, size: canvas))
        }
    }

    /// The reel's backdrop with each view's panel (and a floating view's shadow) on it, as big as a
    /// frame: the same in every frame, so drawn once.
    private static func backdrop(_ slots: [ReelSlot]) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        else { return nil }
        c.translateBy(x: 0, y: CGFloat(height))
        c.scaleBy(x: pixels, y: -pixels)
        func fill(_ rect: CGRect) {
            let colors = [CGColor(red: 0.06, green: 0.09, blue: 0.17, alpha: 1), CGColor(red: 0.01, green: 0.015, blue: 0.035, alpha: 1)]
            guard let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 1]) else { return }
            c.saveGState()
            c.clip(to: rect)
            c.drawLinearGradient(gradient, start: CGPoint(x: rect.midX, y: rect.minY), end: CGPoint(x: rect.midX, y: rect.maxY), options: [])
            c.restoreGState()
        }
        fill(CGRect(origin: .zero, size: canvas))
        for slot in slots {
            let shape = CGPath(roundedRect: slot.rect, cornerWidth: slot.corner, cornerHeight: slot.corner, transform: nil)
            if slot.floating {
                c.saveGState()
                c.setShadow(offset: .zero, blur: 12, color: CGColor(gray: 0, alpha: 0.6))
                c.addPath(shape)
                c.setFillColor(CGColor(gray: 0, alpha: 1))
                c.fillPath()
                c.restoreGState()
            }
            c.saveGState()
            c.addPath(shape)
            c.clip()
            fill(slot.rect)
            c.restoreGState()
        }
        return c.makeImage()
    }

    /// A SwiftUI view drawn as a picture, three pixels to a point, clear where it draws nothing.
    private static func picture<V: View>(of view: V) -> CGImage? {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        renderer.scale = pixels
        renderer.isOpaque = false
        return renderer.cgImage
    }
}
