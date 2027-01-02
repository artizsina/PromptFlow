import CoreImage
import XCTest
@testable import PromptFlowStudio

final class PersonCutoutTests: XCTestCase {
    private func value(of gray: CGFloat) -> CGFloat {
        // A mask read as plain numbers, as Vision's masks are in the app.
        let level = UInt8((gray * 255).rounded())
        let bytes = Data([UInt8](repeating: 0, count: 16 * 16 * 4).enumerated().map { $0.offset % 4 == 3 ? 255 : level })
        let mask = CIImage(bitmapData: bytes, bytesPerRow: 16 * 4, size: CGSize(width: 16, height: 16), format: .RGBA8, colorSpace: nil)
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext(options: [.workingColorSpace: NSNull()]).render(PersonCutout.firmed(mask), toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 8, y: 8, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        return CGFloat(pixel[0]) / 255
    }

    func testUnsureEdgesAreDroppedOrKept() {
        XCTAssertEqual(value(of: 0.3), 0, accuracy: 0.02, "a faint ghost of the room disappears")
        XCTAssertEqual(value(of: 0.8), 1, accuracy: 0.02, "the person stays solid")
        XCTAssertEqual(value(of: 0), 0, accuracy: 0.02)
        XCTAssertEqual(value(of: 1), 1, accuracy: 0.02)
    }
}
