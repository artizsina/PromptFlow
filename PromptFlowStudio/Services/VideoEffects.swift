@preconcurrency import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Vision

/// A color look for the whole video.
enum VideoLook: String, CaseIterable, Identifiable, Sendable {
    case none, vivid, warm, cool, mono, noir, fade, chrome, film, dramatic
    var id: Self { self }
    var title: String {
        switch self {
        case .none: "Original"; case .vivid: "Vivid"; case .warm: "Warm"; case .cool: "Cool"; case .mono: "Mono"
        case .noir: "Noir"; case .fade: "Fade"; case .chrome: "Chrome"; case .film: "Film"; case .dramatic: "Dramatic"
        }
    }

    func apply(to image: CIImage) -> CIImage {
        switch self {
        case .none: return image
        case .vivid: return colorControls(image, saturation: 1.45, contrast: 1.08, brightness: 0.01)
        case .warm: return temperature(image, neutral: 6500, target: 4900)
        case .cool: return temperature(image, neutral: 6500, target: 8600)
        case .mono: return photoEffect("CIPhotoEffectMono", image)
        case .noir: return photoEffect("CIPhotoEffectNoir", image)
        case .fade: return photoEffect("CIPhotoEffectFade", image)
        case .chrome: return photoEffect("CIPhotoEffectChrome", image)
        case .film: return photoEffect("CIPhotoEffectInstant", image)
        case .dramatic: return colorControls(photoEffect("CIPhotoEffectProcess", image), saturation: 1.1, contrast: 1.25, brightness: -0.02)
        }
    }

    private func colorControls(_ image: CIImage, saturation: Float, contrast: Float, brightness: Float) -> CIImage {
        let filter = CIFilter.colorControls()
        filter.inputImage = image; filter.saturation = saturation; filter.contrast = contrast; filter.brightness = brightness
        return filter.outputImage ?? image
    }
    private func temperature(_ image: CIImage, neutral: CGFloat, target: CGFloat) -> CIImage {
        let filter = CIFilter.temperatureAndTint()
        filter.inputImage = image; filter.neutral = CIVector(x: neutral, y: 0); filter.targetNeutral = CIVector(x: target, y: 0)
        return filter.outputImage ?? image
    }
    private func photoEffect(_ name: String, _ image: CIImage) -> CIImage {
        guard let filter = CIFilter(name: name) else { return image }
        filter.setValue(image, forKey: kCIInputImageKey)
        return filter.outputImage ?? image
    }
}

/// What goes behind the person when green screen is on.
enum GreenScreenBackground: Equatable, Sendable {
    case green
    case image(URL)
    case video(URL)
}

/// One photo or video behind the person, shown from `start` seconds into the take until the next one begins.
struct BackgroundClip: Equatable, Sendable, Codable, Identifiable {
    var id = UUID()
    var background: GreenScreenBackground
    var start: Double

    init(id: UUID = UUID(), background: GreenScreenBackground, start: Double) { self.id = id; self.background = background; self.start = max(0, start) }
    private enum CodingKeys: String, CodingKey { case id, background, start }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? values.decode(UUID.self, forKey: .id)) ?? UUID()
        background = GreenScreenBackgroundStore.decode((try? values.decode(String.self, forKey: .background)) ?? "")
        start = (try? values.decode(Double.self, forKey: .start)) ?? 0
    }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id); try values.encode(GreenScreenBackgroundStore.encode(background), forKey: .background); try values.encode(start, forKey: .start)
    }
}

/// The look and green screen chosen for a take, applied the same way while it plays and when it is saved.
struct VideoEffects: Equatable, Sendable, Codable {
    var look: VideoLook = .none
    /// Keeps only the person, over pure green or over a photo or video of the user's choice.
    var greenScreen = false
    /// The photos and videos behind the person, in the order they appear. Empty means solid green.
    var clips: [BackgroundClip] = []
    /// The first background, or green when there is none.
    var background: GreenScreenBackground { clips.first?.background ?? .green }
    /// The person's size, 1 = as filmed. They stay standing on the bottom edge as they shrink or grow.
    var personScale = 1.0
    /// Moves the person, as a share of the frame: x to the right, y up.
    var personOffsetX = 0.0
    var personOffsetY = 0.0
    /// Zooms into the photo or video behind the person, 1 = it just fills the frame.
    var backgroundScale = 1.0

