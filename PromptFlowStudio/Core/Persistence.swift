import Foundation
import SwiftData

enum StudioPersistence {
    static let schema = Schema([StudioProject.self, StudioScript.self, StudioFolder.self, TeleprompterPreset.self, RecordingSession.self, StudioPreferences.self])

    static func production() throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: ModelConfiguration("PromptFlowStudio", schema: schema))
    }

    static func inMemory() throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: ModelConfiguration("PromptFlowStudioTests", schema: schema, isStoredInMemoryOnly: true))
    }

    @MainActor static func preview() -> ModelContainer {
        do {
            let container = try inMemory()
            PreviewFixtures.projects.forEach(container.mainContext.insert)
            container.mainContext.insert(TeleprompterPreset())
            return container
        } catch {
            preconditionFailure("Preview container failed: \(error.localizedDescription)")
        }
    }
}

enum PreviewFixtures {
    static var projects: [StudioProject] {
        let samples = [
            ("Morning Brief", "A concise update for the team with three important decisions."),
            ("Product Story", "## Opening\nGreat products begin with a clear human need.\n\n## Demonstration\nShow the workflow at a calm, conversational pace."),
            ("Keynote", Array(repeating: "Make the complex feel clear and the next step feel possible.", count: 18).joined(separator: " "))
        ]
        return samples.enumerated().map { index, sample in
            let script = StudioScript(title: "Main Script", body: sample.1)
            let project = StudioProject(title: sample.0, modifiedAt: Date(timeIntervalSinceReferenceDate: 700_000_000 - Double(index * 1_000)), scripts: [script])
            project.selectedScriptID = script.id
            return project
        }
    }
}
