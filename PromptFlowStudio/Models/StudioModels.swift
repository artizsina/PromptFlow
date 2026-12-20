import Foundation
import SwiftData

enum ScriptMetrics {
    static let defaultWordsPerMinute = 130.0

    static func wordCount(in text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
    }

    static func estimatedDuration(for text: String, wordsPerMinute: Double = defaultWordsPerMinute) -> TimeInterval {
        guard wordsPerMinute > 0 else { return 0 }
        return Double(wordCount(in: text)) / wordsPerMinute * 60
    }

    static func sections(in text: String) -> [String] {
        text.split(separator: "\n").compactMap { line in
            let value = line.trimmingCharacters(in: .whitespaces)
            return value.hasPrefix("## ") ? String(value.dropFirst(3)) : nil
        }
    }
}

@Model final class StudioProject {
    @Attribute(.unique) var id: UUID
    var title: String
    var createdAt: Date
    var modifiedAt: Date
    var isFavorite: Bool
    var isTrashed: Bool
    var selectedScriptID: UUID?
    @Relationship(deleteRule: .cascade, inverse: \StudioScript.project) var scripts: [StudioScript]
    var folder: StudioFolder?

    init(id: UUID = UUID(), title: String = "Untitled Project", createdAt: Date = .now, modifiedAt: Date = .now, isFavorite: Bool = false, isTrashed: Bool = false, selectedScriptID: UUID? = nil, scripts: [StudioScript] = []) {
        self.id = id; self.title = title; self.createdAt = createdAt; self.modifiedAt = modifiedAt
        self.isFavorite = isFavorite; self.isTrashed = isTrashed; self.selectedScriptID = selectedScriptID; self.scripts = scripts
    }

    var orderedScripts: [StudioScript] { scripts.sorted { $0.orderIndex < $1.orderIndex } }
    var selectedScript: StudioScript? { scripts.first { $0.id == selectedScriptID } ?? orderedScripts.first }
    var combinedText: String { orderedScripts.map(\.body).joined(separator: "\n") }
    var wordCount: Int { ScriptMetrics.wordCount(in: combinedText) }
    var estimatedDuration: TimeInterval { ScriptMetrics.estimatedDuration(for: combinedText) }

    /// Inserts an independent copy of this project and its scripts, keeping the folder and selection.
    @discardableResult func duplicate(in context: ModelContext) -> StudioProject {
        let copies = orderedScripts.map { StudioScript(title: $0.title, body: $0.body, orderIndex: $0.orderIndex) }
        let copy = StudioProject(title: "\(title) Copy", scripts: copies)
        copy.selectedScriptID = zip(orderedScripts, copies).first { $0.0.id == selectedScriptID }?.1.id ?? copies.first?.id
        context.insert(copy)
        copy.folder = folder
        return copy
    }
}

@Model final class StudioScript {
    @Attribute(.unique) var id: UUID
    var title: String
    var body: String
    var orderIndex: Int
    var createdAt: Date
    var modifiedAt: Date
    var project: StudioProject?

    init(id: UUID = UUID(), title: String = "Script", body: String = "", orderIndex: Int = 0, createdAt: Date = .now, modifiedAt: Date = .now) {
        self.id = id; self.title = title; self.body = body; self.orderIndex = orderIndex; self.createdAt = createdAt; self.modifiedAt = modifiedAt
    }

    var wordCount: Int { ScriptMetrics.wordCount(in: body) }
    var estimatedDuration: TimeInterval { ScriptMetrics.estimatedDuration(for: body) }
    var sections: [String] { ScriptMetrics.sections(in: body) }
}

@Model final class StudioFolder {
    /// Offered when filing a project. A folder is only created once the user picks it.
    static let suggestedNames = ["Course", "YouTube", "Short Videos"]

    @Attribute(.unique) var id: UUID
    var name: String
    var createdAt: Date
    @Relationship(deleteRule: .nullify, inverse: \StudioProject.folder) var projects: [StudioProject]
    init(id: UUID = UUID(), name: String, createdAt: Date = .now, projects: [StudioProject] = []) { self.id = id; self.name = name; self.createdAt = createdAt; self.projects = projects }
}

@Model final class TeleprompterPreset {
    @Attribute(.unique) var id: UUID
    var name: String
    var speed: Double
    var fontSize: Double
    var countdownSeconds: Int
    var isHorizontallyMirrored: Bool
    var isVerticallyMirrored: Bool
    var createdAt: Date
    var modifiedAt: Date

    init(id: UUID = UUID(), name: String = "Standard", speed: Double = 42, fontSize: Double = 48, countdownSeconds: Int = 3, isHorizontallyMirrored: Bool = false, isVerticallyMirrored: Bool = false, createdAt: Date = .now, modifiedAt: Date = .now) {
        self.id = id; self.name = name; self.speed = speed; self.fontSize = fontSize; self.countdownSeconds = countdownSeconds
        self.isHorizontallyMirrored = isHorizontallyMirrored; self.isVerticallyMirrored = isVerticallyMirrored; self.createdAt = createdAt; self.modifiedAt = modifiedAt
    }
}

@Model final class StudioPreferences {
    @Attribute(.unique) var id: UUID
    var appearance: String
    var defaultSpeed: Double
    var defaultFontSize: Double
    var reduceVisualEffects: Bool
    init(id: UUID = UUID(), appearance: String = "system", defaultSpeed: Double = 42, defaultFontSize: Double = 48, reduceVisualEffects: Bool = false) { self.id = id; self.appearance = appearance; self.defaultSpeed = defaultSpeed; self.defaultFontSize = defaultFontSize; self.reduceVisualEffects = reduceVisualEffects }
}
