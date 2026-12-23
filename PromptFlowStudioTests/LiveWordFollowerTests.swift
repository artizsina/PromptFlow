import XCTest
@testable import PromptFlowStudio

@MainActor final class LiveWordFollowerTests: XCTestCase {
    func testScriptIsSplitIntoWordsWithPunctuationIgnored() {
        let follower = LiveWordFollower(script: "Hi, I'm so glad\nyou're here — really!")
        XCTAssertEqual(follower.words.map(\.key), ["hi", "im", "so", "glad", "youre", "here", "really"])
        XCTAssertEqual(String(follower.script[follower.words[0].range]), "Hi,")
    }

    func testHeardWordsMatchLooselyButNotShortOnes() {
        XCTAssertTrue(LiveWordFollower.matches("recording", "recordings"))
        XCTAssertTrue(LiveWordFollower.matches("flattering", "flatering"))
        XCTAssertTrue(LiveWordFollower.matches("show", "show"))
        XCTAssertFalse(LiveWordFollower.matches("so", "to"))
        XCTAssertFalse(LiveWordFollower.matches("light", "night lamp"))
    }

    func testNothingIsHeardBeforeListening() {
        let follower = LiveWordFollower(script: "One two three")
        XCTAssertEqual(follower.spokenCount, 0)
        XCTAssertTrue(follower.timedWords().isEmpty)
    }

    func testSpokenWordsAreStoredOnTheTake() {
        let session = RecordingSession(scriptSnapshot: "One two")
        XCTAssertTrue(session.spokenWords.isEmpty)
        session.spokenWords = [TimedCaptionWord(startTime: 0.2, endTime: 0.5, text: "One", order: 0)]
        XCTAssertEqual(session.spokenWords.first?.text, "One")
    }
}
