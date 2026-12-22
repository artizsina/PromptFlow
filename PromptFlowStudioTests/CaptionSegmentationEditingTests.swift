import XCTest
@testable import PromptFlowStudio

final class CaptionSegmentationTests: XCTestCase {
    func testSilenceBasedSegmentation() {
        let words = [word("hello", 0, 0.4, 0), word("there", 0.4, 0.8, 1), word("again", 1.8, 2.2, 2)]
        var settings = CaptionSegmentationSettings(); settings.silenceThreshold = 0.7
        XCTAssertEqual(CaptionSegmentationService().segment(words: words, settings: settings).orderedSegments.map(\.text), ["hello there", "again"])
    }

    func testPunctuationBasedSegmentation() {
        let words = [word("Welcome", 0, 0.3, 0), word("everyone.", 0.3, 0.8, 1), word("Next", 0.8, 1.1, 2), word("idea", 1.1, 1.5, 3)]
        XCTAssertEqual(CaptionSegmentationService().segment(words: words, settings: CaptionSegmentationSettings()).orderedSegments.map(\.text), ["Welcome everyone.", "Next idea"])
    }

    func testMaximumWordLimit() {
        let words = (0..<8).map { word("w\($0)", Double($0) * 0.2, Double($0 + 1) * 0.2, $0) }
        var settings = CaptionSegmentationSettings(); settings.maxWords = 3; settings.maxDuration = 10
        XCTAssertEqual(CaptionSegmentationService().segment(words: words, settings: settings).orderedSegments.map { $0.timedWords.count }, [3, 3, 2])
    }

    func testMaximumDurationLimit() {
        let words = [word("one", 0, 0.8, 0), word("two", 0.8, 1.6, 1), word("three", 1.6, 2.4, 2)]
        var settings = CaptionSegmentationSettings(); settings.maxDuration = 1.7; settings.silenceThreshold = 2
        XCTAssertEqual(CaptionSegmentationService().segment(words: words, settings: settings).segments.count, 2)
    }

    private func word(_ text: String, _ start: Double, _ end: Double, _ order: Int) -> TimedCaptionWord { TimedCaptionWord(startTime: start, endTime: end, text: text, confidence: 0.9, order: order) }
}

@MainActor final class CaptionTimelineEditingTests: XCTestCase {
    func testSplitUsesWordTiming() throws {
        let words = [word("one", 0, 1, 0), word("two", 1, 2, 1), word("three", 2, 3, 2)]
        let original = CaptionSegment(startTime: 0, endTime: 3, text: "one two three", order: 0, timedWords: words)
        let editing = CaptionTimelineEditingService(document: CaptionDocument(segments: [original]))
        editing.split(id: original.id, afterWord: 0)
        XCTAssertEqual(editing.document.orderedSegments.map(\.text), ["one", "two three"])
        XCTAssertEqual(try XCTUnwrap(editing.document.orderedSegments.first).endTime, 1, accuracy: 0.001)
    }

    func testMergeExpandsTiming() {
        let first = CaptionSegment(startTime: 0, endTime: 1, text: "hello", order: 0)
        let second = CaptionSegment(startTime: 1.2, endTime: 3, text: "world", order: 1)
        let editing = CaptionTimelineEditingService(document: CaptionDocument(segments: [first, second]))
        editing.mergeNext(id: first.id)
        XCTAssertEqual(editing.document.segments.count, 1); XCTAssertEqual(editing.document.segments.first?.text, "hello world"); XCTAssertEqual(editing.document.segments.first?.endTime, 3)
    }

    func testOverlapPrevention() {
        let first = CaptionSegment(startTime: 0, endTime: 1, text: "first", order: 0)
        let second = CaptionSegment(startTime: 1.2, endTime: 2, text: "second", order: 1)
        let editing = CaptionTimelineEditingService(document: CaptionDocument(segments: [first, second]))
        editing.adjustEnd(id: first.id, to: 1.8); editing.move(id: second.id, by: -2)
        XCTAssertEqual(editing.document.orderedSegments[0].endTime, 1.2, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(editing.document.orderedSegments[1].startTime, editing.document.orderedSegments[0].endTime)
    }

    func testIndividualTextEditAndUndoRedo() {
        let first = CaptionSegment(startTime: 0, endTime: 1, text: "first", order: 0)
        let second = CaptionSegment(startTime: 1, endTime: 2, text: "second", order: 1)
        let editing = CaptionTimelineEditingService(document: CaptionDocument(segments: [first, second]))
        editing.updateText(id: first.id, text: "edited")
        XCTAssertEqual(editing.document.orderedSegments.map(\.text), ["edited", "second"])
        editing.undo(); XCTAssertEqual(editing.document.orderedSegments.map(\.text), ["first", "second"])
        editing.redo(); XCTAssertEqual(editing.document.orderedSegments.map(\.text), ["edited", "second"])
    }

    func testScriptLinkedGenerationUsesExactWords() {
        let script = "Exact Prompter words stay authoritative"
        let timed = ScriptCaptionTimingService().makeCaptions(script: script, duration: 5, events: [])
        let segmented = CaptionSegmentationService().segment(document: timed, settings: CaptionSegmentationSettings(), source: .prompterScript)
        XCTAssertEqual(segmented.orderedSegments.flatMap { $0.text.split(whereSeparator: \.isWhitespace).map(String.init) }.joined(separator: " "), script)
        XCTAssertTrue(segmented.segments.allSatisfy { $0.source == .prompterScript })
    }

    func testExportsUseEditedTextAndTiming() throws {
        let segment = CaptionSegment(startTime: 0, endTime: 2, text: "original", order: 0)
        let editing = CaptionTimelineEditingService(document: CaptionDocument(segments: [segment]))
        editing.updateText(id: segment.id, text: "edited caption"); editing.adjustEnd(id: segment.id, to: 3)
        XCTAssertTrue(try CaptionExporter().srt(editing.document).contains("00:00:03,000\nedited caption"))
        XCTAssertTrue(try CaptionExporter().webVTT(editing.document).contains("00:00:03.000\nedited caption"))
    }

    private func word(_ text: String, _ start: Double, _ end: Double, _ order: Int) -> TimedCaptionWord { TimedCaptionWord(startTime: start, endTime: end, text: text, order: order) }
}
