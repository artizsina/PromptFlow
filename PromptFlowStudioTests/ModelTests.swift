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

    @MainActor func testDuplicateCopiesScriptsIndependently() throws {
        let container = try StudioPersistence.inMemory(), context = container.mainContext
        let folder = StudioFolder(name: "Course"); context.insert(folder)
        let first = StudioScript(title: "One", body: "one", orderIndex: 0), second = StudioScript(title: "Two", body: "two", orderIndex: 1)
        let original = StudioProject(title: "Talk", selectedScriptID: second.id, scripts: [first, second])
        context.insert(original); original.folder = folder
        let copy = original.duplicate(in: context); try context.save()
        XCTAssertEqual(copy.title, "Talk Copy")
        XCTAssertEqual(copy.orderedScripts.map(\.body), ["one", "two"])
        XCTAssertEqual(copy.selectedScript?.title, "Two")
        XCTAssertNotEqual(copy.selectedScriptID, second.id)
        XCTAssertEqual(copy.folder?.id, folder.id)
        copy.selectedScript?.body = "changed"
        XCTAssertEqual(second.body, "two")
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<StudioScript>()), 4)
    }

    func testVideoIsFoundAfterContainerMoves() throws {
        let media = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: media) }
        let moved = media.appendingPathComponent("take.mov"); try Data([1]).write(to: moved)
        let stale = URL(fileURLWithPath: "/old-container/take.mov"), missing = URL(fileURLWithPath: "/old-container/gone.mov")
        XCTAssertEqual(RecordingSession.resolveVideo(at: stale, in: media), moved)
        XCTAssertEqual(RecordingSession.resolveVideo(at: moved, in: media), moved)
        XCTAssertEqual(RecordingSession.resolveVideo(at: missing, in: media), missing)
    }

    func testPresetDefaults() {
        let preset = TeleprompterPreset()
        XCTAssertEqual(preset.speed, 42)
        XCTAssertEqual(preset.fontSize, 48)
        XCTAssertEqual(preset.countdownSeconds, 3)
    }
}

