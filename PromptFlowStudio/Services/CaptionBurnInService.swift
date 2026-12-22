@preconcurrency import AVFoundation
import CoreImage
import CoreText
import Foundation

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
/// Captions look as they do in the app: sizes are set for a 390-point-wide frame and scaled to the video.
struct CaptionBurnInService: Sendable {
    static let referenceWidth = 390.0

    /// One caption, drawn once as a small image already placed where it belongs on the frame.
    private struct Card: Sendable { let start: Double; let end: Double; let image: CIImage }

    func export(videoURL: URL, document: CaptionDocument, preset: CaptionPreset) async throws -> URL {
        let asset = AVURLAsset(url: videoURL)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CaptionBurnInError.noVideoTrack }
        let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
        let shown = natural.applying(transform)
        let size = CGSize(width: abs(shown.width), height: abs(shown.height))
        let cards = Self.cards(for: document, preset: preset, frame: size)

        // Core Image draws each frame: the source picture, with the caption for that moment on top.
        let composition = try await AVMutableVideoComposition.videoComposition(with: asset) { request in
            let time = request.compositionTime.seconds
            var output = request.sourceImage
            if let card = cards.first(where: { $0.start <= time && time < $0.end }) { output = card.image.composited(over: output) }
            request.finish(with: output.cropped(to: request.sourceImage.extent), context: nil)
        }

        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else { throw CaptionBurnInError.exportFailed("Exporting is not available.") }
        session.videoComposition = composition
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("PromptFlow Captioned \(UUID().uuidString.prefix(8))").appendingPathExtension("mov")
        do { try await session.export(to: destination, as: .mov) } catch { throw CaptionBurnInError.exportFailed(error.localizedDescription) }
        return destination
    }

    private static func cards(for document: CaptionDocument, preset: CaptionPreset, frame: CGSize) -> [Card] {
        let renderer = CaptionRenderer()
        let scale = frame.width / referenceWidth
        return document.orderedSegments.compactMap { segment in
            guard segment.endTime > segment.startTime else { return nil }
            // Render at the segment's middle so line breaks and capitals match the app.
            let state = renderer.render(document: CaptionDocument(segments: [segment]), at: (segment.startTime + segment.endTime) / 2, preset: preset)
            let text = state.lines.map(\.text).joined(separator: "\n")
            guard !text.isEmpty, let image = card(text: text, preset: state.preset, scale: scale, frame: frame) else { return nil }
            return Card(start: segment.startTime, end: segment.endTime, image: image)
        }
    }

    /// Draws the caption's box and text with Core Text, then moves the image to its place on the frame.
    private static func card(text: String, preset: CaptionPreset, scale: Double, frame: CGSize) -> CIImage? {
        let string = attributed(text, preset: preset, scale: scale)
        let setter = CTFramesetterCreateWithAttributedString(string)
        let padding = CGSize(width: 14 * scale, height: 10 * scale)
        let maxText = frame.width - 24 * scale - padding.width * 2
        let fitted = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(), nil, CGSize(width: maxText, height: .greatestFiniteMagnitude), nil)
        let textSize = CGSize(width: ceil(min(maxText, fitted.width)), height: ceil(fitted.height))
        let box = CGSize(width: textSize.width + padding.width * 2, height: textSize.height + padding.height * 2)
        let bleed = ceil(preset.shadowRadius * scale * 2)
        let canvas = CGSize(width: box.width + bleed * 2, height: box.height + bleed * 2)

        guard let context = CGContext(data: nil, width: Int(canvas.width), height: Int(canvas.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let boxRect = CGRect(x: bleed, y: bleed, width: box.width, height: box.height)
        context.saveGState()
        if preset.shadowRadius > 0 { context.setShadow(offset: .zero, blur: preset.shadowRadius * scale, color: CGColor(gray: 0, alpha: 0.65)) }
        context.addPath(CGPath(roundedRect: boxRect, cornerWidth: min(preset.cornerRadius * scale, box.height / 2), cornerHeight: min(preset.cornerRadius * scale, box.height / 2), transform: nil))
        context.setFillColor(cgColor(preset.backgroundColor, alpha: preset.backgroundOpacity))
        context.fillPath()
        context.restoreGState()
        let textRect = CGRect(x: bleed + padding.width, y: bleed + padding.height, width: textSize.width, height: textSize.height)
        CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: textRect, transform: nil), nil), context)
        guard let image = context.makeImage() else { return nil }

        // Core Image's origin is the bottom-left corner of the frame.
        let margin = (preset.screenPosition == .lowerThird ? 60 : 20) * scale
        let y: CGFloat = switch preset.screenPosition {
        case .top: frame.height - margin - box.height
        case .center: (frame.height - box.height) / 2
        case .lowerThird, .bottom: margin
        }
        let origin = CGPoint(x: (frame.width - box.width) / 2 - bleed, y: y - bleed)
        return CIImage(cgImage: image).transformed(by: CGAffineTransform(translationX: origin.x, y: origin.y))
    }

    private static func attributed(_ text: String, preset: CaptionPreset, scale: Double) -> NSAttributedString {
        var alignment: CTTextAlignment = preset.textAlignment == .leading ? .left : (preset.textAlignment == .trailing ? .right : .center)
        var spacing = CGFloat(preset.lineSpacing * scale)
        let settings = [CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: &alignment),
                        CTParagraphStyleSetting(spec: .lineSpacingAdjustment, valueSize: MemoryLayout<CGFloat>.size, value: &spacing)]
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font(preset, size: min(64, preset.fontSize) * scale),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor(preset.textColor),
            NSAttributedString.Key(kCTParagraphStyleAttributeName as String): CTParagraphStyleCreate(settings, settings.count),
            NSAttributedString.Key(kCTKernAttributeName as String): preset.letterSpacing * scale,
        ]
        if preset.outlineWidth > 0 {
            attributes[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = -preset.outlineWidth * 3
            attributes[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = CGColor(gray: 0, alpha: 1)
        }
        return NSAttributedString(string: text, attributes: attributes)
    }

    private static func font(_ preset: CaptionPreset, size: Double) -> CTFont {
        let weight: Double = switch preset.fontWeight { case .regular: 0; case .medium: 0.23; case .semibold: 0.3; case .bold: 0.4; case .heavy: 0.56 }
        let design: String = switch preset.fontFamily { case "System Serif": "NSCTFontUIFontDesignSerif"; case "System Rounded": "NSCTFontUIFontDesignRounded"; case "System Monospaced": "NSCTFontUIFontDesignMonospaced"; default: "NSCTFontUIFontDesignDefault" }
        let base = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let traits: [CFString: Any] = [kCTFontWeightTrait: weight]
        var descriptor = CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(base), [kCTFontTraitsAttribute: traits] as CFDictionary)
        descriptor = CTFontDescriptorCreateCopyWithAttributes(descriptor, ["NSCTFontUIUsageAttribute" as CFString: "CTFontRegularUsage", "NSCTFontDesignAttribute" as CFString: design] as CFDictionary)
        return CTFontCreateWithFontDescriptor(descriptor, size, nil)
    }

    private static func cgColor(_ color: CaptionColor, alpha: Double? = nil) -> CGColor {
        CGColor(red: color.red, green: color.green, blue: color.blue, alpha: alpha ?? color.alpha)
    }
}
