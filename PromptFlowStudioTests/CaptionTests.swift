import XCTest
@testable import PromptFlowStudio

final class CaptionTests: XCTestCase {
    func testCaptionTimingAndTranscriptEditPreservesWords() {
        let words = [TimedCaptionWord(startTime: 1, endTime: 1.5, text: "Hello", confidence: 1.2, order: 0)]
        var segment = CaptionSegment(startTime: 1, endTime: 2, text: "Hello", order: 0, timedWords: words)
        XCTAssertTrue(segment.contains(1.25)); XCTAssertFalse(segment.contains(2)); XCTAssertEqual(segment.duration, 1)
        XCTAssertEqual(segment.timedWords.first?.confidence, 1)
        // A word added: the words share the time the old word took, so each still lights up when it is said.
        segment.updateTranscript("Hello there")
        XCTAssertEqual(segment.timedWords.map(\.text), ["Hello", "there"]); XCTAssertEqual(segment.timingStatus, .aligned)
        XCTAssertEqual(segment.timedWords.first?.startTime, 1); XCTAssertEqual(try XCTUnwrap(segment.timedWords.last?.endTime), 1.5, accuracy: 0.001)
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
        XCTAssertEqual(CaptionPreset.builtIns.count, 11)
        XCTAssertEqual(CaptionPreset.builtIns.map(\.name), ["One Word", "Bold Creator", "Pop", "Highlighter", "Neon Glow", "Word by Word", "Purple Box", "Underline", "Fire", "Karaoke", "High Contrast"])
        XCTAssertTrue(CaptionPreset.builtIns.allSatisfy { $0.highlightMode == .word }, "every built-in style highlights the word being said")
        let first = try XCTUnwrap(CaptionPreset.builtIns.first)
        XCTAssertEqual(first.effect, .single); XCTAssertEqual(first.screenPosition, .lowerThird); XCTAssertTrue(first.isBuiltIn)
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

    func testOneWordShowsOnlyTheWordBeingSaid() throws {
        let style = try XCTUnwrap(CaptionPreset.builtIns.first { $0.name == "One Word" })
        let words = [TimedCaptionWord(startTime: 0, endTime: 0.4, text: "called", order: 0), TimedCaptionWord(startTime: 0.4, endTime: 0.6, text: "the", order: 1), TimedCaptionWord(startTime: 1.0, endTime: 1.4, text: "dog", order: 2)]
        let document = CaptionDocument(segments: [CaptionSegment(startTime: 0, endTime: 1.5, text: "Called the dog", order: 0, timedWords: words)])
        let renderer = CaptionRenderer()
        let first = renderer.render(document: document, at: 0.01, preset: style)
        XCTAssertEqual(first.lines.flatMap(\.words).map(\.text), ["Called"])
        XCTAssertEqual(first.lines.first?.words.first?.settle, 0, "a word pops in at its biggest")
        XCTAssertEqual(renderer.render(document: document, at: 0.3, preset: style).lines.first?.words.first?.settle, 1)
        XCTAssertTrue(renderer.render(document: document, at: 0.8, preset: style).lines.isEmpty, "nothing shows in a pause")
        XCTAssertEqual(renderer.render(document: document, at: 1.2, preset: style).lines.flatMap(\.words).map(\.text), ["dog"])
                let named = CaptionDocument(segments: [CaptionSegment(startTime: 0, endTime: 1, text: "Sina", order: 0)])
        XCTAssertEqual(renderer.render(document: named, at: 0.5, preset: style).lines.first?.words.first?.text, "Sina", "One Word keeps capitals as typed")
    }

    func testOneWordSharesOutTimeWithoutWordTimes() {
        let segment = CaptionSegment(startTime: 2, endTime: 4, text: "go go", order: 0)
        let times = CaptionRenderer.wordTimes(segment: segment, count: 2)
        XCTAssertEqual(times.first?.start ?? 0, 2, accuracy: 0.001); XCTAssertEqual(times.first?.end ?? 0, 3, accuracy: 0.001); XCTAssertEqual(times.last?.end ?? 0, 4, accuracy: 0.001)
    }

    func testATakeGetsCaptionsFromItsScriptRightAway() throws {
        let take = RecordingSession(duration: 6, scriptSnapshot: "Hi, I'm so glad you're here. Today I want to show you something.")
        let track = try XCTUnwrap(TakeCaptionMaker.captions(for: take))
        XCTAssertFalse(track.document.segments.isEmpty)
        XCTAssertEqual(track.videoID, take.id)
        XCTAssertNil(TakeCaptionMaker.captions(for: RecordingSession(duration: 6, scriptSnapshot: "  ")), "no script, no captions")
    }

    private let longScript = "I'm so lucky to have Sina as my husband.\nHe's hardworking, kind and funny.\nHe makes every day better for all of us at home."

    func testAShortTakeKeepsOnlyTheWordsThatWereSaid() {
        let spoken = [TimedCaptionWord(startTime: 0.3, endTime: 0.6, text: "I'm", order: 0), TimedCaptionWord(startTime: 0.6, endTime: 0.9, text: "so", order: 1), TimedCaptionWord(startTime: 0.9, endTime: 1.4, text: "lucky", order: 2)]
        let made = TakeCaptionMaker.scriptCaptions(script: longScript, duration: 2, events: [], spoken: spoken, settings: CaptionSegmentationSettings())
        XCTAssertTrue(made.aligned)
        let text = made.document.orderedSegments.map(\.text).joined(separator: " ")
        XCTAssertEqual(text, "I'm so lucky", "the rest of the script was not said, so it is not captioned")
        XCTAssertEqual(made.document.orderedSegments.first?.startTime ?? 0, 0.3, accuracy: 0.01)
    }

    func testWithoutHeardWordsAShortTakeGetsOnlyWhatFits() {
        let made = TakeCaptionMaker.scriptCaptions(script: longScript, duration: 2, events: [], spoken: [], settings: CaptionSegmentationSettings())
        let words = made.document.orderedSegments.flatMap { $0.text.split(separator: " ") }
        XCTAssertEqual(words.count, 5, "two seconds at a normal pace")
        XCTAssertEqual(words.first, "I'm")
        // A script that fits the take is kept whole.
        let whole = TakeCaptionMaker.scriptCaptions(script: longScript, duration: 30, events: [], spoken: [], settings: CaptionSegmentationSettings())
        XCTAssertEqual(whole.document.orderedSegments.flatMap { $0.text.split(separator: " ") }.count, longScript.split(whereSeparator: \.isWhitespace).count)
    }

    func testLinesWithNoHeardWordsSitBetweenTheLinesAroundThem() throws {
        let script = "one two three\nfour five six\nseven eight nine"
        let spoken = [TimedCaptionWord(startTime: 0, endTime: 0.5, text: "one", order: 0), TimedCaptionWord(startTime: 4, endTime: 4.5, text: "seven", order: 1)]
        let timed = ScriptCaptionTimingService().makeCaptions(script: script, duration: 10, events: [])
        let aligned = ScriptAlignmentService().align(scriptDocument: timed, recognizedWords: spoken).document
        let said = try XCTUnwrap(TakeCaptionMaker.keepingSaidWords(of: aligned, duration: 10))
        let lines = said.orderedSegments
        XCTAssertEqual(lines.map(\.text), ["one two three", "four five six", "seven"])
        XCTAssertEqual(lines[1].startTime, lines[0].endTime, accuracy: 0.01)
        XCTAssertEqual(lines[1].endTime, lines[2].startTime, accuracy: 0.01)
    }
}
