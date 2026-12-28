import AVFoundation
import XCTest
@testable import PromptFlowStudio

private func word(_ text: String, _ start: TimeInterval, _ end: TimeInterval, _ order: Int = 0) -> TimedCaptionWord {
    TimedCaptionWord(startTime: start, endTime: end, text: text, confidence: nil, order: order)
}

/// The older speech recognizer starts over after each pause. Every piece of the take has to be kept.
final class TranscriptAccumulatorTests: XCTestCase {
    func testKeepsEveryPieceAcrossPauses() {
        var heard = TranscriptAccumulator()
        heard.add([word("Hi", 0.2, 0.4)])
        heard.add([word("Hi", 0.2, 0.4), word("everyone", 0.4, 0.9, 1)])
        // A pause, and the recognizer starts again with only the new words.
        heard.add([word("Today", 3.0, 3.3)])
        heard.add([word("Today", 3.0, 3.3), word("we", 3.3, 3.5, 1)])
        heard.add([word("To", 9.0, 9.2)])
        heard.add([word("To", 9.0, 9.2), word("my", 9.2, 9.4, 1), word("channel", 9.4, 9.9, 2)])
        XCTAssertEqual(heard.all.map(\.text), ["Hi", "everyone", "Today", "we", "To", "my", "channel"])
        XCTAssertEqual(heard.all.map(\.order), Array(0..<7))
    }

    func testCorrectionsReplaceTheCurrentPiece() {
        var heard = TranscriptAccumulator()
        heard.add([word("Hey", 0.2, 0.4), word("every", 0.4, 0.9, 1)])
        heard.add([word("Hi", 0.2, 0.4), word("everyone", 0.4, 0.9, 1)])
        XCTAssertEqual(heard.all.map(\.text), ["Hi", "everyone"])
    }

    func testPartialResultsWithoutTimesStillKeepEarlierPieces() {
        var heard = TranscriptAccumulator()
        heard.add([word("one", 0, 0), word("two", 0, 0, 1), word("three", 0, 0, 2), word("four", 0, 0, 3)])
        heard.add([word("five", 0, 0)])
        XCTAssertEqual(heard.all.map(\.text), ["one", "two", "three", "four", "five"])
    }
}

@MainActor final class AddCaptionTests: XCTestCase {
    func testAddsACaptionInAPauseButNotOverAnother() {
        let editing = CaptionTimelineEditingService(document: CaptionDocument(segments: [
            CaptionSegment(startTime: 0, endTime: 2, text: "Hi everyone", order: 0),
            CaptionSegment(startTime: 6, endTime: 8, text: "To my channel", order: 1),
        ]))
        XCTAssertNil(editing.insertCaption(at: 1, duration: 10))
        let id = try? XCTUnwrap(editing.insertCaption(at: 3, duration: 10))
        let added = editing.document.orderedSegments[1]
        XCTAssertEqual(added.id, id); XCTAssertEqual(added.startTime, 3); XCTAssertEqual(added.endTime, 5)
        // Right before the next caption, it stops where that one starts.
        XCTAssertNotNil(editing.insertCaption(at: 5.5, duration: 10))
        XCTAssertEqual(editing.document.orderedSegments[2].endTime, 6)
    }
}

final class VideoCutPlanTests: XCTestCase {
    private var document: CaptionDocument {
        CaptionDocument(segments: [
            CaptionSegment(startTime: 0.5, endTime: 1.5, text: "Um hello", order: 0, timedWords: [word("Um", 0.5, 0.8), word("hello", 1.0, 1.5, 1)]),
            CaptionSegment(startTime: 4, endTime: 5, text: "mistake", order: 1, timedWords: [word("mistake", 4, 5)]),
            CaptionSegment(startTime: 7, endTime: 8, text: "To my channel", order: 2, timedWords: [word("To", 7, 7.2), word("my", 7.2, 7.5, 1), word("channel", 7.5, 8, 2)]),
        ])
    }

    func testTrimAndCutKeepCaptionsInSync() {
        var plan = VideoCutPlan(duration: 10)
        plan.start = 0.9; plan.end = 9
        plan.cuts = [3...6]
        XCTAssertEqual(plan.keptRanges, [0.9...3, 6...9])
        XCTAssertEqual(plan.keptDuration, 5.1, accuracy: 0.001)
        let cut = plan.apply(to: document)
        // "Um" was trimmed off the start and "mistake" was cut out.
        XCTAssertEqual(cut.orderedSegments.map(\.text), ["hello", "To my channel"])
        let hello = try! XCTUnwrap(cut.orderedSegments.first?.timedWords.first)
        XCTAssertEqual(hello.startTime, 0.1, accuracy: 0.001)
        // 7 s in the take is 2.1 s (kept before the cut) + 1 s after it.
        let to = try! XCTUnwrap(cut.orderedSegments.last?.timedWords.first)
        XCTAssertEqual(to.startTime, 3.1, accuracy: 0.001)
        XCTAssertNil(plan.newTime(for: 4.5))
    }

    func testAnUntouchedPlanKeepsEverything() {
        XCTAssertTrue(VideoCutPlan(duration: 10).keepsEverything(of: 10))
    }

    func testCutsTheVideoFile() async throws {
        let source = try await Self.video(seconds: 3)
        defer { try? FileManager.default.removeItem(at: source) }
        var plan = VideoCutPlan(duration: 3)
        plan.cuts = [1...2]
        let trimmed = try await VideoCutService.export(source, plan: plan)
        defer { try? FileManager.default.removeItem(at: trimmed) }
        let duration = try await AVURLAsset(url: trimmed).load(.duration).seconds
        XCTAssertEqual(duration, 2, accuracy: 0.15)
    }

    static func video(seconds: Int) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 160, AVVideoHeightKey: 288])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 160, kCVPixelBufferHeightKey as String: 288])
        writer.add(input)
        writer.startWriting(); writer.startSession(atSourceTime: .zero)
        for frame in 0..<(seconds * 30) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
            let pixels = try XCTUnwrap(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            memset(CVPixelBufferGetBaseAddress(pixels), Int32(frame % 255), CVPixelBufferGetDataSize(pixels))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
        return url
    }
}
