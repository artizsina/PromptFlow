@preconcurrency import AVFoundation
import CoreImage
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

enum CaptionBurnInError: LocalizedError {
    case noVideoTrack, exportFailed(String)
    var errorDescription: String? {
        switch self {
        case .noVideoTrack: "This video has no picture to put captions on."
        case let .exportFailed(message): "The captioned video could not be made: \(message)"
        }
    }
}

/// Makes a copy of a take with its captions drawn into the picture, so they show anywhere the video is played.
/// Each caption moment (every word change, for styles that follow the spoken word) is drawn by the same view
/// the app shows over the video, so the saved video looks exactly like the preview.
struct CaptionBurnInService: Sendable {
    static let referenceWidth = 390.0

    /// One caption moment: a transparent frame-sized picture with the caption already in place.
    private struct Card: Sendable { let start: Double; let end: Double; let png: Data }

    /// With `watermark`, the "Made with SelfiePrompt" mark is drawn on every frame, as free users' videos carry it.
    func export(videoURL: URL, document: CaptionDocument, preset: CaptionPreset, effects: VideoEffects = VideoEffects(), watermark: Bool = false) async throws -> URL {
        let asset = AVURLAsset(url: videoURL)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CaptionBurnInError.noVideoTrack }
        let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
        let shown = natural.applying(transform)
        let size = CGSize(width: abs(shown.width).rounded(), height: abs(shown.height).rounded())
        let cards = await Self.cards(for: document, preset: preset, frame: size)
        // Kept as compressed pictures so long takes do not fill memory; each frame decodes only the one it needs.
        let images = cards.map { (start: $0.start, end: $0.end, image: CIImage(data: $0.png)) }
        let mark = watermark ? await Self.watermarkPicture(frame: size).flatMap { CIImage(data: $0) } : nil

        let cutout = effects.greenScreen ? PersonCutout(accurate: true) : nil
        let backdrop = effects.greenScreen ? Backdrop(effects.clips) : nil
        let composition = try await AVMutableVideoComposition.videoComposition(with: asset) { request in
            let time = request.compositionTime.seconds
            var output = effects.isEmpty ? request.sourceImage : effects.apply(to: request.sourceImage, cutout: cutout, backdrop: backdrop, time: time)
            if let card = images.first(where: { $0.start <= time && time < $0.end }), let image = card.image {
                let fitted = image.transformed(by: CGAffineTransform(scaleX: output.extent.width / image.extent.width, y: output.extent.height / image.extent.height))
                output = fitted.composited(over: output)
            }
            if let mark {
                output = mark.transformed(by: CGAffineTransform(scaleX: output.extent.width / mark.extent.width, y: output.extent.height / mark.extent.height)).composited(over: output)
            }
            request.finish(with: output.cropped(to: request.sourceImage.extent), context: nil)
        }

        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else { throw CaptionBurnInError.exportFailed("Exporting is not available.") }
        session.videoComposition = composition
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("SelfiePrompt \(UUID().uuidString.prefix(8))").appendingPathExtension("mov")
        do { try await session.export(to: destination, as: .mov) } catch { throw CaptionBurnInError.exportFailed(error.localizedDescription) }
        return destination
    }

    /// Splits the captions into moments where nothing on screen changes, and draws each one once.
    @MainActor private static func cards(for document: CaptionDocument, preset: CaptionPreset, frame: CGSize) async -> [Card] {
        let renderer = CaptionRenderer()
        var cards: [Card] = []
        for segment in document.orderedSegments where segment.endTime > segment.startTime {
            var times = [segment.startTime, segment.endTime]
            if preset.effect == .single {
                // Each word, plus the steps of its pop as it settles.
                for word in CaptionRenderer.wordTimes(segment: segment, count: segment.text.split(whereSeparator: \.isWhitespace).count) {
                    times += [word.start, word.end]
                    for step in 1...CaptionRenderer.settleSteps { times.append(word.start + CaptionRenderer.settleDuration * Double(step) / Double(CaptionRenderer.settleSteps)) }
                }
            } else if preset.highlightMode == .word { for word in segment.timedWords { times += [word.startTime, word.endTime] } }
            let bounds = Array(Set(times.filter { $0 >= segment.startTime && $0 <= segment.endTime })).sorted()
            var previous: RenderableCaptionState?
            for (start, end) in zip(bounds, bounds.dropFirst()) where end - start > 0.001 {
                let middle = (start + end) / 2
                let state = renderer.render(document: document, at: middle, preset: preset)
                guard !state.lines.isEmpty else { previous = nil; continue }
                if state == previous, let last = cards.popLast() {
                    cards.append(Card(start: last.start, end: end, png: last.png))
                    continue
                }
                previous = state
                guard let png = picture(document: document, preset: preset, time: middle, frame: frame) else { continue }
                cards.append(Card(start: start, end: end, png: png))
                await Task.yield()
            }
        }
        return cards
    }

    @MainActor private static func picture(document: CaptionDocument, preset: CaptionPreset, time: Double, frame: CGSize) -> Data? {
        png(of: CaptionPreviewView(document: document, preset: preset, playhead: time, overVideo: true, scale: frame.width / referenceWidth).frame(width: frame.width, height: frame.height))
    }

    /// The watermark in its corner of a transparent frame-sized picture.
    @MainActor private static func watermarkPicture(frame: CGSize) -> Data? { png(of: Watermark.placed(in: frame)) }

    @MainActor private static func png(of view: some View) -> Data? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        renderer.isOpaque = false
        guard let image = renderer.cgImage else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