    var isEmpty: Bool { look == .none && !greenScreen }
    /// True when the result is meant to be keyed out in a video editor, so nothing else may be green.
    var keysToGreen: Bool { greenScreen && clips.isEmpty }

    private enum CodingKeys: String, CodingKey { case look, greenScreen, background, clips, personScale, personOffsetX, personOffsetY, backgroundScale }

    init(look: VideoLook = .none, greenScreen: Bool = false, background: GreenScreenBackground = .green, personScale: Double = 1, personOffsetX: Double = 0, personOffsetY: Double = 0, backgroundScale: Double = 1) {
        self.look = look; self.greenScreen = greenScreen; clips = background == .green ? [] : [BackgroundClip(background: background, start: 0)]
        self.personScale = personScale; self.personOffsetX = personOffsetX; self.personOffsetY = personOffsetY; self.backgroundScale = backgroundScale
    }

    /// The background is stored by file name, since the app's folder moves when it is updated.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        look = VideoLook(rawValue: (try? values.decode(String.self, forKey: .look)) ?? "") ?? .none
        greenScreen = (try? values.decode(Bool.self, forKey: .greenScreen)) ?? false
        if let stored = try? values.decode([BackgroundClip].self, forKey: .clips) { clips = stored.filter { $0.background != .green }.sorted { $0.start < $1.start } }
        else {
            // Takes saved before several backgrounds were possible kept one.
            let single = GreenScreenBackgroundStore.decode((try? values.decode(String.self, forKey: .background)) ?? "")
            clips = single == .green ? [] : [BackgroundClip(background: single, start: 0)]
        }
        personScale = (try? values.decode(Double.self, forKey: .personScale)) ?? 1
        personOffsetX = (try? values.decode(Double.self, forKey: .personOffsetX)) ?? 0
        personOffsetY = (try? values.decode(Double.self, forKey: .personOffsetY)) ?? 0
        backgroundScale = (try? values.decode(Double.self, forKey: .backgroundScale)) ?? 1
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(look.rawValue, forKey: .look); try values.encode(greenScreen, forKey: .greenScreen)
        try values.encode(clips, forKey: .clips)
        try values.encode(personScale, forKey: .personScale); try values.encode(personOffsetX, forKey: .personOffsetX)
        try values.encode(personOffsetY, forKey: .personOffsetY); try values.encode(backgroundScale, forKey: .backgroundScale)
    }

    /// Pure chroma green, the color video editors key out by default.
    static let keyGreen = CIColor(red: 0, green: 177.0 / 255.0, blue: 64.0 / 255.0)

    func apply(to image: CIImage, cutout: PersonCutout?, backdrop: Backdrop? = nil, time: Double = 0) -> CIImage {
        let extent = image.extent
        let output = look.apply(to: image).cropped(to: extent)
        guard greenScreen else { return output }
        let behind = backdrop?.image(at: time).map { Self.fill($0, into: extent, zoom: backgroundScale) }
            ?? CIImage(color: Self.keyGreen).cropped(to: extent)
        guard let mask = cutout?.mask(for: image) else { return behind }
        let person = output.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: CIImage.empty(), kCIInputMaskImageKey: mask])
        return person.transformed(by: personTransform(in: extent)).composited(over: behind).cropped(to: extent)
    }

    func personTransform(in extent: CGRect) -> CGAffineTransform {
        let scale = CGFloat(personScale)
        return CGAffineTransform(translationX: -extent.midX, y: -extent.minY)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: extent.midX + CGFloat(personOffsetX) * extent.width, y: extent.minY + CGFloat(personOffsetY) * extent.height))
    }

    /// Scales `image` to cover `extent` with no gaps, centered, then zooms in by `zoom`.
    static func fill(_ image: CIImage, into extent: CGRect, zoom: Double) -> CIImage {
        let source = image.extent
        guard source.width > 0, source.height > 0 else { return image }
        let scale = max(extent.width / source.width, extent.height / source.height) * CGFloat(max(1, zoom))
        return image.transformed(by: CGAffineTransform(translationX: -source.midX, y: -source.midY)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: extent.midX, y: extent.midY))).cropped(to: extent)
    }
}

