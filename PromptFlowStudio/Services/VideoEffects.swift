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

/// The look and green screen chosen for a take, applied the same way while it plays and when it is saved.
struct VideoEffects: Equatable, Sendable {
    var look: VideoLook = .none
    /// Keeps only the person and fills everything behind them with pure green, ready to key out in a video editor.
    var greenScreen = false
    var isEmpty: Bool { look == .none && !greenScreen }

    /// Pure chroma green, the color video editors key out by default.
    static let keyGreen = CIColor(red: 0, green: 177.0 / 255.0, blue: 64.0 / 255.0)

    func apply(to image: CIImage, cutout: PersonCutout?) -> CIImage {
        let extent = image.extent
        var output = look.apply(to: image).cropped(to: extent)
        if greenScreen {
            let green = CIImage(color: Self.keyGreen).cropped(to: extent)
            if let mask = cutout?.mask(for: image) {
                let blend = CIFilter.blendWithMask()
                blend.inputImage = output; blend.backgroundImage = green; blend.maskImage = mask
                output = blend.outputImage?.cropped(to: extent) ?? green
            } else {
                output = green
            }
        }
        return output
    }
}

/// Finds the person in each frame with Vision and returns a mask of them.
/// One instance is used for a whole video, so the mask stays steady from frame to frame.
final class PersonCutout: @unchecked Sendable {
    private let request: VNGeneratePersonSegmentationRequest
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
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        guard (try? handler.perform([request])) != nil, let buffer = request.results?.first?.pixelBuffer else { return nil }
        let mask = CIImage(cvPixelBuffer: buffer)
        // Vision returns a smaller mask; stretch it over the frame.
        let scaled = mask.transformed(by: CGAffineTransform(scaleX: image.extent.width / mask.extent.width, y: image.extent.height / mask.extent.height))
        return scaled.transformed(by: CGAffineTransform(translationX: image.extent.minX, y: image.extent.minY))
    }
}
