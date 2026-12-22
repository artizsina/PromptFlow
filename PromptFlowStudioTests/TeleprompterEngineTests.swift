import XCTest
@testable import PromptFlowStudio

@MainActor final class TeleprompterEngineTests: XCTestCase {
    func testPlaybackClampsAndFinishes() {
        let engine = TeleprompterEngine(); engine.maximumOffset = 100; engine.speed = 50
        engine.start(); engine.advance(by: 1); XCTAssertEqual(engine.offset, 50); XCTAssertEqual(engine.state, .playing)
        engine.advance(by: 2); XCTAssertEqual(engine.offset, 100); XCTAssertEqual(engine.state, .finished)
    }

    func testPauseManualPositionResumeAndRestart() {
        let engine = TeleprompterEngine(); engine.maximumOffset = 100; engine.start(); engine.manuallyPosition(at: 40)
        XCTAssertEqual(engine.state, .paused); XCTAssertEqual(engine.offset, 40)
        engine.resume(); XCTAssertEqual(engine.state, .playing)
        engine.restart(); XCTAssertEqual(engine.state, .idle); XCTAssertEqual(engine.offset, 0)
    }

    func testCountdownCancellation() async {
        let engine = TeleprompterEngine(); engine.maximumOffset = 100; engine.start(countdown: 3)
        XCTAssertEqual(engine.state, .countingDown(3)); engine.cancelCountdown(); await Task.yield()
        XCTAssertEqual(engine.state, .idle)
    }

    func testToggleUsesCountdownAndCancelsIt() {
        let engine = TeleprompterEngine(); engine.maximumOffset = 100; engine.countdownSeconds = 3
        engine.toggle(); XCTAssertEqual(engine.state, .countingDown(3))
        engine.toggle(); XCTAssertEqual(engine.state, .idle)
        engine.countdownSeconds = 0; engine.toggle(); XCTAssertEqual(engine.state, .playing)
        engine.countdownSeconds = 3; engine.toggle(); engine.toggle(); XCTAssertEqual(engine.state, .playing)
    }

    func testPauseCancelsCountdown() {
        let engine = TeleprompterEngine(); engine.maximumOffset = 100; engine.start(countdown: 3)
        engine.pause(); XCTAssertEqual(engine.state, .idle)
    }

    func testSpeedChangesApplyImmediately() {
        let engine = TeleprompterEngine(); engine.maximumOffset = 100; engine.speed = 10; engine.start(); engine.advance(by: 1)
        engine.speed = 20; engine.advance(by: 1); XCTAssertEqual(engine.offset, 30)
    }
}