/// Supplies what goes behind the person at each moment, switching from one photo or video to the next at their start times.
final class Backdrop: @unchecked Sendable {
    private let parts: [(start: Double, source: BackdropSource)]

    init?(_ clips: [BackgroundClip]) {
        parts = clips.sorted { $0.start < $1.start }.compactMap { clip in BackdropSource(clip.background).map { (clip.start, $0) } }
        if parts.isEmpty { return nil }
    }

    func image(at time: Double) -> CIImage? {
        guard let part = parts.last(where: { $0.start <= time }) ?? parts.first else { return nil }
        // Each video plays from its own beginning when it comes on.
        return part.source.image(at: max(0, time - part.start))
    }
}

/// One photo, or the frames of one video, for behind the person. A video loops if it is shorter than its time on screen.
final class BackdropSource: @unchecked Sendable {
    private let lock = NSLock()
    private var still: CIImage?
    private var generator: AVAssetImageGenerator?
    private var duration: Double = 0
    private var lastTime: Double = -1
    private var lastFrame: CIImage?

    init?(_ background: GreenScreenBackground) {
        switch background {
        case .green: return nil
        case .image(let url):
            guard let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else { return nil }
            still = image
        case .video(let url):
            let asset = AVURLAsset(url: url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 1920, height: 1920)
            let tolerance = CMTime(value: 1, timescale: 30)
            generator.requestedTimeToleranceBefore = tolerance
            generator.requestedTimeToleranceAfter = tolerance
            self.generator = generator
            duration = asset.duration.seconds.isFinite ? asset.duration.seconds : 0
        }
    }

    func image(at time: Double) -> CIImage? {
        if let still { return still }
        lock.lock(); defer { lock.unlock() }
        guard let generator else { return nil }
        let wrapped = duration > 0 ? time.truncatingRemainder(dividingBy: duration) : 0
        let frameTime = (wrapped * 30).rounded() / 30
        if frameTime == lastTime, let lastFrame { return lastFrame }
        guard let frame = try? generator.copyCGImage(at: CMTime(seconds: frameTime, preferredTimescale: 600), actualTime: nil) else { return lastFrame }
        lastTime = frameTime
        lastFrame = CIImage(cgImage: frame)
        return lastFrame
    }
}

/// Finds the person in each frame with Vision and returns a mask of them.
/// One instance is used for a whole video, and its frames go through one sequence handler,
/// so Vision can keep the mask steady from frame to frame.
final class PersonCutout: @unchecked Sendable {
    private let request: VNGeneratePersonSegmentationRequest
    private let sequence = VNSequenceRequestHandler()
    private let lock = NSLock()

    /// `accurate` for saving a video, `balanced` for playing it back live.
    init(accurate: Bool) {
        request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = accurate ? .accurate : .balanced
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
    }

    /// A grayscale mask the size of `image`: white where the person is, black elsewhere. Nil if Vision fails.
    func mask(for image: CIImage) -> CIImage? {
        lock.lock(); defer { lock.unlock() }
        guard (try? sequence.perform([request], on: image)) != nil, let buffer = request.results?.first?.pixelBuffer else { return nil }
        // Read as plain numbers, with no color conversion, so the cut-off points below mean what they say.
        let mask = CIImage(cvPixelBuffer: buffer, options: [.colorSpace: NSNull()])
        // Vision returns a smaller mask; stretch it over the frame.
        let scaled = mask.transformed(by: CGAffineTransform(scaleX: image.extent.width / mask.extent.width, y: image.extent.height / mask.extent.height))
        return Self.firmed(scaled.transformed(by: CGAffineTransform(translationX: image.extent.minX, y: image.extent.minY)))
    }

    /// Where Vision is unsure, its mask is gray, and the room behind you shows through faintly.
    /// Those parts are pushed to fully in or fully out (below 40% is dropped, above 73% is kept),
    /// then the edge is softened by a pixel or two so it doesn't look cut with scissors.
    static func firmed(_ mask: CIImage) -> CIImage {
        let gain: CGFloat = 3, bias: CGFloat = -1.2
        let hard = mask.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: gain, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: gain, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: gain, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 0),
        ]).applyingFilter("CIColorClamp")
        return hard.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 1.5]).cropped(to: mask.extent)
    }
}
