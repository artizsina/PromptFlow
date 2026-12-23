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

    func testBackgroundFillsTheFrame() {
        let wide = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 160, height: 90))
        XCTAssertEqual(VideoEffects.fill(wide, into: frame.extent, zoom: 1).extent, frame.extent)
        XCTAssertEqual(VideoEffects.fill(wide, into: frame.extent, zoom: 2.5).extent, frame.extent)
    }

    func testSmallerPersonStaysOnTheBottomEdge() {
        let effects = VideoEffects(greenScreen: true, personScale: 0.5, personOffsetX: 0.25)
        let placed = frame.extent.applying(effects.personTransform(in: frame.extent))
        XCTAssertEqual(placed.minY, 0, accuracy: 0.001)
        XCTAssertEqual(placed.width, 20, accuracy: 0.001)
        XCTAssertEqual(placed.midX, 30, accuracy: 0.001)
    }

    func testPhotoBackgroundIsNotKeyedOut() {
        XCTAssertTrue(VideoEffects(greenScreen: true).keysToGreen)
        XCTAssertFalse(VideoEffects(greenScreen: true, background: .image(URL(fileURLWithPath: "/x.png"))).keysToGreen)
    }

    func testEveryNewTakeStartsPlain() {
        XCTAssertTrue(RecordingSession().videoEffects.isEmpty)
    }

    func testTakeKeepsItsOwnEffects() throws {
        let session = RecordingSession()
        session.videoEffects = VideoEffects(look: .warm, greenScreen: true, personScale: 0.6, personOffsetX: 0.2)
        let other = RecordingSession()
        XCTAssertEqual(session.videoEffects.look, .warm)
        XCTAssertEqual(session.videoEffects.personScale, 0.6, accuracy: 0.0001)
        XCTAssertTrue(other.videoEffects.isEmpty)
        let decoded = try JSONDecoder().decode(VideoEffects.self, from: JSONEncoder().encode(session.videoEffects))
        XCTAssertEqual(decoded, session.videoEffects)
    }

    private func solidImageFile(_ color: CIColor) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("png")
        let image = CIImage(color: color).cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        try CIContext().writePNGRepresentation(of: image, to: url, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        return url
    }

    func testBackgroundsTakeTurnsByStartTime() throws {
        let red = try solidImageFile(CIColor(red: 1, green: 0, blue: 0)), blue = try solidImageFile(CIColor(red: 0, green: 0, blue: 1))
        let backdrop = try XCTUnwrap(Backdrop([BackgroundClip(background: .image(blue), start: 5), BackgroundClip(background: .image(red), start: 0)]))
        XCTAssertGreaterThan(centerColorOf(backdrop.image(at: 1)).0, 0.9)
        XCTAssertGreaterThan(centerColorOf(backdrop.image(at: 6)).2, 0.9)
    }

    private func centerColorOf(_ image: CIImage?) -> (Double, Double, Double) {
        guard let image else { return (0, 0, 0) }
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext().render(image, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 4, y: 4, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return (Double(pixel[0]) / 255, Double(pixel[1]) / 255, Double(pixel[2]) / 255)
    }

    func testOldSingleBackgroundStillLoads() throws {
        let old = #"{"look":"none","greenScreen":true,"background":"","personScale":0.6,"personOffsetX":0,"personOffsetY":0,"backgroundScale":1}"#
        let effects = try JSONDecoder().decode(VideoEffects.self, from: Data(old.utf8))
        XCTAssertTrue(effects.greenScreen); XCTAssertTrue(effects.clips.isEmpty); XCTAssertEqual(effects.personScale, 0.6, accuracy: 0.001)
    }

    func testBigPhotosAreShrunkWhenSaved() throws {
        let big = CIImage(color: CIColor(red: 0, green: 0.5, blue: 1)).cropped(to: CGRect(x: 0, y: 0, width: 6000, height: 4000))
        let data = try XCTUnwrap(CIContext().jpegRepresentation(of: big, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
        XCTAssertTrue(GreenScreenBackgroundStore.shrinkPhoto(data, to: url))
        let saved = try XCTUnwrap(CIImage(contentsOf: url))
        XCTAssertEqual(saved.extent.width, 2560, accuracy: 1)
        XCTAssertEqual(saved.extent.height, 1707, accuracy: 1)
    }
}
