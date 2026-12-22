import AVFoundation
import XCTest
@testable import PromptFlowStudio

final class FixFirstTests: XCTestCase {
    func testInterruptedTakeWithPlayableVideoIsKept() {
        let interrupted = NSError(domain: AVFoundationErrorDomain, code: AVError.sessionWasInterrupted.rawValue, userInfo: [AVErrorRecordingSuccessfullyFinishedKey: true])
        let outcome = CameraRecorderService.outcome(of: interrupted)
        XCTAssertNil(outcome.failure)
        XCTAssertNotNil(outcome.note)
    }

    func testTakeWithoutAPlayableVideoFails() {
        let broken = NSError(domain: AVFoundationErrorDomain, code: AVError.diskFull.rawValue, userInfo: [AVErrorRecordingSuccessfullyFinishedKey: false])
        XCTAssertNotNil(CameraRecorderService.outcome(of: broken).failure)
        XCTAssertNotNil(CameraRecorderService.outcome(of: NSError(domain: "test", code: 1)).failure)
        XCTAssertNil(CameraRecorderService.outcome(of: nil).failure)
    }

    @MainActor func testReplacingAllCaptionsCanBeUndone() {
        let original = CaptionDocument(segments: [CaptionSegment(startTime: 0, endTime: 1, text: "My edited line", order: 0)])
        let editing = CaptionTimelineEditingService(); editing.load(original)
        editing.replaceAll(with: CaptionDocument(segments: [CaptionSegment(startTime: 0, endTime: 2, text: "Generated", order: 0)]))
        XCTAssertEqual(editing.document.orderedSegments.map(\.text), ["Generated"])
        XCTAssertTrue(editing.canUndo)
        editing.undo()
        XCTAssertEqual(editing.document.orderedSegments.map(\.text), ["My edited line"])
    }
}
