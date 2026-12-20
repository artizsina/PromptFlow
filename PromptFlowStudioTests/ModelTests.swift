import SwiftData
import XCTest
@testable import PromptFlowStudio

final class ModelTests: XCTestCase {
    func testWordCountDurationAndSections() {
        let text = "## Opening\nOne two three four"
        XCTAssertEqual(ScriptMetrics.wordCount(in: text), 6)
        XCTAssertEqual(ScriptMetrics.estimatedDuration(for: text, wordsPerMinute: 60), 6, accuracy: 0.001)
        XCTAssertEqual(ScriptMetrics.sections(in: text), ["Opening"])
    }

    @MainActor func testPersistenceRoundTripOrderingAndCascade() throws {
        let container = try StudioPersistence.inMemory()
        let first = StudioScript(title: "Second", body: "two", orderIndex: 2)
        let second = StudioScript(title: "First", body: "one", orderIndex: 1)
        let project = StudioProject(title: "Test", scripts: [first, second])
        container.mainContext.insert(project)
        try container.mainContext.save()
        XCTAssertEqual(project.orderedScripts.map(\.title), ["First", "Second"])
        container.mainContext.delete(project)
        try container.mainContext.save()
        let scripts = try container.mainContext.fetch(FetchDescriptor<StudioScript>())
        XCTAssertTrue(scripts.isEmpty)
    }

    func testPresetDefaults() {
        let preset = TeleprompterPreset()
        XCTAssertEqual(preset.speed, 42)
        XCTAssertEqual(preset.fontSize, 48)
        XCTAssertEqual(preset.countdownSeconds, 3)
    }
}

