import SwiftUI
import AVFoundation

// Share a topic as a video: the narrated topic drawn frame by frame into a vertical film with its voice, ready for the share sheet.
// Every picture is a pure function of the narration's clock (`\.pictureClock`), so the film is the same drawing code the player uses,
// asked for one moment after another. `--share` makes the first topic's film at launch and prints where it is, without the share sheet (for checking, debug builds only).

extension Launch {
    #if DEBUG
    static let share = ProcessInfo.processInfo.arguments.contains("--share")
    #else
    static let share = false
    #endif
    @MainActor private static var shareWaits = share
    /// True once per launch with `--share`: only the first topic is filmed, the ones after it play as usual.
    @MainActor static func takeShare() -> Bool { defer { shareWaits = false }; return shareWaits }
}

/// Draws one topic into an .mp4, 1080 x 1920 at 30 frames a second.
@MainActor enum TopicVideo {
    struct Failure: Error {}

    // Laid out in a 360 x 640 screen, drawn at 3x. The words keep clear of the edges that Reels and Status cover with their own buttons.
    private static let screen = CGSize(width: 360, height: 640), scale: CGFloat = 3
    private static let pictureBox = CGRect(x: 8, y: 178, width: 344, height: 320)
    private static let captionBox = CGRect(x: 24, y: 500, width: 312, height: 94)
    private static let fps = 30
    private static let fade = 0.45      // one picture gives way to the next, as in the player
    private static let hold = 0.7       // the last picture stays a moment after the voice ends

    static func make(topic: Topic, narration: Narration, audio: URL, progress: (Double) -> Void) async throws -> URL {
        let out = file(for: topic)
        try? FileManager.default.removeItem(at: out)
        let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true

        let w = Int(screen.width * scale), h = Int(screen.height * scale)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 3_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        ])
        video.expectsMediaDataInRealTime = false
        let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ])
        guard writer.canAdd(video) else { throw Failure() }
        writer.add(video)
        let voice = try await VoiceTrack(audio, writer: writer)

        guard writer.startWriting() else { throw writer.error ?? Failure() }
        writer.startSession(atSourceTime: .zero)
        voice.start()
        do {
            try await draw(topic: topic, narration: narration, into: frames, writer: writer, progress: progress)
        } catch {
            voice.stop()            // the writer must not be cancelled while the voice is still being copied in
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: out)
            throw error
        }
        video.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure() }
        return out
    }

    private static func draw(topic: Topic, narration: Narration, into frames: AVAssetWriterInputPixelBufferAdaptor, writer: AVAssetWriter, progress: (Double) -> Void) async throws {
        let still = try flatten(Backdrop(topic: topic))
        let picture = ImageRenderer(content: AnyView(EmptyView())), words = ImageRenderer(content: AnyView(EmptyView()))
        picture.scale = scale; words.scale = scale
        let lines = narration.lines()
        var caption: CGImage?, captionWord = -2
        let count = Int(((narration.duration + hold) * Double(fps)).rounded(.up))

        for i in 0..<count {
            while !frames.assetWriterInput.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? Failure() }
                try await Task.sleep(for: .milliseconds(4))
            }
            if i % 2 == 0 {         // give the screen a turn, and stop here if the reader has cancelled
                progress(Double(i) / Double(count))
                try await Task.sleep(for: .milliseconds(1))
            }
            try autoreleasepool {
                let t = min(Double(i) / Double(fps), narration.duration)
                picture.content = AnyView(Picture(topic: topic, narration: narration, t: t)
                    .frame(width: pictureBox.width, height: pictureBox.height)
                    .environment(\.colorScheme, topic.look.scheme))
                let said = narration.words.lastIndex { $0.start <= t } ?? -1
                if said != captionWord {
                    captionWord = said
                    words.content = AnyView(narration.captionText(at: t, lines: lines)
                        .font(S.rounded(20, .semibold)).lineSpacing(3).multilineTextAlignment(.center)
                        .minimumScaleFactor(0.8)
                        .frame(width: captionBox.width, height: captionBox.height)
                        .environment(\.colorScheme, topic.look.scheme))
                    caption = words.cgImage
                }
                guard let drawn = picture.cgImage, let pool = frames.pixelBufferPool else { throw Failure() }
                var made: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
                guard let buffer = made else { throw Failure() }
                CVPixelBufferLockBaseAddress(buffer, [])
                defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
                guard let c = context(CVPixelBufferGetBaseAddress(buffer), rowBytes: CVPixelBufferGetBytesPerRow(buffer)) else { throw Failure() }
                c.draw(still, in: place(CGRect(origin: .zero, size: screen)))
                c.draw(drawn, in: place(pictureBox))
                if let caption { c.draw(caption, in: place(captionBox)) }
                guard frames.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(fps))) else { throw writer.error ?? Failure() }
            }
        }
    }

    /// "Why is the sky blue - Polymath.mp4": the name people see when they save or send the file.
    private static func file(for topic: Topic) -> URL {
        let title = String(topic.title.unicodeScalars.filter { !CharacterSet(charactersIn: "/\\:?*\"<>|").contains($0) })
        return FileManager.default.temporaryDirectory.appendingPathComponent("\(title) - Polymath.mp4")
    }

    /// A rectangle of the 360 x 640 screen in the frame's pixels, which count up from the bottom.
    private static func place(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX * scale, y: (screen.height - r.maxY) * scale, width: r.width * scale, height: r.height * scale)
    }

    private static func context(_ data: UnsafeMutableRawPointer?, rowBytes: Int) -> CGContext? {
        CGContext(data: data, width: Int(screen.width * scale), height: Int(screen.height * scale), bitsPerComponent: 8, bytesPerRow: rowBytes,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
    }

    /// What never changes, drawn once in the frame's own pixel format so copying it into each frame is quick.
    private static func flatten(_ view: some View) throws -> CGImage {
        let r = ImageRenderer(content: view)
        r.scale = scale; r.isOpaque = true
        guard let drawn = r.cgImage, let c = context(nil, rowBytes: 0) else { throw Failure() }
        c.draw(drawn, in: place(CGRect(origin: .zero, size: screen)))
        guard let flat = c.makeImage() else { throw Failure() }
        return flat
    }

    /// The topic's paper, the app's mark and the question.
    private struct Backdrop: View {
        let topic: Topic
        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Logo().frame(width: 28, height: 28)
                    Text("Polymath").font(S.rounded(17, .semibold))
                }
                Text(topic.title).font(S.rounded(24, .bold)).lineSpacing(2).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, maxHeight: 96, alignment: .topLeading)
            }
            .foregroundStyle(S.text)
            .padding(.horizontal, 21).padding(.top, 40)
            .frame(width: screen.width, height: screen.height, alignment: .top)
            .background { topic.look.backdrop }
            .environment(\.colorScheme, topic.look.scheme)
        }
    }

    /// The picture at second `t`, with the last one still fading out just after a beat starts.
    private struct Picture: View {
        let topic: Topic
        let narration: Narration
        let t: Double
        var body: some View {
            let b = narration.beat(at: t)
            let k = b == 0 ? 1 : BP.eio(BP.pr(t, narration.beats[b] - 0.05, narration.beats[b] - 0.05 + fade))
            ZStack {
                if k < 1 { card(b - 1).opacity(1 - k) }
                card(b).opacity(k)
            }
            .environment(\.stage, topic.look.stage)
        }
        private func card(_ b: Int) -> some View {
            Pictures.view(topic: topic, index: b, active: true).environment(\.pictureClock, narration.pictureClock(beat: b, at: t))
        }
    }
}

