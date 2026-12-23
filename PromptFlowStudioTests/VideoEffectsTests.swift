import CoreImage
import XCTest
@testable import PromptFlowStudio

final class VideoEffectsTests: XCTestCase {
    private let frame = CIImage(color: CIColor(red: 0.8, green: 0.3, blue: 0.2)).cropped(to: CGRect(x: 0, y: 0, width: 40, height: 60))

    private func centerColor(_ image: CIImage) -> (Double, Double, Double) {
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext().render(image, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 20, y: 30, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return (Double(pixel[0]) / 255, Double(pixel[1]) / 255, Double(pixel[2]) / 255)
    }

    func testEveryLookKeepsTheFrameSize() {
        for look in VideoLook.allCases { XCTAssertEqual(look.apply(to: frame).cropped(to: frame.extent).extent, frame.extent, look.title) }
    }

    func testMonoRemovesColor() {
        let (r, g, b) = centerColor(VideoLook.mono.apply(to: frame))
        XCTAssertEqual(r, g, accuracy: 0.02); XCTAssertEqual(g, b, accuracy: 0.02)
    }

    func testGreenScreenWithNoPersonFoundIsAllKeyGreen() {
        let (r, g, b) = centerColor(VideoEffects(greenScreen: true).apply(to: frame, cutout: nil))
        XCTAssertEqual(r, 0, accuracy: 0.02); XCTAssertEqual(g, 177.0 / 255, accuracy: 0.02); XCTAssertEqual(b, 64.0 / 255, accuracy: 0.02)
    }

    func testGreenCaptionColorsAreSpotted() {
        let pop = CaptionPreset.builtIns.first { $0.name == "Pop" }!
        XCTAssertTrue(pop.highlightColor.isGreenish)
        XCTAssertFalse(CaptionColor.yellow.isGreenish)
        XCTAssertFalse(CaptionColor.white.isGreenish)
    }
}
