import XCTest
@testable import PromptFlowStudio

final class RecordingCaptionIntegrationTests: XCTestCase {
    func testScriptSnapshotIsPreserved() {
        var liveScript = "Original prompter words"
        let session = RecordingSession(scriptSnapshot: liveScript)
        liveScript = "Edited after recording"
        XCTAssertEqual(session.scriptSnapshot, "Original prompter words")
        XCTAssertNotEqual(session.scriptSnapshot, liveScript)
    }

    func testPlaybackEventsAreStoredInTimestampOrder() {
        let late = PrompterPlaybackEvent(kind: .paused, mediaTimestamp: 4, scriptPosition: 0.5)
        let early = PrompterPlaybackEvent(kind: .started, mediaTimestamp: 0, scriptPosition: 0)
        let session = RecordingSession(playbackEvents: [late, early])
        XCTAssertEqual(session.playbackEvents.map(\.kind), [.started, .paused])
    }

    func testInitialScriptCaptionTimingPreservesParagraphs() {
        let document = ScriptCaptionTimingService().makeCaptions(script: "## Opening\nWelcome everyone\nNext thought", duration: 9, events: [])
        XCTAssertEqual(document.orderedSegments.map(\.text), ["## Opening", "Welcome everyone", "Next thought"])
        XCTAssertEqual(document.orderedSegments.first?.startTime ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(document.orderedSegments.last?.endTime ?? -1, 9, accuracy: 0.001)
    }

    func testPauseAndSpeedChangesAdjustTimingAnchors() {
        let events = [
            PrompterPlaybackEvent(kind: .started, mediaTimestamp: 0, speed: 1),
            PrompterPlaybackEvent(kind: .scrollSpeedChanged, mediaTimestamp: 2, speed: 2),
            PrompterPlaybackEvent(kind: .paused, mediaTimestamp: 4),
            PrompterPlaybackEvent(kind: .resumed, mediaTimestamp: 6, speed: 2),
            PrompterPlaybackEvent(kind: .stopped, mediaTimestamp: 8)
        ]
        let anchors = ScriptCaptionTimingService().playbackAnchors(duration: 8, events: events)
        XCTAssertTrue(anchors.contains { abs($0.time - 4) < 0.001 && abs($0.position - 0.6) < 0.001 })
        XCTAssertTrue(anchors.contains { abs($0.time - 6) < 0.001 && abs($0.position - 0.6) < 0.001 })
    }

    func testCaptionSourceSwitchingUpdatesTrack() {
        let session = RecordingSession(duration: 2, scriptSnapshot: "Hello")
        session.captionTrack = CaptionTrack(source: .prompterScript, document: CaptionDocument())
        XCTAssertEqual(session.captionSource, .prompterScript)
        session.captionTrack = CaptionTrack(source: .speechRecognition, document: .sample)
        XCTAssertEqual(session.captionSource, .speechRecognition)
        XCTAssertEqual(session.captionTrack?.document, .sample)
    }

    func testResetCaptionsUsesAuthoritativeScript() {
        let session = RecordingSession(duration: 4, scriptSnapshot: "First paragraph\nSecond paragraph")
        session.captionTrack = CaptionTrack(source: .speechRecognition, document: CaptionDocument(segments: [CaptionSegment(startTime: 0, endTime: 1, text: "Different words", order: 0)]))
        session.resetCaptionsFromScript()
        XCTAssertEqual(session.captionSource, .prompterScript)
        XCTAssertEqual(session.captionTrack?.document.orderedSegments.map(\.text), ["First paragraph", "Second paragraph"])
    }

    func testCaptionEditsDoNotMutateOriginalScriptSnapshot() {
        let session = RecordingSession(duration: 2, scriptSnapshot: "Exact original")
        session.resetCaptionsFromScript()
        var track = session.captionTrack
        track?.document.segments[0].updateTranscript("Edited caption")
        session.captionTrack = track
        XCTAssertEqual(session.scriptSnapshot, "Exact original")
        XCTAssertEqual(session.captionTrack?.document.segments.first?.text, "Edited caption")
    }

    func testImportedVideoCandidateValidation() {
        XCTAssertEqual(MediaImportService().validateCandidate(URL(fileURLWithPath: "/tmp/movie.txt")), .unsupportedType)
        XCTAssertNil(MediaImportService().validateCandidate(URL(fileURLWithPath: "/tmp/movie.mov")))
    }

    func testAlignmentPreservesScriptAndMarksLowConfidenceWords() throws {
        let script = CaptionDocument(segments: [CaptionSegment(startTime: 0, endTime: 3, text: "hello brave world", order: 0)])
        let recognized = [TimedCaptionWord(startTime: 0, endTime: 0.5, text: "hello", confidence: 0.9, order: 0), TimedCaptionWord(startTime: 2, endTime: 2.5, text: "world", confidence: 0.7, order: 1)]
        let result = ScriptAlignmentService().align(scriptDocument: script, recognizedWords: recognized)
        XCTAssertEqual(result.document.orderedSegments.first?.text, "hello brave world")
        XCTAssertEqual(result.unalignedWordCount, 1)
        XCTAssertEqual(result.averageConfidence, 0.8, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(result.document.orderedSegments.first).timingStatus, .needsReview)
    }
}
