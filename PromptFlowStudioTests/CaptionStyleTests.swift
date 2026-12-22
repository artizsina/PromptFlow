import XCTest
@testable import PromptFlowStudio

final class CaptionStyleTests: XCTestCase {
    private let document = CaptionDocument(segments: [CaptionSegment(startTime: 0, endTime: 3, text: "one two three", order: 0, timedWords: [
        TimedCaptionWord(startTime: 0, endTime: 1, text: "one", order: 0),
        TimedCaptionWord(startTime: 1, endTime: 2, text: "two", order: 1),
        TimedCaptionWord(startTime: 2, endTime: 3, text: "three", order: 2)])])

    func testSpokenWordsAreMarkedForWordByWord() throws {
        let style = try XCTUnwrap(CaptionPreset.builtIns.first { $0.name == "Word by Word" })
        let words = CaptionRenderer().render(document: document, at: 1.5, preset: style).lines.flatMap(\.words)
        XCTAssertEqual(words.map(\.isSpoken), [true, false, false])
        XCTAssertEqual(words.map(\.isHighlighted), [false, true, false])
    }

    func testStyleNamesAreUniqueBecauseTheChoiceIsSavedByName() {
        let names = CaptionPreset.builtIns.map(\.name)
        XCTAssertEqual(Set(names).count, names.count)
    }

    func testStylesSavedBeforeWordEffectsStillLoad() throws {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(CaptionPreset(name: "Old"))) as! [String: Any]
        json.removeValue(forKey: "wordEffect")
        let decoded = try JSONDecoder().decode(CaptionPreset.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(decoded.effect, .color)
    }

    func testReadableTextOnHighlightBox() {
        XCTAssertEqual(CaptionPreviewView.readableText(on: .yellow), .black)
        XCTAssertEqual(CaptionPreviewView.readableText(on: CaptionColor(red: 0.55, green: 0.35, blue: 1)), .white)
    }
}