/// Copies the narration into the film as it is, on its own queue: the writer takes sound and pictures in step, so neither can wait for the other.
private final class VoiceTrack {
    private let reader: AVAssetReader, output: AVAssetReaderTrackOutput, input: AVAssetWriterInput
    private let queue = DispatchQueue(label: "polymath.share.voice")
    private var stopped = false     // only touched on `queue`

    init(_ url: URL, writer: AVAssetWriter) async throws {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw TopicVideo.Failure() }
        let format = try await track.load(.formatDescriptions).first
        reader = try AVAssetReader(asset: asset)
        output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        input = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: format)
        guard reader.canAdd(output), writer.canAdd(input) else { throw TopicVideo.Failure() }
        reader.add(output)
        writer.add(input)
        guard reader.startReading() else { throw reader.error ?? TopicVideo.Failure() }
    }

    func start() {
        input.requestMediaDataWhenReady(on: queue) { [self] in
            while !stopped, input.isReadyForMoreMediaData {
                if let sample = output.copyNextSampleBuffer(), input.append(sample) { continue }
                stopped = true
                input.markAsFinished()
            }
        }
    }

    func stop() { queue.sync { stopped = true; reader.cancelReading() } }
}

/// Making and handing over one topic's film: what the share button starts and the badge over the picture shows.
@MainActor @Observable final class TopicShare {
    private(set) var progress: Double?      // 0...1 while the film is being made
    private(set) var failed = false
    private var task: Task<Void, Never>?
    private var made: URL?

    /// `open`: hand the film over in the share sheet once it's made.
    func start(topic: Topic, narration: Narration, audio: URL, open: Bool = true) {
        guard task == nil else { return }
        if let made, FileManager.default.fileExists(atPath: made.path) {
            if open { Self.present(made) }
            return
        }
        failed = false; progress = 0
        task = Task {
            UIApplication.shared.isIdleTimerDisabled = true     // a locked phone would stop the film
            let from = Date()
            do {
                let url = try await TopicVideo.make(topic: topic, narration: narration, audio: audio) { p in
                    if p - (progress ?? 0) >= 0.01 { progress = p }
                }
                try Task.checkCancellation()
                made = url
                if Launch.share { print("SHARE \(topic.id) \(String(format: "%.1f", Date().timeIntervalSince(from))) s \(url.path)") }
                if open { Self.present(url) }
            } catch {
                failed = !Task.isCancelled
                if Launch.share { print("SHARE \(topic.id) failed: \(error)") }
            }
            UIApplication.shared.isIdleTimerDisabled = false
            progress = nil; task = nil
            if failed {
                try? await Task.sleep(for: .seconds(4))
                if task == nil { failed = false }
            }
        }
    }

    func cancel() { task?.cancel() }

    private static func present(_ url: URL) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard var top = (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.keyWindow?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        top.present(UIActivityViewController(activityItems: [url], applicationActivities: nil), animated: true)
    }
}

/// Over the picture while a film is being made, with a way to stop it, or for a moment when it could not be made.
struct ShareBadge: View {
    let share: TopicShare

    var body: some View {
        HStack(spacing: 8) {
            if let p = share.progress {
                Text("Making your video \(Int(p * 100))%").monospacedDigit()
                Button { share.cancel() } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(S.text2)
                        .frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Stop making the video")
            } else {
                Text("The video didn't finish. Keep Polymath open and try again.").multilineTextAlignment(.center).padding(.vertical, 8).padding(.trailing, 8)
            }
        }
        .font(.system(size: 15, weight: .semibold)).foregroundStyle(S.text)
        .padding(.leading, 14).padding(.trailing, 4).padding(.vertical, 2)
        .background(Capsule().fill(.ultraThinMaterial))
        .padding(.top, 8)
    }
}
