import AVFoundation
import CoreImage
import XCTest
@testable import PromptFlowStudio

final class WatermarkTests: XCTestCase {
    /// A one-second all-black video, 390 × 690.
    private func blackVideo() async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 390, AVVideoHeightKey: 690])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 390, kCVPixelBufferHeightKey as String: 690])
        writer.add(input)
        writer.startWriting(); writer.startSession(atSourceTime: .zero)
        for frame in 0..<30 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
            let pixels = try XCTUnwrap(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            memset(CVPixelBufferGetBaseAddress(pixels), 0, CVPixelBufferGetDataSize(pixels))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
        return url
    }

    /// The brightest pixel in the bottom right corner, where the watermark goes, at half a second.
    private func cornerBrightness(of url: URL) async throws -> Double {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero
        let (image, _) = try await generator.image(at: CMTime(value: 1, timescale: 2))
        let corner = CIImage(cgImage: image).cropped(to: CGRect(x: 390 - 170, y: 0, width: 170, height: 50))
        let filter = CIFilter(name: "CIAreaMaximum", parameters: [kCIInputImageKey: corner, kCIInputExtentKey: CIVector(cgRect: corner.extent)])!
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext().render(filter.outputImage!, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        return Double(pixel[0]) / 255
    }

    func testFreeVideosCarryTheWatermarkAndPremiumVideosDoNot() async throws {
        let source = try await blackVideo()
        let marked = try await CaptionBurnInService().export(videoURL: source, document: CaptionDocument(), preset: CaptionPreset(name: "Test"), watermark: true)
        let plain = try await CaptionBurnInService().export(videoURL: source, document: CaptionDocument(), preset: CaptionPreset(name: "Test"), watermark: false)
        let markedCorner = try await cornerBrightness(of: marked)
        let plainCorner = try await cornerBrightness(of: plain)
        XCTAssertGreaterThan(markedCorner, 0.5, "the white mark shows in the corner")
        XCTAssertLessThan(plainCorner, 0.1, "without the watermark the corner stays black")
    }
}

/// Version 1.0 launches free: nothing can be bought, so every saved video carries the watermark.
@MainActor final class PremiumOffTests: XCTestCase {
    func testWithPremiumNotOfferedNobodyIsPremium() async {
        XCTAssertFalse(PremiumStore.isOffered)
        UserDefaults.standard.set(true, forKey: "premiumOwned")
        defer { UserDefaults.standard.removeObject(forKey: "premiumOwned") }
        let store = PremiumStore()
        await store.load()
        XCTAssertFalse(store.isPremium)
        XCTAssertTrue(store.products.isEmpty)
    }
}
