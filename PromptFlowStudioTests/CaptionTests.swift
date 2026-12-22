import XCTest
@testable import PromptFlowStudio

final class CaptionTests: XCTestCase {
    func testCaptionTimingAndTranscriptEditPreservesWords() {
        let words = [TimedCaptionWord(startTime: 1, endTime: 1.5, text: "Hello", confidence: 1.2, order: 0)]
        var segment = CaptionSegment(startTime: 1, endTime: 2, text: "Hello", order: 0, timedWords: words)
        XCTAssertTrue(segment.contains(1.25)); XCTAssertFalse(segment.contains(2)); XCTAssertEqual(segment.duration, 1)
        segment.updateTranscript("Hello there")
        XCTAssertEqual(segment.timedWords, words); XCTAssertEqual(segment.timingStatus, .needsReview)
        XCTAssertEqual(segment.timedWords.first?.confidence, 1)
    }

    func testSegmentOrderingUsesTimeThenOrder() {
        let later = CaptionSegment(startTime: 4, endTime: 5, text: "Later", order: 0)
        let second = CaptionSegment(startTime: 1, endTime: 2, text: "Second", order: 2)
        let first = CaptionSegment(startTime: 1, endTime: 2, text: "First", order: 1)
        XCTAssertEqual(CaptionDocument(segments: [later, second, first]).orderedSegments.map(\.text), ["First", "Second", "Later"])
    }

    func testLineWrappingHonorsWordAndLineLimits() {
        let renderer = CaptionRenderer()
        XCTAssertEqual(renderer.wrap(text: "one two three four five", maximumWordsPerLine: 2), ["one two", "three four"])
        XCTAssertEqual(renderer.wrap(text: "one two", maximumWordsPerLine: 1, maximumLines: 1), ["one"])
    }

    func testWordHighlightingUsesTimedWord() throws {
        let words = [TimedCaptionWord(startTime: 0, endTime: 1, text: "One", order: 0), TimedCaptionWord(startTime: 1, endTime: 2, text: "two", order: 1)]
        let document = CaptionDocument(segments: [CaptionSegment(startTime: 0, endTime: 2, text: "One two", order: 0, timedWords: words)])
        var preset = CaptionPreset(name: "Test"); preset.highlightMode = .word
        let state = CaptionRenderer().render(document: document, at: 1.5, preset: preset)
        let renderedWords = try XCTUnwrap(state.lines.first?.words)
        XCTAssertFalse(renderedWords[0].isHighlighted); XCTAssertTrue(renderedWords[1].isHighlighted)
    }

    func testBuiltInPresetDefaults() throws {
        XCTAssertEqual(CaptionPreset.builtIns.count, 14)
        XCTAssertEqual(CaptionPreset.builtIns.map(\.name), ["Clean Minimal", "Bold Creator", "Pop", "Highlighter", "Neon Glow", "Word by Word", "Purple Box", "Underline", "Fire", "News Lower Third", "Karaoke", "Podcast", "Cinematic", "High Contrast"])
        let clean = try XCTUnwrap(CaptionPreset.builtIns.first)
        XCTAssertEqual(clean.maximumWordsPerLine, 6); XCTAssertEqual(clean.screenPosition, .lowerThird); XCTAssertTrue(clean.isBuiltIn)
    }

    func testSRTFormatting() throws {
        let document = CaptionDocument(segments: [CaptionSegment(startTime: 1.25, endTime: 3.5, text: "Hello world", order: 0)])
        XCTAssertEqual(try CaptionExporter().srt(document), "1\n00:00:01,250 --> 00:00:03,500\nHello world\n")
    }

    func testWebVTTFormattingAndValidation() throws {
        let document = CaptionDocument(segments: [CaptionSegment(startTime: 0, endTime: 2.01, text: "First cue", order: 0)])
        XCTAssertEqual(try CaptionExporter().webVTT(document), "WEBVTT\n\n00:00:00.000 --> 00:00:02.010\nFirst cue\n")
        XCTAssertEqual(CaptionExporter().validate(CaptionDocument()), .noSegments)
    }
}
