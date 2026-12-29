import XCTest
@testable import PromptFlowStudio

final class SaidCaptionsTests: XCTestCase {
    private func heard(_ text: String) -> [TimedCaptionWord] {
        text.split(separator: " ").enumerated().map { index, word in
            TimedCaptionWord(startTime: Double(index) * 0.5, endTime: Double(index) * 0.5 + 0.4, text: String(word), order: index)
        }
    }

    func testWordsSaidOffTheScriptAreKept() {
        let said = TakeCaptionMaker.saidWords(heard: heard("hi I'm sina and honestly today I want to show you my new app"), script: "Hi, I'm Sina. Today I want to show you something.")
        XCTAssertEqual(said.map(\.text), ["Hi,", "I'm", "Sina.", "and", "honestly", "Today", "I", "want", "to", "show", "you", "my", "new", "app"])
        XCTAssertEqual(said.map(\.startTime), heard("hi I'm sina and honestly today I want to show you my new app").map(\.startTime))
    }

    func testCompletelyDifferentWordsStayAsHeard() {
        let words = heard("this has nothing to do with it")
        let said = TakeCaptionMaker.saidWords(heard: words, script: "Welcome back to the lighting lesson.")
        XCTAssertEqual(said.map(\.text), words.map(\.text))
    }

    func testNoScriptKeepsWhatWasHeard() {
        let words = heard("just talking freely")
        XCTAssertEqual(TakeCaptionMaker.saidWords(heard: words, script: "  \n"), words)
    }

    func testScriptMarksWithoutLettersAreIgnored() {
        let said = TakeCaptionMaker.saidWords(heard: heard("welcome back"), script: "## Welcome — back!")
        XCTAssertEqual(said.map(\.text), ["Welcome", "back!"])
    }
}

@MainActor final class LiveRejoinTests: XCTestCase {
    func testFollowingPicksUpFurtherOnAfterLeavingTheScript() {
        let follower = LiveWordFollower(script: "one two three four five six seven eight nine ten eleven twelve thirteen back to the app now")
        XCTAssertEqual(LiveWordFollower.rejoin(follower.words, from: 8, previous: "the", current: "app"), 16)
        XCTAssertNil(LiveWordFollower.rejoin(follower.words, from: 8, previous: "to", current: "a"))
    }
}
